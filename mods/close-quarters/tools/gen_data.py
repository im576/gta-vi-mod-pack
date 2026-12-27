"""Writes cq_book_data.luau (which movements exist) and cq_models.luau (which furniture works).

    python3 -I tools/gen_data.py <vi-data checkout>

vi-data (https://github.com/ragetools/vi-data) lists the game's own clip names, lengths and object
sizes. Every clip is looked up there, so a name that isn't in the game stops the build.
"""
import json
import re
import struct
import sys
from pathlib import Path

DATA = Path(sys.argv[1])
LIB = Path(__file__).resolve().parents[1] / "mod/scripts/lib"
M64 = (1 << 64) - 1

CLIPS = {}
for file in sorted((DATA / "clips").rglob("*.json")):
    for name, clips in json.loads(file.read_text()).items():
        CLIPS.setdefault(name, {}).update({c["name"]: c["duration"] for c in clips})

SAFEHOUSE = "scripted@safehouse@partner_interactions@ch%d@%s@%s"
COUPLES = "scripted@non_interactive_events@interaction@couples@"
HER = "gameplay@locomotion@female_character@interactions@lucia@relationship@with_jason@"
HIM = "gameplay@locomotion@male_character@interactions@jason@relationship@with_lucia@"
HER_DANCE = "gameplay@locomotion@female_character@lucia@special@dance@%s@relationship@with_jason@style_a@"
HIS_DANCE = "gameplay@locomotion@male_character@jason@special@dance@%s@relationship@with_lucia@style_a@"

positions = []


def pair(name, dict_, roles):
    """The two people's clips for one movement: ("name for a", "name for b", milliseconds)."""
    have = CLIPS.get(dict_, {})
    if roles == "story":
        names = (f"{name}_jason", f"{name}_lucia")
    elif roles == "facing":
        names = (f"jason_0_{name}", f"lucia_0_{name}")
    else:
        first = f"{name}_ped_00"
        names = (first if first in have else name, f"{name}_ped_01")
    if not all(n in have for n in names):
        return None
    return (names[0], names[1], round(1000 * min(have[n] for n in names)))


def add(place, style, key, dict_, roles, loop, into=(), back=(), beats=(), leave=(), quick=(), finish=(),
        player=None, gap=None, held=None, dicts=None):
    """One position. Missing extras are dropped; a missing loop drops the position."""
    main = pair(loop, dict_, roles)
    if main is None:
        return False

    def several(names):
        found = []
        for name in names:
            where = (dicts or {}).get(name, dict_)
            clip = pair(name, where, roles)
            if clip:
                found.append(clip + ((where,) if where != dict_ else ()))
        return found

    positions.append({
        "place": place, "style": style, "id": f"{style}.{key}", "dict": dict_,
        "roles": "any" if roles == "any" else "mf", "player": player, "loop": main,
        "into": several(into), "back": several(back), "beats": several(beats), "leave": several(leave),
        "quick": several(quick), "finish": several(finish), "gap": gap, "held": held,
    })
    return True


def kisses(prefix):
    return [f"{prefix}_{s}" for s in ("single_kiss_01", "double_kiss_01", "single_kiss_02", "double_kiss_02",
                                      "kiss_single_01", "kiss_double_01", "kiss_single_02", "kiss_double_02")]


def idles(prefix, other):
    return [f"{prefix}_idle_{n:02d}" for n in (1, 2)] + [f"{prefix}_idle_{other}_{n:02d}" for n in range(1, 6)]


