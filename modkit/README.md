# modkit

The mod development framework for this workspace. See `../AGENTS.md` for the commands and the
rules mods follow; this file covers how modkit itself works.

## Pieces

- `modkit.py`: the command-line tool (`bin/modkit` runs it with Homebrew Python).
- `lib/`: shared gameplay libraries shipped inside mods.
  - `mk_driving`: the player's driven vehicle, speed in m/s, mph, and km/h, the driver-seat
    check, and vehicle-change detection. Built on VISE's `vehicle_helpers`.
  - `mk_latch`: threshold with hysteresis and hold time, for any noisy reading.
  - `mk_cooldown`: at most once per N seconds of game time.
- `testlib/mk_sim.luau`: simulated peds and vehicles for tests: acceleration and braking,
  movement along GTA headings, entering and leaving vehicles, seats, NPCs that walk to a point,
  follow, or flee, and despawning. It drives the natives mods read through `vise_test` fakes.
- `runtime/`: Apple Silicon builds of VISE's offline runner (`vise-mod-test`, the Luau plugin),
  the Luau 0.751 interpreter, `vise_test.luau`, and the natives profile. `SOURCES.md` has the
  source commits, checksums, and the one macOS patch.
- `spec.py`: turns `docs/<id>/spec.md` into the styled PDF and draws the README pictures, using the look in
  [`docs/template/`](../docs/template/README.md) and headless Chromium.
- `templates/`: what `modkit new` copies. `--native` adds a C++ plugin cross-compiled with
  MinGW-w64 against the VISE SDK.
- `tests/fixture-mod/`: `modkit selftest`.

## How a build works

`modkit test` copies `mods/<id>/mod` to `build/<id>/`, follows every `require()` and copies the
libraries it needs (the mod's own first, then `lib/`, then VISE's `scripts/lib`), lints the
result, compiles `native/` into `plugins/*.asi`, and runs the tests in the offline runner.
`modkit pack` packs that same folder with VISE Manager and installs it into a scratch runner
folder to verify the package.

## Natives database

`modkit natives` builds `natives/natives.sqlite` on first use and again whenever the profile
changes, or on `--rebuild`. Sources: the 1.0.2.1 natives profile (names, hashes, RVAs), VISE's
ABI audit (verified signatures, rage.tools parameter lists, crash and ABI hazards), and every
`vise.native.call` in VISE's scripts and these mods (signatures in real use, with file and line).
Where VISE has no signature, the one from ScriptHook VI's native list is shown and labelled
`not proven by VISE`. That list agrees with 274 of the 286 signatures VISE's scripts prove.
Natives with no known signature are marked `unknown`.
