# Close Quarters

Notes for working on the code. Features, spec and build notes are on [the mod page](../../docs/close-quarters/README.md).

Scenes between consenting adults made from the game's own animations, free cameras where the game locks its own, and more ways to talk to strangers. Everything in the design spec is written and passes offline. None of it has run in the game yet.

| Button | What it does | When |
| --- | --- | --- |
| Hold D-pad right | Start Scene or Call Over | Hand in hand beside a place, or at home with the partner |
| Tap Triangle/Y | Flirt, shown on the right | Focused on a stranger with L2/LT |
| Hold Triangle/Y | Actions, a list beside them | The same |
| Tap R3 | Free Camera | Where the game fixes its camera |
| Hold R3 | Fly Camera | On foot, outside missions |
| Hold D-pad up | Get Dressed | Ten seconds after a scene, or at home |

The buttons during a scene are in the [spec](../../docs/close-quarters/spec.md). The VISE overlay has a page with five
options: instant rapport, dressing after a scene, cameras that stop at walls, hidden controls, and testing lines in the log.

Two rules come before everything. Only models on the adult list in `mk_adults`, Jason and Lucia can be in anything here,
and nobody cuffed, carried, knocked out, hurt, frightened or dead can be offered or stay in a scene.
Keep every new action behind `People.able`, and every running one behind `People.trouble`.

- `mod/scripts/close_quarters.luau` connects the `cq_*` libraries to the game.
- `cq_mod` decides which part has the controller. `cq_people` holds the two rules.
- `cq_spots` finds places, using the furniture list in `cq_models`. `cq_book` picks positions from `cq_book_data`.
- `cq_scene` plays a scene and `cq_play` runs its buttons and views. `cq_nudge` is Line Up. `cq_looks` asks Clothing & Handcuffs to change clothes.
- `cq_actions`, `cq_rapport` and `cq_company` are talking to strangers, how well it goes, and walking together.
- `cq_voice` lists which of the game's recorded lines fit each moment, and asks for them.
- `cq_studio` and `cq_camera` are the free cameras. `cq_wash` lists the shower movements.
- `cq_saves` keeps favorites, corrections and showers. `cq_settings` is the overlay page.
- `cq_game` is the only part that calls the game.
- `tools/gen_data.py` regenerates `cq_book_data`, `cq_models` and `cq_wash` from [vi-data](https://github.com/ragetools/vi-data).

```sh
modkit test close-quarters
modkit pack close-quarters
```

The spacing of some couples and the way a stranger takes the player's hand come from ViceNET ([license](LICENSE-vicenet.txt)).
The adult list comes from Kerosene ([license](../../modkit/lib/LICENSE-kerosene.txt)).
