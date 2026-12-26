# GTA VI mod development (VISE 0.9.9, offline)

Mods are VISE Luau scripts for GTA VI build 1.0.2.1. There is no game on this machine: every
check runs in VISE's offline runner against a fake game. Passing tests proves the mod's logic
and native usage, not how it looks or behaves in the real game.

## Start a feature

1. Read the mod's design with `modkit brief <id>`, or one part of it with `--section "<heading>"`,
   then check `docs/<id>/build-notes.md` for work in progress.
   `docs/<id>/spec.md` is the source of truth for gameplay. The PDF next to it is made from it.
   For a REF or UI ID, look in `docs/<id>/images/` and read the caption in the spec.
   Open the saved image or diagram when the task depends on a visual detail.
2. Implement a named requirement or a behavior the user described. Use its requirement ID
   in the test if one exists. Mark open design choices as questions in `docs/<id>/build-notes.md`.
   If the choice would change what players do or earn, get the user's input before deciding it.
3. Find existing code in `mods/speed-reminder/` and the shared libraries before adding another
   helper. Use `modkit natives <name>` to check any calls your change will introduce.
4. Run `modkit test <id>` for the affected mod. Run `modkit test --all` after shared changes.
   Use `modkit pack <id>` when a package is needed. Record the outcome and any specific
   in-game check the feature still needs in `docs/<id>/build-notes.md`.
5. After changing a spec, run `modkit spec <id>`. For a new mod or a new version, update the tables in
   `README.md` and `docs/README.md` and the mod's page, `docs/<id>/README.md`.

## Layout

- `docs/<id>/` has one mod's page, design spec, pictures and build notes. `docs/template/` is the look
  every spec shares; its README lists what a spec can contain.
- `mods/<id>/mod/` is what ships: `vmod.json` and `scripts/` (libraries in `scripts/lib/`).
- `mods/<id>/tests/*.test.luau` are offline tests. `mods/<id>/native/` is an optional C++ plugin.
- `modkit/lib/` holds shared `mk_*` gameplay libraries and `modkit/testlib/mk_sim.luau` the
  simulated world for tests. VISE's own libraries live in
  `~/Developer/GTA-VI-Modding/upstream/VISE-Runner-Bundle-0.9.9-windows-x64/scripts/lib`
  (vehicle_helpers, vise_helpers, math_helpers, npc_director, mission_flow, ui_kit, ...).
  Read those before writing a new helper.

## Commands (`modkit/bin/modkit`)

| Command | Does |
| --- | --- |
| `modkit new <id> [--native]` | Create a mod and its design spec from the templates |
| `modkit brief [<id>] [--section "<heading>"]` | Read a design spec as plain text |
| `modkit spec <id>` | Make the styled PDF and the card picture from `docs/<id>/spec.md`. `--art` draws the README pictures |
| `modkit test [<id>...]` | Bundle required libraries, lint (VISE validator + luau-lsp), compile the native plugin, run the tests |
| `modkit natives <words or NAME or 0xHASH> [--json]` | Search the 6,829 natives with signatures, hazards, and examples |
| `modkit pack <id>` | Test, then write and install-check `modkit/dist/<id>-<version>.vmod` |
| `modkit selftest` | Test the shared libraries and simulator |
| `modkit watch <id>` | Re-test on every save |

## Rules for writing mods

1. Look up every native with `modkit natives` before calling it. Use the printed signature
   exactly. If it says `unknown`, find a VISE script that calls it or avoid it. A signature
   labelled `not proven by VISE` may be used, but list what depends on it in the in-game checks. Never call a
   native flagged `CRASH RISK` or `ABI MISMATCH` without reading its note.
2. Call natives only inside `vise.on_tick` (not at load, not in `vise.ui` callbacks), always
   through `pcall`, and check handles with `vise.native.handle_valid`.
3. `print` does not exist; use `vise.log`. Libraries load with `require("name")` from
   `scripts/lib/`. Installed mods share one `scripts/lib`, so give mod-specific libraries a
   unique prefix.
4. Keep game-independent logic in its own library so it can be tested without fakes.
5. Every behaviour change gets a test. Use `mk_sim` for drives, NPC movement, and entering or
   leaving vehicles; use `T.fake`/`T.calls` from `vise_test` to pin exact native arguments.
   Fakes ignore arguments, so mk_sim answers entity queries for one focused entity at a time.
6. Finish with `modkit test <id>` passing, and say plainly what still needs the live game.

## Debugging

- `modkit test <id> --verbose` prints the scripts' `vise.log` lines; `--filter <text>` runs
  matching tests. Reports: `modkit/build/<id>/test-report.json` and `junit.xml`.
- The VISE MCP server in `.vscode/mcp.json` talks to a live game through DevBridge. It has no
  game to talk to yet, so use the offline tests.
