#!/usr/bin/env python3
"""modkit: build, test, package, and look up natives for VISE Luau mods on Apple Silicon.

Every mod is a folder under ../mods with a mod/vmod.json. modkit stages each mod into
build/<id>/ (its scripts plus the shared Luau libraries it requires), runs its tests in the
VISE offline runner, compiles an optional native plugin, and packs a .vmod into dist/.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

# bin/modkit runs Python isolated, which leaves this folder off the import path.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import spec

KIT = Path(__file__).resolve().parent
PROJECTS = KIT.parent
MODS = PROJECTS / "mods"
WORKSTATION = Path(os.environ.get("GTA_WORKSTATION", Path.home() / "Developer" / "GTA-VI-Modding"))
UPSTREAM = WORKSTATION / "upstream"
BUNDLE = UPSTREAM / "VISE-Runner-Bundle-0.9.9-windows-x64"
SDK = UPSTREAM / "VISE-Offline-Luau-0.1.0-windows-x64"
LSP = UPSTREAM / "luau-lsp-1.71.0" / "luau-lsp"
RUNTIME = KIT / "runtime"
BUILD = KIT / "build"
DIST = KIT / "dist"
NATIVES_DB = KIT / "natives" / "natives.sqlite"
SCRIPTHOOK_SIGS = RUNTIME / "profiles" / "scripthook-vi.1.0.2.1.json"
DOCS = PROJECTS / "docs"

# Shared Luau libraries are looked up in this order. Installed mods share one scripts/lib
# folder in the runner, so a mod's own libraries come first and ours carry an mk_ prefix.
LIB_SEARCH = [KIT / "lib", BUNDLE / "scripts" / "lib"]
TEST_LIBS = [KIT / "testlib", RUNTIME / "lib"]

REQUIRE_RE = re.compile(r"""\brequire\s*\(?\s*["']@?/?([A-Za-z0-9_/]+)["']""")
NATIVE_CALL_RE = re.compile(r'"([A-Z0-9_]+::[A-Z0-9_]+)"\s*,\s*"([a-z0-9_,]*->[a-z0-9_,]*)"')
MOD_ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{1,47}$")


class Fail(Exception):
    pass


def say(text: str = "") -> None:
    print(text, flush=True)


def run(cmd: list, **kw) -> subprocess.CompletedProcess:
    return subprocess.run([str(c) for c in cmd], **kw)


# ---------------------------------------------------------------- mods

def all_mods() -> list[Path]:
    if not MODS.is_dir():
        return []
    return sorted(p for p in MODS.iterdir() if (p / "mod" / "vmod.json").is_file())


def manifest(mod: Path) -> dict:
    return json.loads((mod / "mod" / "vmod.json").read_text())


def pick_mods(names: list[str], everything: bool) -> list[Path]:
    mods = all_mods()
    if everything or not names:
        if not names:
            here = Path.cwd().resolve()
            for mod in mods:
                if here == mod.resolve() or mod.resolve() in here.parents:
                    return [mod]
        if not mods:
            raise Fail(f"No mods found under {MODS}. Create one with: modkit new <id>")
        return mods
    picked = []
    for name in names:
        match = [m for m in mods if m.name == name or manifest(m).get("id") == name]
        if not match:
            raise Fail(f"No mod named '{name}'. Known mods: {', '.join(m.name for m in mods) or 'none'}")
        picked.append(match[0])
    return picked


# ---------------------------------------------------------------- staging

def find_lib(name: str, own: Path) -> Path | None:
    for root in [own] + LIB_SEARCH:
        candidate = root / f"{name}.luau"
        if candidate.is_file():
            return candidate
    return None


def stage(mod: Path) -> Path:
    """Copies the mod's scripts to build/<id>/scripts and vendors every library it requires."""
    info = manifest(mod)
    out = BUILD / info["id"]
    if out.exists():
        shutil.rmtree(out)
    scripts = out / "scripts"
    shutil.copytree(mod / "mod" / "scripts", scripts)
    shutil.copy2(mod / "mod" / "vmod.json", out / "vmod.json")
    own = mod / "mod" / "scripts" / "lib"
    vendored, missing = [], []
    queue = list(scripts.rglob("*.luau"))
    seen = {p.resolve() for p in queue}
    while queue:
        for name in REQUIRE_RE.findall(queue.pop().read_text(errors="replace")):
            target = scripts / "lib" / f"{name}.luau"
            if target.exists():
                if target.resolve() not in seen:
                    seen.add(target.resolve())
                    queue.append(target)
                continue
            source = find_lib(name, own)
            if source is None:
                missing.append(name)
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            vendored.append(name)
            seen.add(target.resolve())
            queue.append(target)
    # Test files can require test helpers as well as anything the mod ships.
    testlib = out / "testlib"
    testlib.mkdir()
    for root in TEST_LIBS:
        for lib in root.glob("*.luau"):
            shutil.copy2(lib, testlib / lib.name)
    for lib in LIB_SEARCH[0].glob("*.luau"):
        shutil.copy2(lib, testlib / lib.name)
    if (scripts / "lib").is_dir():
        for lib in (scripts / "lib").rglob("*.luau"):
            dest = testlib / lib.relative_to(scripts / "lib")
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(lib, dest)
    if missing:
        raise Fail(f"{info['id']}: required libraries not found: {', '.join(sorted(set(missing)))}")
    if vendored:
        say(f"  vendored {', '.join(sorted(vendored))}")
    return out


def build_native(mod: Path, out: Path) -> list[Path]:
    """Cross-compiles mod/native (a CMake project) into Windows x64 .asi plugins."""
    src = mod / "native"
    if not (src / "CMakeLists.txt").is_file():
        return []
    tree = out / "native-build"
    configure = [
        "cmake", "-S", src, "-B", tree, "-G", "Ninja",
        "-DCMAKE_SYSTEM_NAME=Windows",
        "-DCMAKE_C_COMPILER=x86_64-w64-mingw32-gcc",
        "-DCMAKE_CXX_COMPILER=x86_64-w64-mingw32-g++",
        "-DCMAKE_BUILD_TYPE=Release",
        f"-DCMAKE_PREFIX_PATH={SDK}",
    ]
    for cmd in (configure, ["cmake", "--build", tree]):
        result = run(cmd, capture_output=True, text=True)
        if result.returncode:
            raise Fail(f"native build failed:\n{result.stdout[-4000:]}{result.stderr[-4000:]}")
    plugins = sorted(tree.rglob("*.asi"))
    if not plugins:
        raise Fail("native build produced no .asi plugin")
    dest = out / "plugins"
    dest.mkdir(exist_ok=True)
    for plugin in plugins:
        shutil.copy2(plugin, dest / plugin.name)
    say(f"  compiled {', '.join(p.name for p in plugins)}")
    return plugins


# ---------------------------------------------------------------- checks and tests

def lint(out: Path, mod: Path, mod_id: str) -> bool:
    """Lints the staged scripts and reports problems against the mod's own files."""
    ok = True
    staged = str(out / "scripts")
    try:
        shown = str((mod / "mod" / "scripts").relative_to(Path.cwd()))
    except ValueError:
        shown = str(mod / "mod" / "scripts")
    result = run([sys.executable, "-I", BUNDLE / "tools" / "vise-manage.py", "validate", "--strict", "--check",
                  out / "scripts"], capture_output=True, text=True)
    if result.returncode:
        ok = False
        say((result.stdout + result.stderr).replace(staged, shown))
    if LSP.is_file():
        # VISE's own bundled libraries have type errors nobody here can fix.
        upstream = {p.name for p in (BUNDLE / "scripts" / "lib").glob("*.luau")}
        own = {p.name for p in (mod / "mod" / "scripts").rglob("*.luau")}
        files = sorted(p for p in out.joinpath("scripts").rglob("*.luau") if p.name in own or p.name not in upstream)
        result = run([LSP, "analyze", "--platform", "standard", "--flag", "LuauSolverV2=false",
                      "--definitions", f"@vise={BUNDLE / 'sdk' / 'luau' / 'vise.d.luau'}", *files],
                     capture_output=True, text=True)
        problems = [l for l in (result.stdout + result.stderr).splitlines()
                    if l.strip() and not l.startswith("[INFO]") and "Unknown require" not in l]
        mine, keep = [], True
        for line in problems:
            if re.search(r"\(\d+,\d+\): ", line):  # otherwise more about the problem above
                keep = not any(f"/lib/{name}(" in line for name in upstream - own)
            if keep:
                mine.append(line)
        problems = mine
        if result.returncode and problems:
            ok = False
            say("\n".join(problems).replace(staged, shown).replace(os.path.relpath(staged), shown))
    say(f"  lint {'passed' if ok else 'FAILED'} ({mod_id})")
    return ok


def unit_tests(mod: Path) -> tuple[int, int]:
    """Plain Luau unit tests (tests/*.unit.luau) run in the standalone interpreter."""
    passed = failed = 0
    for test in sorted((mod / "tests").glob("*.unit.luau")):
        result = run([RUNTIME / "bin" / "luau", test.relative_to(mod)], cwd=mod, capture_output=True, text=True)
        lines = [l for l in result.stdout.splitlines() if l.startswith(("PASS", "FAIL"))]
        passed += sum(l.startswith("PASS") for l in lines)
        failed += sum(l.startswith("FAIL") for l in lines)
        for line in lines:
            say(f"  {line}")
        if result.returncode:
            failed += 1
            say(f"  FAIL {test.name}: {(result.stderr or result.stdout).strip()[-1500:]}")
    return passed, failed


def vise_tests(mod: Path, out: Path, filt: str | None, verbose: bool) -> tuple[int, int]:
    tests = mod / "tests"
    if not any(tests.rglob("*.test.luau")):
        return 0, 0
    report = out / "test-report.json"
    cmd = [RUNTIME / "bin" / "vise-mod-test", out / "scripts", "--tests", tests,
           "--lib", out / "testlib", "--natives", RUNTIME / "profiles" / "natives.1.0.2.1.json",
           "--plugin", RUNTIME / "bin" / "libvise-luau.so", "--json", report, "--junit", out / "junit.xml"]
    if filt:
        cmd += ["--filter", filt]
    if verbose:
        cmd.append("--verbose")
    result = run(cmd, capture_output=True, text=True)
    if not report.is_file():
        raise Fail(f"test runner failed to start:\n{result.stdout}{result.stderr}")
    data = json.loads(report.read_text())
    for file in data["files"]:
        name = Path(file["file"]).name
        for case in file.get("tests", []):
            say(f"  {'PASS' if case['ok'] else 'FAIL'} {name} > {case['name']}")
            if not case["ok"]:
                say(f"       {case.get('message', '').replace(str(tests) + '/', '')}")
        if file.get("error"):
            say(f"  FAIL {name}: {file['error']}")
    if verbose:
        say(result.stdout)
    failed = data["failed"] + (0 if result.returncode == 0 or data["failed"] else 1)
    return data["passed"], failed


def check_mod(mod: Path, args) -> tuple[bool, Path]:
    info = manifest(mod)
    say(f"\n{info['name']} ({info['id']} {info['version']})")
    out = stage(mod)
    build_native(mod, out)
    ok = lint(out, mod, info["id"])
    up, uf = unit_tests(mod)
    vp, vf = vise_tests(mod, out, getattr(args, "filter", None), getattr(args, "verbose", False))
    total_p, total_f = up + vp, uf + vf
    if total_p + total_f == 0:
        say("  no tests found (add tests/*.test.luau)")
    say(f"  {total_p} passed, {total_f} failed")
    return ok and total_f == 0, out


# ---------------------------------------------------------------- commands

def cmd_list(args) -> int:
    mods = all_mods()
    if not mods:
        say(f"No mods yet. Create one with: modkit new <id>")
    for mod in mods:
        info = manifest(mod)
        extras = []
        if (mod / "native" / "CMakeLists.txt").is_file():
            extras.append("native plugin")
        n = len(list((mod / "tests").glob("*.luau"))) if (mod / "tests").is_dir() else 0
        extras.append(f"{n} test file{'s' if n != 1 else ''}")
        say(f"{info['id']:<24} {info['version']:<8} {info['name']}  ({', '.join(extras)})")
    return 0


def cmd_new(args) -> int:
    mod_id = args.id
    if not MOD_ID_RE.match(mod_id):
        raise Fail("Mod ids use lowercase letters, digits, and dashes (2-48 characters), e.g. traffic-calmer.")
    dest = MODS / mod_id
    if dest.exists():
        raise Fail(f"{dest} already exists.")
    name = args.name or mod_id.replace("-", " ").title()
    stem = mod_id.replace("-", "_")
    swaps = {"__MOD_ID__": mod_id, "__MOD_NAME__": name, "__MOD_STEM__": stem}
    templates = [KIT / "templates" / "luau-mod"]
    if args.native:
        templates.append(KIT / "templates" / "native-plugin")
    for template in templates:
        for src in template.rglob("*"):
            if src.is_dir() or src.name == ".DS_Store":
                continue
            rel = str(src.relative_to(template))
            for key, value in swaps.items():
                rel = rel.replace(key, value)
            target = dest / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            text = src.read_text()
            for key, value in swaps.items():
                text = text.replace(key, value)
            target.write_text(text)
    design = DOCS / mod_id / "spec.md"
    if not design.exists():
        design.parent.mkdir(parents=True, exist_ok=True)
        text = (DOCS / "template" / "new-spec.md").read_text()
        design.write_text(text.replace("__MOD_NAME__", name).replace("__DATE__", time.strftime("%-d %B %Y")))
    say(f"Created {dest} and {design}")
    say(f"Next: write the spec, then modkit spec {mod_id} and modkit test {mod_id}")
    return 0


def cmd_test(args) -> int:
    ok = True
    for mod in pick_mods(args.mods, args.all):
        mod_ok, _ = check_mod(mod, args)
        ok = ok and mod_ok
    say("\nAll checks passed." if ok else "\nSome checks failed.")
    return 0 if ok else 1


def cmd_selftest(args) -> int:
    ok, _ = check_mod(KIT / "tests" / "fixture-mod", args)
    say("\nmodkit self-test passed." if ok else "\nmodkit self-test FAILED.")
    return 0 if ok else 1


def cmd_watch(args) -> int:
    mods = pick_mods(args.mods, args.all)
    roots = [KIT / "lib", KIT / "testlib"] + mods

    def snapshot():
        return {p: p.stat().st_mtime for r in roots for p in r.rglob("*")
                if p.suffix in (".luau", ".json", ".cpp", ".c", ".h", ".hpp", ".txt") and "build" not in p.parts}

    last = None
    say("Watching for changes. Press Ctrl-C to stop.")
    try:
        while True:
            now = snapshot()
            if now != last:
                last = now
                say(f"\n--- {time.strftime('%H:%M:%S')} ---")
                for mod in mods:
                    try:
                        check_mod(mod, args)
                    except Fail as e:
                        say(f"  {e}")
            time.sleep(1)
    except KeyboardInterrupt:
        return 0


def cmd_pack(args) -> int:
    DIST.mkdir(exist_ok=True)
    for mod in pick_mods(args.mods, args.all):
        info = manifest(mod)
        ok, out = check_mod(mod, args)
        if not ok and not args.force:
            raise Fail(f"{info['id']}: not packed because checks failed (use --force to pack anyway).")
        payload = out / "package"
        if payload.exists():
            shutil.rmtree(payload)
        payload.mkdir()
        shutil.copy2(out / "vmod.json", payload / "vmod.json")
        shutil.copytree(out / "scripts", payload / "scripts")
        if (out / "plugins").is_dir():
            shutil.copytree(out / "plugins", payload / "plugins")
        target = DIST / f"{info['id']}-{info['version']}.vmod"
        result = run([sys.executable, "-I", BUNDLE / "tools" / "vise-manage.py", "mod", "pack", payload,
                      "--out", target], capture_output=True, text=True)
        if result.returncode:
            raise Fail(result.stdout + result.stderr)
        scratch = out / "install-check"
        scratch.mkdir()
        for step in (["mod", "install", target, "--target", scratch], ["mod", "verify", "--target", scratch]):
            result = run([sys.executable, "-I", BUNDLE / "tools" / "vise-manage.py", *step],
                         capture_output=True, text=True)
            if result.returncode:
                raise Fail(f"package install check failed:\n{result.stdout}{result.stderr}")
        say(f"  packed and install-checked {target}")
    return 0


# ---------------------------------------------------------------- natives

def build_natives_db() -> None:
    profile = json.loads((RUNTIME / "profiles" / "natives.1.0.2.1.json").read_text())
    # ScriptHook VI's list matches 274 of the 286 signatures VISE's scripts prove, so it comes last.
    second = json.loads(SCRIPTHOOK_SIGS.read_text())
    patches_file = BUNDLE / "tools" / "ragetools-pr-patches.json"
    patches = {p["name"] if "::" in p["name"] else f"{p['namespace']}::{p['name']}": p
               for p in json.loads(patches_file.read_text())["patches"]} if patches_file.is_file() else {}
    usage: dict[str, dict[str, list[str]]] = {}
    sources = [BUNDLE / "scripts", KIT / "lib", MODS]
    for root in sources:
        if not root.is_dir():
            continue
        for script in root.rglob("*.luau"):
            if "build" in script.parts:
                continue
            text = script.read_text(errors="replace")
            for found in NATIVE_CALL_RE.finditer(text):  # calls are often split over several lines
                name, sig = found.groups()
                where = f"{script.relative_to(root.parent)}:{text.count(chr(10), 0, found.start()) + 1}"
                usage.setdefault(name, {}).setdefault(sig, []).append(where)
    NATIVES_DB.parent.mkdir(parents=True, exist_ok=True)
    tmp = NATIVES_DB.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    db = sqlite3.connect(tmp)
    db.executescript("""
        CREATE TABLE natives(name TEXT PRIMARY KEY, namespace TEXT, short TEXT, hash TEXT, rva TEXT,
            sig TEXT, sig_source TEXT, params TEXT, severity TEXT, categories TEXT, note TEXT,
            examples TEXT, other_sigs TEXT);
        CREATE VIRTUAL TABLE natives_fts USING fts5(name, words, params, note, tokenize='unicode61');
    """)
    for n in profile["natives"]:
        name = n["name"]
        ns, short = name.split("::", 1)
        patch = patches.get(name, {})
        seen = usage.get(name, {})
        ranked = sorted(seen.items(), key=lambda kv: -len(kv[1]))
        # Only VISE's own scripts are evidence for a signature: our mods could repeat a wrong guess.
        proven = {s: count for s, places in ranked if (count := sum(w.startswith("scripts/") for w in places))}
        sig, source = None, None
        if n.get("verified_x64_sig"):
            sig, source = n["verified_x64_sig"], "binary-verified (profile)"
        elif patch.get("verified_x64_sig"):
            sig, source = patch["verified_x64_sig"], "binary-verified (ABI audit)"
        elif proven:
            sig = max(proven, key=lambda s: proven[s])
            source = f"used by {proven[sig]} VISE script call(s)"
        elif n["hash"].upper().replace("0X", "0x") in second:
            sig, confidence = second[n["hash"].upper().replace("0X", "0x")]
            source = f"ScriptHook VI, {confidence} (not proven by VISE)"
        examples = [w for _, places in ranked for w in places][:5]
        others = [s for s, _ in ranked if s != sig]
        db.execute("INSERT INTO natives VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            name, ns, short, n["hash"], n.get("rva"), sig, source, patch.get("upstream_sig"),
            patch.get("severity"), ",".join(patch.get("categories", [])), patch.get("note"),
            json.dumps(examples), json.dumps(others)))
        words = " ".join([ns, short.strip("_").replace("_", " ")])
        db.execute("INSERT INTO natives_fts VALUES(?,?,?,?)",
                   (name, words, patch.get("upstream_sig") or "", patch.get("note") or ""))
    db.commit()
    db.close()
    tmp.replace(NATIVES_DB)


def natives_db() -> sqlite3.Connection:
    stale = not NATIVES_DB.is_file() or any(
        p.stat().st_mtime > NATIVES_DB.stat().st_mtime
        for p in (RUNTIME / "profiles" / "natives.1.0.2.1.json", SCRIPTHOOK_SIGS, Path(__file__)))
    if stale:
        build_natives_db()
    db = sqlite3.connect(NATIVES_DB)
    db.row_factory = sqlite3.Row
    return db


HAZARD = {"critical_crash_hazard": "CRASH RISK", "high_abi_mismatch": "ABI MISMATCH",
          "medium_behavior_stub": "may be a stub", "info_any_upgrade": None}


def show_native(row, full: bool) -> None:
    sig = row["sig"] or "unknown (check the ABI before calling)"
    say(f"{row['name']}  {sig}")
    if full:
        say(f"  hash {row['hash']}  rva {row['rva']}")
        say(f"  signature source: {row['sig_source'] or 'none'}")
        if row["params"]:
            say(f"  rage.tools params: {row['params']}")
        if json.loads(row["other_sigs"]):
            say(f"  other signatures seen: {', '.join(json.loads(row['other_sigs']))}")
        if row["categories"]:
            say(f"  audit: {row['severity']} ({row['categories']})")
        if row["note"]:
            say(f"  note: {row['note']}")
        for where in json.loads(row["examples"]):
            say(f"  example: {where}")
        if row["sig"]:
            say(f'  call: vise.native.call("{row["name"]}", "{row["sig"]}", ...)')
    else:
        flag = HAZARD.get(row["severity"] or "")
        if flag:
            say(f"  ! {flag}: {row['categories']}")


def cmd_natives(args) -> int:
    db = natives_db()
    if args.rebuild:
        build_natives_db()
        db = natives_db()
        say(f"Rebuilt {NATIVES_DB}")
        if not args.query:
            return 0
    query = " ".join(args.query).strip()
    if not query:
        raise Fail("Give search words, a NAMESPACE::NAME, or a 0x hash. Example: modkit natives vehicle speed")
    where, params = [], []
    if args.namespace:
        where.append("n.namespace = ?")
        params.append(args.namespace.upper())
    if args.known_sig:
        where.append("n.sig IS NOT NULL")
    if args.safe:
        where.append("(n.severity IS NULL OR n.severity IN ('info_any_upgrade', 'medium_behavior_stub'))")
    filters = (" AND " + " AND ".join(where)) if where else ""
    exact = db.execute(f"SELECT * FROM natives n WHERE (n.name = ? OR n.short = ? OR lower(n.hash) = lower(?)){filters}",
                       [query.upper(), query.upper(), query, *params]).fetchall()
    if exact:
        rows = exact
    else:
        terms = [re.sub(r"[^A-Za-z0-9_]", "", t) for t in query.replace("::", " ").split()]
        match = " AND ".join(f'"{t}"*' for t in terms if t)
        rows = db.execute(
            f"SELECT n.* FROM natives_fts f JOIN natives n ON n.name = f.name WHERE natives_fts MATCH ?{filters} "
            f"ORDER BY (n.sig IS NULL), bm25(natives_fts, 10.0, 5.0, 1.0, 0.5) LIMIT ?",
            [match, *params, args.limit]).fetchall()
    if args.json:
        say(json.dumps([dict(r) | {"examples": json.loads(r["examples"]), "other_sigs": json.loads(r["other_sigs"])}
                        for r in rows], indent=2))
        return 0
    if not rows:
        say("No natives matched.")
        return 1
    for row in rows:
        show_native(row, full=bool(exact) or len(rows) == 1)
    if not exact and len(rows) >= args.limit:
        say(f"(showing {args.limit}; use --limit or more words to narrow it down)")
    return 0


def cmd_doctor(args) -> int:
    checks = [
        ("Luau interpreter", RUNTIME / "bin" / "luau"),
        ("VISE offline runner", RUNTIME / "bin" / "vise-mod-test"),
        ("VISE Luau plugin", RUNTIME / "bin" / "libvise-luau.so"),
        ("VISE bundle", BUNDLE / "tools" / "vise-manage.py"),
        ("VISE SDK (native plugins)", SDK / "include" / "vise.hpp"),
        ("Luau language server", LSP),
    ]
    ok = True
    for label, path in checks:
        present = path.exists()
        ok = ok and present
        say(f"{'ok ' if present else 'MISSING'}  {label}: {path}")
    for tool in ("cmake", "ninja", "x86_64-w64-mingw32-g++"):
        found = shutil.which(tool)
        ok = ok and bool(found)
        say(f"{'ok ' if found else 'MISSING'}  {tool}: {found or 'not on PATH'}")
    say(f"Mods: {len(all_mods())} under {MODS}")
    return 0 if ok else 1


def specs(names: list[str], everything: bool = False) -> list[Path]:
    """The design specs of the named mods, or of the mod in the current folder."""
    known = sorted(path.parent.name for path in DOCS.glob("*/spec.md"))
    if everything:
        names = known
    elif not names:
        here = Path.cwd().resolve()
        names = [name for name in known if any((root / name) in (here, *here.parents) for root in (MODS, DOCS))]
    if not names:
        raise Fail(f"Name a mod. Specs: {', '.join(known)}")
    missing = [name for name in names if name not in known]
    if missing:
        raise Fail(f"No spec for {', '.join(missing)}. Specs: {', '.join(known)}")
    return [DOCS / name / "spec.md" for name in names]


def cmd_brief(args) -> int:
    try:
        found = spec.sections(specs([args.id] if args.id else [])[0])
    except spec.SpecError as error:
        raise Fail(str(error)) from error
    if args.section:
        title = args.section.strip().casefold()
        available = ", ".join(name for name, _ in found)
        found = [(name, lines) for name, lines in found if name.casefold() == title]
        if not found:
            raise Fail(f"No section named '{args.section}'. Available: {available}")
    say("\n\n".join("\n".join([f"## {name}", *lines]) for name, lines in found))
    return 0


def cmd_spec(args) -> int:
    """Makes the styled PDF and the README card of a spec, or the pictures for the README."""
    try:
        if args.art:
            for path in spec.art(DOCS / "art" / "titles.md", DOCS / "template"):
                say(f"Wrote {path.relative_to(PROJECTS)}")
            return 0
        for source in specs(args.mods, args.all):
            output, pages = spec.build(source, DOCS / "template")
            say(f"Wrote {output.relative_to(PROJECTS)} ({pages} pages) and card.png")
    except spec.SpecError as error:
        raise Fail(str(error)) from error
    return 0


def main() -> int:
    os.environ["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + os.environ.get("PATH", "")
    parser = argparse.ArgumentParser(prog="modkit", description=__doc__.split("\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("list", help="list mods")
    p.set_defaults(fn=cmd_list)

    p = sub.add_parser("brief", help="read a mod's design spec as plain text")
    p.add_argument("id", nargs="?")
    p.add_argument("--section", help="read one section by its heading")
    p.set_defaults(fn=cmd_brief)

    p = sub.add_parser("spec", help="make the styled PDF of a design spec")
    p.add_argument("mods", nargs="*")
    p.add_argument("--all", action="store_true")
    p.add_argument("--art", action="store_true", help="draw the README pictures instead")
    p.set_defaults(fn=cmd_spec)

    p = sub.add_parser("new", help="create a mod from the template")
    p.add_argument("id")
    p.add_argument("--name")
    p.add_argument("--native", action="store_true", help="also add a C++ native plugin")
    p.set_defaults(fn=cmd_new)

    for name, fn, text in (("test", cmd_test, "stage, lint, compile, and test mods"),
                           ("watch", cmd_watch, "re-run tests when files change"),
                           ("pack", cmd_pack, "test, then build and install-check a .vmod")):
        p = sub.add_parser(name, help=text)
        p.add_argument("mods", nargs="*")
        p.add_argument("--all", action="store_true")
        p.add_argument("--filter")
        p.add_argument("--verbose", action="store_true")
        if name == "pack":
            p.add_argument("--force", action="store_true")
        p.set_defaults(fn=fn)

    p = sub.add_parser("natives", help="search the native function database")
    p.add_argument("query", nargs="*")
    p.add_argument("--namespace", "--ns")
    p.add_argument("--known-sig", action="store_true", help="only natives with a known signature")
    p.add_argument("--safe", action="store_true", help="hide natives with ABI or crash warnings")
    p.add_argument("--limit", type=int, default=20)
    p.add_argument("--json", action="store_true")
    p.add_argument("--rebuild", action="store_true")
    p.set_defaults(fn=cmd_natives)

    p = sub.add_parser("selftest", help="test modkit's own libraries and simulator")
    p.add_argument("--filter")
    p.add_argument("--verbose", action="store_true")
    p.set_defaults(fn=cmd_selftest)

    p = sub.add_parser("doctor", help="check that the tools are in place")
    p.set_defaults(fn=cmd_doctor)

    args = parser.parse_args()
    try:
        return args.fn(args)
    except BrokenPipeError:
        # Readers such as head may close the output stream before the command finishes.
        with open(os.devnull, "w") as sink:
            os.dup2(sink.fileno(), sys.stdout.fileno())
        return 0
    except Fail as e:
        say(f"modkit: {e}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
