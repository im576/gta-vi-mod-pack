# Clothing & Handcuffs build notes

Gameplay decisions live in [spec.md](spec.md). Read them with `modkit brief clothing-handcuffs`.
This file records what was built and how it was checked.

## Next work

Clothing & Handcuffs is at design draft 0.7 and fully written as version 0.4.0. It passes offline and has never run in the game.
The next step is the in-game list below, in order. Fix what it finds before adding anything.
The Controls section of the spec is the button map. Ringed prompts are held and plain prompts are tapped, as in the game. Strip All is always a hold.
Garment choices are small white prompts, never a list panel.
The PDF is a reading copy of `spec.md`. Run `modkit spec clothing-handcuffs` after editing the spec.
REF files are gameplay frames. UI files are proposed overlays.

## Built

### 0.4.0: clothes for other mods (2026-12-26, offline only)

- `ch_look` changes a whole outfit when another mod asks: dressed, underwear or nothing. It remembers what came off and puts it back. Close Quarters uses it in scenes.
- It refuses anyone who isn't an adult, or who is cuffed, carried or not awake. Whether the person agrees is for the asking mod to check, and Close Quarters does.
- Requests come in on the event `clothing_handcuffs:look` with an `id`, a `ped` (32 hex digits) and a `look` (`clothed`, `partial` or `nude`). Answers go out on `clothing_handcuffs:reply`.
- `modkit test clothing-handcuffs`: 66 passed, 4 of them new. Still to check in the game: that every piece comes back on, on several different people.

### 0.3.0: MOD-001 to MOD-011 (2026-12-24, offline only)

- MOD-001, 002, 009: garments come off one at a time, on the ground, cuffed or carried. Back returns the game's own buttons.
- MOD-003: Strip All takes everything in one hold, or nothing. If only part of an outfit comes off, that part goes back on.
- MOD-004, 005: cuff, uncuff, walk, stop, pick up and put down. Up to three pairs are carried, one of them in the slot. A freed person's pair falls to the ground, and one that leaves with its wearer is gone.
- MOD-006: after the last piece the body is built again, so nothing the clothes were hiding stays missing. A model with no body is given one first. If that fails, only accessories are offered.
- MOD-007, 008: the number of pairs belongs to one story save, and both characters share it.
- MOD-010: only people who are dead, knocked out, cuffed or carried get prompts.
- MOD-011: an officer who dies may drop a pair, decided once for each officer. A label marks it, and walking over it picks it up.
- The locker is on hold: taken clothes are just gone. It is written and tested, and `KEEP_CLOTHES` in the entry script turns it back on.
- Only the 1,010 adult models in `mk_adults` can be touched. Version 0.1.0 did not have this check, so don't use it.

Checked on the Mac mini:

- `modkit test clothing-handcuffs`: 62 passed. `modkit selftest` and `modkit test --all`: passed.
- `tests/worn_test.cpp`, run by hand: passed.
- Key rules were broken on purpose, one at a time, to see that a test fails for each.
- The tests use made-up people. They check choices, counts, holds and saves. They can't check bodies, animation, sound or button conflicts.

### Audit of 0.2.0 (2026-12-24)

All the code was read again, and its game calls were compared with Kerosene, whose notes record what was seen in the running game. Fixed in 0.2.1:

- `IS_ENTITY_A_MISSION_ENTITY` is true for everyone, so Cuff and Uncuff would never have shown. `GET_ENTITY_POPULATION_TYPE` tells street people (1 to 5) from a mission's or a scene's.
- People were found only with `GET_CLOSEST_PED`. The game's own nearby list is now read as well, the way Kerosene does it.
- The order to stand still came in the same moment as the cuffing and could cancel it. It now waits until they have been up for 1.5 seconds.
- People killed in a fight are often left at a little health and not marked dead. Officers like that never dropped handcuffs.
- Dropping a real weapon from a dead officer was unproven, so the pair is now a labelled spot that follows the body.
- A full melee slot refuses the handcuffs. The player is told, and the mod tries again every 15 seconds, 10 times.
- The removal reason was a guess. It is now the one Kerosene uses.
- When cuffing failed, the person could stay frozen.
- Closing the locker during a slow change could leave a tried-on piece on.
- New option "Testing: write what the mod sees to the log", for when a prompt is missing.

Different from the spec:

- When it is turned on, the locker opens from the VISE overlay. No reliable sign that the game's wardrobe is open was found.
- The HUD size setting isn't followed and prompts have no sound cues. No way to read or play them was found.
- Reactions are subtitles with a look or a flinch, without voices.
- Dead people can't be cuffed.