# The story's own partner scenes, joined up in the order the game plays them.
for player in ("jason", "lucia"):
    other = "lucia" if player == "jason" else "jason"
    who = "m" if player == "jason" else "f"

    def leaving(prefix):
        # Everyone up together when the game has it, then the player first.
        return [f"{prefix}_exit_together", f"{prefix}_exit_{player}", f"{prefix}_exit_player",
                f"{prefix}_player_exit", f"{prefix}_exit"]

    for chapter in (4, 3, 5, 2, 1):
        for place, scene, lead in (("bed", "bed", ""), ("sofa", "couch", ""), ("counter", "kitchen", "leancounter_"),
                                   ("rail", "balcony", ""), ("shower", "shower", "")):
            dict_ = SAFEHOUSE % (chapter, scene, player)
            if dict_ not in CLIPS:
                continue
            style = f"{scene}{chapter}{who}"
            have = CLIPS[dict_]
            finish = sorted({re.sub(r"_(jason|lucia)$", "", c) for c in have
                             if re.search(r"(^|_)ending_\w*(jason|lucia)$", c) and "sleep" not in c
                             and "leancellphone" not in c and "stitch" not in c})

            def put(key, loop, into=(), back=(), beats=(), leave=()):
                def first(names):
                    return next(([n] for n in names if pair(n, dict_, "story")), [])
                add(place, style, key, dict_, "story", loop, into=into, back=back, beats=beats,
                    leave=first(leave), finish=finish, player=who)

            if scene == "shower":
                out = ["makeout_trans_am", "makeout_outro"]
                put("am", "am_loop", into=["shower_to_am"], back=out, beats=["am_single_kiss_01", "am_single_kiss_02"])
                put("kiss", "makeout_loop", into=["am_trans_makeout", "makeout_intro"])
                continue
            L = lead
            a = "a_base" if scene == "bed" else L + "a_loop"
            put("a", a, into=[f"{L}a_enter_{player}_lf", f"{L}enter_lside_lf", "enter_l_lf", "enter_lf"][:4],
                back=[L + "am_to_a"], beats=idles(L + "a", other), leave=leaving(L + "a"))
            put("am", L + "am_loop", into=[L + "a_to_am"], leave=leaving(L + "am"))
            b = L + "b" if pair(L + "b_loop", dict_, "story") else "b"
            put("b", b + "_loop", into=[L + "am_to_b"], back=[b + "_makeout_outro", "makeout_trans_b"],
                beats=kisses(b), leave=leaving(b))
            made = "makeout" if scene == "balcony" and player == "jason" else b + "_makeout"
            if not pair(made + "_loop", dict_, "story"):
                made = "makeout"
            put("bk", made + "_loop", into=["b_trans_makeout", made + "_intro"])
            put("bm", "bm_loop", into=["b_makeout_outro", "b_to_bm"], beats=kisses("bm"))
            put("c", "c_loop", into=["bm_to_c"] if pair("bm_loop", dict_, "story") else ["b_makeout_outro", "b_to_c"],
                back=["c_makeout_outro"], beats=kisses("c"))
            put("ck", "c_makeout_loop", into=["c_makeout_intro"])
            put("cm", "cm_loop", into=["c_makeout_outro", "c_to_cm"], beats=kisses("cm"))
            put("d", "d_loop", into=["cm_to_d"], back=["d_makeout_outro"], beats=kisses("d"))
            put("dk", "d_makeout_loop", into=["d_makeout_intro"])
            if scene == "bed":
                put("rest", "ending_bed_sleep_cuddle")

