# Clothing & Handcuffs

Notes for working on the code. Features, spec and build notes are on [the mod page](../../docs/clothing-handcuffs/README.md).

Take clothes from adults who can't defend themselves, and cuff, walk, carry and free people. You carry up
to three pairs of handcuffs, and get a used one back only by picking it up. Everything in the design spec is written and passes offline. None of it has run in the game yet.

| Button | What it does | When |
| --- | --- | --- |
| Tap D-pad right | Clothing: one arrow for each garment, Circle/B goes back | Dead, knocked out, cuffed or carried people |
| Hold Circle/B | Strip All | The same people, with or without the arrows open |
| Hold Square/X | Cuff | Handcuffs in hand, behind someone calm, or anyone knocked out |
| Hold Square/X | Uncuff | Anyone cuffed, police arrests included |
| Tap Triangle/Y | Walk or Stop | Cuffed, awake and on their feet |
| Hold Triangle/Y | Pick Up | The same people |

The VISE overlay has a page for the mod: how often officers drop handcuffs, and two testing
options: always have a pair, and write what the mod sees to the log.

Only models on the adult list in `mk_adults` can be touched. Children, named characters and unknown
models never get a prompt. Keep every new action behind `People.adult`.

- `mod/scripts/clothing_handcuffs.luau` connects the `ch_*` libraries to the game.
- `ch_mod` picks the person and runs the prompts. `ch_people` holds the rules about who can be touched.
- `ch_taking` and `ch_locker` move clothes. `ch_dress` puts clothes on and rebuilds the body.
- `ch_cuffs` and `ch_drops` hold the handcuff rules. `ch_actions` and `ch_game` are the only parts that act on people or read the controller.
- `ch_wardrobe` is the locker screen, on hold until `KEEP_CLOTHES` is turned on. `ch_report` writes the testing lines.
- `ch_look` changes a whole outfit when another mod asks, and remembers what to put back. The asking mod must have checked that the person agrees.
- `native/` reads and removes clothes with the game's own functions. Build 1.0.2.1 only.
- `tools/gen_data.py` regenerates `mk_adults`, `ch_categories` and `ch_garment_names` from Kerosene's data.

```sh
modkit test clothing-handcuffs
modkit pack clothing-handcuffs
clang++ -std=c++20 -I native tests/worn_test.cpp -o /tmp/worn_test && /tmp/worn_test
```