### Still to check in the game

Turn on both testing options on the overlay page and empty the melee slot first. Test on people from the street:
people spawned by a mod menu probably count as mission characters, and Cuff ignores those. Read the VISE log after each check.
Every 3 seconds it has a line about the player and one about the closest person, with the reason a prompt is missing.

1. The mod loads, the plugin loads, and the overlay page shows.
2. **No prompt ever shows for a child or a named story character**, whatever state they are in.
3. Prompts show for dead, knocked-out and carried adults, and not for anyone free, fighting or with their hands up.
4. One garment comes off at once. Shoes come off as a pair. Look for holes, then again after Strip All on several models.
5. The D-pad, Circle/B, Square/X and Triangle/Y do nothing else while a prompt uses them, and work again afterwards. A tap on Square/X still punches.
6. The handcuffs appear in the melee slot, and with another melee weapon there the message shows. They look like the machete they are cloned from until they get their own model. They must not cut anyone.
7. Cuff, uncuff, walk through a doorway, stop, pick up, drop and throw. Check that the person stays awake.
8. Street people have a kind from 1 to 5 in the log, and people the police cuffed can be freed.
9. An officer's drop shows its label, can be picked up, gives one pair, a fourth stays on the ground, and looting the officer doesn't give another.
10. Swap the handcuffs for another melee weapon and drop them from the weapon wheel. Each should cost one pair. Then switch character: the number of pairs stays the same.
11. Save, use a pair, reload: the saved number is back. Then load another story, and start a New Game from the pause menu, which may keep the old number.
12. Frame rate in a crowd.

These calls have signatures VISE hasn't proven. A wrong one may do nothing or crash the game, so check them first when something fails:

- People: `IS_PED_INCAPACITATED`, `WAS_PED_KNOCKED_OUT`, `IS_PED_RAGDOLL`, `_IS_PED_LYING_DOWN`, `IS_PED_GETTING_UP`, `IS_PED_FLEEING`, `_IS_PED_ALERTED`, `IS_PED_IN_COMBAT`, `IS_PED_MALE`
- Handcuffs: `_CUFF_PED`, `UNCUFF_PED`, `IS_PED_CUFFED`, `SET_ENABLE_HANDCUFFS`, `TASK_STAND_STILL`, `HAS_ENTITY_CLEAR_LOS_TO_ENTITY`
- Carrying: `_GET_FIRST_ENTITY_PED_IS_CARRYING`, `_GET_CURRENT_OPTIMAL_CARRY_CONFIG`, `_REQUEST_CARRIABLE_CONFIG`, `_HAS_REQUESTED_CARRIABLE_CONFIG_LOADED`, `TASK_CARRIABLE`
- The item: `IS_PED_CARRYING_WEAPON`
- Clothes: `_COPY_PED_BASE_OUTFIT_TO_COLLECTION`
- Reactions and buttons: `IS_ANY_SPEECH_PLAYING`, `_REQUEST_PED_FLINCH_AT_ENTITY`, `SET_CONTROL_VALUE_NEXT_FRAME`

Kerosene uses these in the running game, so they are better supported: `GET_PED_NEARBY_PEDS`, `GET_ENTITY_POPULATION_TYPE`,
`_GIVE_ITEM_TO_PED`, `HAS_PED_GOT_WEAPON`, `_REMOVE_WEAPON_FROM_PED_BY_GUID`, and the calls that read clothes and build bodies.
Whether either way of finding people returns the dead is still open.

### Limits

- About 170 different garments per story save, once the locker is on.
- Handcuffs on the ground disappear after 10 minutes or a reload, and at most 8 pairs lie around.
- Someone with 20 health or less counts as knocked out unless they are walking, getting up or running.
- A jacket hides the shirt prompt and shoes hide the socks prompt until taken. Underwear always shows.

### Questions for the user

- How should keeping clothes work? The user has ideas and will share them later.

## Decisions from the user

- 2026-12-24: Hands up does not count as unable to defend themselves.
- 2026-12-24: Handcuffs can be dropped by a police officer when they die. This replaces the starting pair. Give yourself a pair only in test setups.
- 2026-12-24: Officers drop handcuffs 25% of the time.
- 2026-12-24: Keeping clothes is on hold. Stripping stays.
- 2026-12-24: The player carries at most 3 pairs. A pair never comes back by itself: the only way is to pick it up.

## Checks

- Framework baseline passed `modkit selftest` on the Mac mini with 13 tests.

## Entries for new work

For each completed change, record the requirement ID or feature name, changed behavior,
test command and result, and the specific behavior still to inspect in-game.