# Couples the game puts on its streets and beaches. Either person may take either part.
for mood in ("tame", "lewd"):
    def couple(places, style, key, kind, base, beats, leave="exit", quick="hard_exit"):
        for place in places:
            add(place, f"{style}_{mood}", key, COUPLES + f"{mood}@{kind}", "any", f"{base}_loop",
                beats=[f"{base}_{b}" for b in beats], leave=[f"{base}_{x}" for x in leave.split()][:1],
                quick=[f"{base}_{quick}"])

    LYING = ("lounger", "towel", "bed")
    couple(LYING, "lying", "1", "lounger", "lying", ["action"], "exit" if mood == "tame" else "exit_left", "quickexit")
    couple(("lounger",), "lounging", "1", "lounger", "sit" if mood == "tame" else "sitting", ["action"],
           "exit" if mood == "tame" else "exit_left", "quickexit")
    SEATS = ("sofa", "bench")
    LEANS = ("wall", "rail", "counter", "vehicle")
    STANDS = ("ground", "shower", "water")
    if mood == "tame":
        for n in (1, 2, 3):
            couple(SEATS, "sit", str(n), "sit", f"sit_var_0{n}", ["idle"])
        for n in (1, 2, 3):
            couple(SEATS + ("vehicle",), "sitlean", str(n), "sit_lean", f"sit_lean_var_0{n}", ["idle"])
        for n in range(1, 6):
            couple(LEANS, "lean", str(n), "stand_lean", f"stand_lean_var_0{n}", ["idle"])
        for n in range(1, 5):
            couple(STANDS, "stand", str(n), "stand", f"stand_var_0{n}", ["idle"])
    else:
        couple(SEATS, "sit", "1", "sit", "sit_no_lean", ["idle_01", "idle_02"])
        couple(SEATS + ("vehicle",), "sitlean", "1", "sit_lean", "sit_lean_var_01", ["idle_01", "idle_02"])
        couple(LEANS, "lean", "1", "stand_lean", "stand_lean", ["idle_01", "idle_02"])
        couple(STANDS, "stand", "1", "stand", "stand", ["idle_01"])

# Face to face, anywhere: the clips behind the game's own partner menu. They start from where the
# two people stand, so each has the distance it was made for (forward m, sideways m, degrees),
# measured by ViceNET (MIT). `held` is the distance once the arms are round each other.
OPEN = ("ground", "wall", "vehicle", "water", "shower", "bed")
for who, base, dance in (("m", HIM, HIS_DANCE), ("f", HER, HER_DANCE)):
    for place in OPEN:
        def facing(key, set_, loop, into, gap, held=None, beats=(), leave=()):
            add(place, f"kiss{who}" if "kiss" in set_ else f"hold{who}", key, base + set_, "facing", loop, into=[into],
                beats=beats, leave=leave, player=who, gap=gap, held=held)

        facing("tender", "kissing@tender_kiss", "loop", "intro_action", (0.85, 0, 180))
        facing("passionate", "kissing@passionate_kiss", "loop", "intro_action", (0.96, 0, 180))
        facing("long", "hold@kissing@passionate_kiss@var01", "action_loop", "intro_action", (0.59, 0.05, 180),
               (0.27, 0.07, 188), ["idle_loop"], ["outro_action"])
        facing("hug", "hold@hugging@var01", "action_loop", "intro_action", (0.63, 0, 180), (0.29, 0, 180),
               ["idle_loop"], ["outro_action"])
        if place == "ground":
            facing("playful", "playful_hugging@var01", "loop", "intro_action", (0.55, -0.03, 180))
            facing("close", "supportive_hug@var01", "loop", "intro_action", (0.91, 0, 180))
    for music in ("rock", "hiphop"):
        root = dance % music
        add("ground", f"dance{who}", music, root + "loop", "facing", "loop_lf", into=["intro_action"],
            beats=["flourish_a_lf", "flourish_b_lf"], leave=["outro_action_lf"], player=who, gap=(0.6, 0, 180),
            dicts={"intro_action": root + "intro", "flourish_a_lf": root + "flourish@var_a",
                   "flourish_b_lf": root + "flourish@var_b", "outro_action_lf": root + "outro"})

ids = [(p["place"], p["id"]) for p in positions]
assert len(ids) == len(set(ids)), "two positions share a name"


def quote(s):
    return '"' + s + '"'


def clip(c):
    extra = f", {quote(c[3])}" if len(c) > 3 else ""
    return f"{{ {quote(c[0])}, {quote(c[1])}, {c[2]}{extra} }}"


# How the mod knows someone is in a safehouse shower: the clips the game plays there.
showers = []
for name, clips in sorted(CLIPS.items()):
    if re.match(r"scripted@safehouse@shower@ch\d_safehouse@(jason|lucia)$", name):
        who = name.rsplit("@", 1)[1]
        for c in sorted(clips):
            if c.endswith("_" + who) and "exit" not in c and ("enter_chapter" in c or "neutral_base" in c or "lather" in c):
                showers.append((name, c, round(1000 * clips[c])))
washes = {w: [next(s for s in showers if s[0].endswith("ch3_safehouse@" + w) and s[1] == c)
              for c in [p + n + "_" + w for n in ("neutral_base", "headlather_mid", "bodylather_mid", "l_armlather_mid", "r_armlather_mid")]]
          for w, p in (("jason", ""), ("lucia", "lucia_"))}

# Positions that differ only in the place share one row.
rows = {}
for p in positions:
    rows.setdefault(p["id"], dict(p, places=[]))["places"].append(p["place"])

out = ["--!nocheck",
       "-- GENERATED by mods/close-quarters/tools/gen_data.py from vi-data's clip lists. Do not edit by hand.",
       "-- Each movement is { clip for the first person, clip for the second, milliseconds, other dictionary? }.",
       "return {"]
for row in rows.values():
    parts = [f"id = {quote(row['id'])}", f"style = {quote(row['style'])}",
             "places = { " + ", ".join(map(quote, row["places"])) + " }",
             f"roles = {quote(row['roles'])}", f"dict = {quote(row['dict'])}", f"loop = {clip(row['loop'])}"]
    if row["player"]:
        parts.append(f"player = {quote(row['player'])}")
    for field in ("into", "back", "beats", "leave", "quick", "finish"):
        if row[field]:
            parts.append(f"{field} = {{ " + ", ".join(map(clip, row[field])) + " }")
    for field in ("gap", "held"):
        if row[field]:
            parts.append(f"{field} = {{ " + ", ".join(f"{v:g}" for v in row[field]) + " }")
    out.append("    { " + ", ".join(parts) + " },")
out.append("} :: { any }")
(LIB / "cq_book_data.luau").write_text("\n".join(out) + "\n")

seen = [s for s in showers if "enter" in s[1] or "neutral_base_" + s[0].rsplit("@", 1)[1] in s[1]]
wash = ["--!nocheck",
        "-- GENERATED by mods/close-quarters/tools/gen_data.py from vi-data's clip lists. Do not edit by hand.",
        "-- What the game plays on someone in a safehouse shower (`seen`), and the washing movements the",
        "-- mod can ask for (`moves`): { dictionary, clip, milliseconds }.",
        "return {", "    seen = {"]
wash += [f"        {{ {quote(d)}, {quote(c)} }}," for d, c, _ in seen] + ["    },"]
for w, letter in (("jason", "m"), ("lucia", "f")):
    wash += [f"    {letter} = {{"] + [f"        {{ {quote(d)}, {quote(c)}, {ms} }}," for d, c, ms in washes[w]] + ["    },"]
wash.append("}")
(LIB / "cq_wash.luau").write_text("\n".join(wash) + "\n")

# ---- furniture ---------------------------------------------------------------------------------


def rotl(x, r):
    return ((x << r) | (x >> (64 - r))) & M64


def fmix(k):
    k ^= k >> 33
    k = k * 0xFF51AFD7ED558CCD & M64
    k ^= k >> 33
    k = k * 0xC4CEB9FE1A85EC53 & M64
    return k ^ k >> 33


def model_key(name):
    """The game's 64-bit model key: the low half of MurmurHash3_x64_128, seed 0."""
    data = name.encode()
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F
    h1 = h2 = 0
    blocks = len(data) // 16
    for i in range(blocks):
        k1, k2 = struct.unpack_from("<QQ", data, i * 16)
        h1 ^= rotl(k1 * c1 & M64, 31) * c2 & M64
        h1 = ((rotl(h1, 27) + h2) * 5 + 0x52DCE729) & M64
        h2 ^= rotl(k2 * c2 & M64, 33) * c1 & M64
        h2 = ((rotl(h2, 31) + h1) * 5 + 0x38495AB5) & M64
    tail = data[blocks * 16:].ljust(16, b"\0")
    k1, k2 = struct.unpack("<QQ", tail)
    if len(data) % 16 > 8:
        h2 ^= rotl(k2 * c2 & M64, 33) * c1 & M64
    if len(data) % 16:
        h1 ^= rotl(k1 * c1 & M64, 31) * c2 & M64
    h1 ^= len(data)
    h2 ^= len(data)
    h1 = (h1 + h2) & M64
    h2 = (h2 + h1) & M64
    h1, h2 = fmix(h1), fmix(h2)
    return (h1 + h2) & M64


assert model_key("player_story000_00") == 0x6B13B6B43F959856

SKIP = re.compile(r"slod|_lod|debris|rubbish|burnt|des_|crib|animal|dog|homeless|medical|prison|bunker|^cs_|^ld_|"
                  r"work|press|broken|dirty|trash|pillow|sheet|blanket|cushion|frame|tray|stack|fold|basket|cvar|"
                  r"prop_am_sofa_\d+\w_1s")
KINDS = [
    ("B", r"_bed_(double|queen|king|twin|ky|bk|love|nm)|prop_am_furnset02_bed_queen|prop_am_code_ib_bed_"),
    ("L", r"prop_am_lounger_|yacht_sunbed"),
    ("S", r"prop_am_sofa_\d|modular_couches"),
    ("N", r"prop_am_bench_(\d|garden|int)|ffl_bench|lobby_bench"),
    ("H", r"shower_01a$|shower_stall|shower_tap|shower_door|curtain_shower|shower_curtain"),
    ("T", r"garden_hottub|prop_am_bathtub"),
    ("C", r"mint_counter_(cafe|coffee|conv|retail)|prop_am_counter_cafe|mint_kitchen_table|yacht_dining_table"),
    ("W", r"prop_am_towel_beach"),
    # Where the free camera is worth having. No scene starts here.
    ("I", r"mint_counter_tattoo|prop_am_table_massage|prop_am_chair_tattoo"),
    ("R", r"prop_am_chair_(barber|hair)"),
]
objects = json.loads((DATA / "objects.json").read_text())["objects"]
found = {}
for thing in objects:
    name, box = thing["name"], thing.get("archetype")
    if SKIP.search(name) or not box or "bb_max" not in box:
        continue
    kind = next((k for k, pattern in KINDS if re.search(pattern, name)), None)
    if kind:
        found[name] = (kind, box["bb_min"], box["bb_max"])


def xyz(v):
    return (v["x"], v["y"], v["z"]) if isinstance(v, dict) else tuple(v[:3])


lines, names = [], []
for name, (kind, low, high) in sorted(found.items(), key=lambda kv: (kv[1][0], kv[0])):
    low, high = xyz(low), xyz(high)
    size = [high[i] - low[i] for i in range(3)]
    wide, deep = max(size[:2]), min(size[:2])
    # Two people have to fit: no footstools, folded towels, cushions or till tops.
    if kind in "SNB" and wide < 1.2 or kind == "C" and (wide < 0.9 or not 0.7 < high[2] < 1.2) \
            or kind == "L" and (deep < 0.6 or wide < 1.8 or high[2] < 0.2) or kind == "W" and wide < 1.5:
        continue
    cm = [min(999, max(0, round(100 * v))) for v in (high[2], size[0], size[1])]
    lines.append(f"{kind}{model_key(name):016X}" + "".join(f"{v:03d}" for v in cm))
    names.append((kind, name, cm))
assert len(set(l[1:17] for l in lines)) == len(lines)

(LIB / "cq_models.luau").write_text(f'''--!strict
-- GENERATED by mods/close-quarters/tools/gen_data.py from vi-data's object list. Do not edit by hand.
-- The furniture the mod knows: a letter for the kind, 16 hex digits of model key, then the top's
-- height, the width and the depth in centimetres, three digits each.
return "{"".join(lines)}"
''')

if "--list" in sys.argv:
    for kind, name, cm in names:
        print(kind, name, cm)
counts = {}
for p in positions:
    counts[p["place"]] = counts.get(p["place"], 0) + 1
print(len(rows), "positions", counts)
print(len(lines), "pieces of furniture", {k: sum(l[0] == k for l in lines) for k, _ in KINDS})
