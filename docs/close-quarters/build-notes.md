# Close Quarters build notes

Gameplay decisions live in [spec.md](spec.md). Read them with `modkit brief close-quarters`.
This file records what was built and how it was checked.

## Next work

Close Quarters is at design draft 0.5 and fully written as version 0.2.0. It passes offline and has never run in the game.
The next step is the in-game list below, in order. Fix what it finds before adding anything.
The PDF is a reading copy of `spec.md`. Run `modkit spec close-quarters` after editing the spec.
REF files are gameplay frames. UI files are proposed overlays.

## Built

### 0.2.0: voices and the side prompts, CQ-011 and CQ-022 (2026-12-26, offline only)

- CQ-011: Flirt and Actions show in the right-hand corner above the game's own rows. The list still opens beside the person.
- CQ-022: subtitles from the mod are gone. `cq_voice` names a few of the game's recorded lines for each moment, and the first one the speaker's voice has is said. The game picks the take, the lips and its own subtitle.
- An answer waits for the player's line to end, five seconds at most. Someone who can't answer any more doesn't, and nobody talks over a story conversation.
- Holding hands, following and letting go have answers too.

Checked on the Mac mini:

- `modkit test close-quarters`: 57 passed. `modkit selftest` and `modkit test --all`: passed.
- 8 of the new rules were broken on purpose. Tests caught 7, and the last one, an answer from someone knocked out by the shove, has a check now.

How the lines work:

- The call is `PLAY_PED_AMBIENT_SPEECH_NATIVE` with a request filled in like the game's own scripts do. VISE's notes and several mods describe it working in the running game. The natives list shows its second argument as `u64`; VISE passes the same thing as `sbuf`.
- A line's number is its lowercase name hashed without the last three mixing steps. `Voice.number` does this.
- Heard in the game by other modders: `greet_friendly`, `greet_response`, `whats_up`, `thanks_friendly`, `thanks_wary`, `thanks_compliment`, `generic_agree`, `insult_response`, `challenge_threaten`, `goodbye_response`, `greet_friendly_farewell`, `generic_curse_med`, `generic_curse_high`, `fuck_you_back`, `go_to_hell`, `greet_player_high`.
- The rest were matched by number to lines the game's own scripts ask for, or are on a list of police lines. Nobody has confirmed which street voices have them, or that every name is exact.
- No line made for flirting was found. The player's lines are the closest the leads are likely to have.

### 0.1.0: CQ-001 to CQ-021 (2026-12-26, offline only)

- CQ-001 to 004: R3 frees the camera where the game fixes its own, and a hold flies it anywhere on foot. A mission, a wanted level, damage or a load gives the camera back.
- CQ-005 to 007: Start Scene shows on a place only when holding hands, or at home with the partner within 3.5 meters. In another room of the home it says Call Over.
- CQ-008 to 010, 016, 017: pace, five views, positions, freeze, favorites, clothes, Swap, Finish and leaving. Both people start every clip on the same tick.
- CQ-011 to 014: L2 shows Flirt and Actions. Two good answers open Pull Close, Hold Hands and Follow Me. A weapon, sprinting, damage or a wanted level closes everything.
- CQ-015, 018, 020, 021: the two rules. Every offer and every running scene goes through `cq_people`.
- CQ-019: Line Up corrections are kept for each style and kind of place.
- `mk_prompts` has a scrolling list beside a person and a column of hints in the corner. The hints start above the three rows the game uses there.

Checked on the Mac mini:

- `modkit test close-quarters`: 49 passed. `modkit selftest` and `modkit test --all`: passed.
- 14 safety rules were broken on purpose, one at a time. Tests failed for 13. The last one, letting a follower go when the player is wanted or in a vehicle, had no test and has one now.
- All 70 game calls exist in the natives list with the same signatures.
- Every clip was looked up in vi-data when the data was generated, so no name is made up.
- The tests use made-up people and places. They can't check bodies, animation, camera feel or button conflicts.

Different from the starter spec:

- No scenes inside a car. The game has no couple clips for the seats, so they happen beside it.
- Pools and hot tubs use standing positions in shallow water. Boats aren't told apart from other places.
- No voice button in scenes. R2 plays a kiss.
- People look at each other only as far as the clip does it.
- A shower at home is learned the first time the player uses it.
- Clothes in scenes need Clothing & Handcuffs 0.4.0. Without it the player is told why nothing changes.
- Railings and walls are found by line of sight, because the map's own walls have no list.

### Still to check in the game

Turn on "Testing: write places and clips to the log" on the overlay page. Read the VISE log after each check.

1. The mod loads and the overlay page shows.
2. **No prompt ever shows for a child or a named story character** other than Jason and Lucia, whatever they are doing.
3. **Cuffed, hurt, frightened and unconscious people are never offered anything**, and a freed person still isn't.
4. Hold R3 on an empty street, fly around and come back. Then in the shower, a tattoo chair, a barber's chair and at a mirror. Each must give the camera back.
5. Hold hands with the partner and walk to flat, open ground. The prompt shows, and holding right starts a scene.
6. Both people are lined up. If they are apart or inside each other, note the position and place from the log before using Line Up: if every position of a style is off by the same amount, its spacing in `tools/gen_data.py` is wrong.
7. Change position twice, change the pace, freeze, change the view and leave. Nobody slides, falls or stays frozen.
8. A lounger, sofa, bench, bed, counter, railing, wall, parked car and shallow water. Note what is missed and what is offered in the wrong place.
9. Triangle, Circle, Square, R1, R2, R3, L3 and the D-pad do nothing else while a prompt uses them, and work again afterwards. L2 focus still greets people.
10. A stranger's hand closes around the player's, and they walk along without stopping or teleporting.
11. Get wanted, get hurt, draw a weapon and start a mission while holding hands and during a scene. Everything ends at once.
12. With Clothing & Handcuffs 0.4.0: undress, dress, and leave undressed. Every piece comes back.
13. The corner hints don't cover the game's own in a shop, at the gym or while focusing on someone.
14. Frame rate on a full beach.
15. Compliment, tease, insult and shove a few different people, as Jason and as Lucia. The log says `voice <moment>: <line>` or `none`. Note lines that don't suit the moment and moments that are often `none`, and change the lists at the top of `cq_voice`.

These calls have signatures VISE hasn't proven. A wrong one may do nothing or crash the game, so check them first when something fails:

- People: `IS_PLAYER_TARGETTING_ENTITY`, `IS_PED_ARMED`, `IS_PED_SPRINTING`, `IS_PED_MALE`
- Orders: `TASK_STAND_STILL`, `TASK_LOOK_AT_ENTITY`, `TASK_FOLLOW_TO_OFFSET_OF_ENTITY`, `TASK_FLEE_PED`, `_REQUEST_PED_FLINCH_AT_ENTITY`, `SET_ENTITY_NO_COLLISION_ENTITY` (what its third argument means)
- Places: `HAS_ENTITY_CLEAR_LOS_TO_COORD`, `HAS_ENTITY_CLEAR_LOS_TO_ENTITY`, `IS_ENTITY_IN_WATER`, `GET_ENTITY_SUBMERGED_LEVEL`, `GET_CLOSEST_VEHICLE` (can crash while the world loads, so the mod waits 10 seconds)
- Camera: `IS_GAMEPLAY_CAM_RENDERING`, `GET_FINAL_RENDERED_CAM_*`, `SET_CAM_NEAR_CLIP`, `_IS_CUTSCENE_PLAYING`
- Holding hands with a stranger: `TASK_FOLLOW_AND_CONVERSE_WITH_PED`, mood `0x81038CCA`, and flags 745, 836 and 927. ViceNET uses these.
- Voices: `PLAY_PED_AMBIENT_SPEECH_NATIVE` (seen working by others, not by us), `IS_ANY_SPEECH_PLAYING`, `_IS_ANY_SCRIPTED_CONVERSATION_ONGOING`
- Clips: the flag that makes both people share one origin (`0x1000`), and the head and hand bones

Kerosene uses these in the running game, so they are better supported: `TASK_TURN_PED_TO_FACE_COORD`,
`TASK_GO_TO_COORD_ANY_MEANS`, `TASK_WANDER_STANDARD`, `IS_VEHICLE_SEAT_FREE`, `GET_PED_NEARBY_PEDS`, `GET_ENTITY_POPULATION_TYPE`.

### Limits

- Rapport lasts for the session. Favorites, Line Up corrections and learned showers are kept, and all stories share them.
- 213 kinds of furniture are known. Others are ignored.
- The game's HUD can't be hidden. No call for it was found.
- Counted for Jason with Lucia: bed 55, sofa 28, shower 19, railing 18, counter 15, car 14, ground 13, wall 10, water 9, bench 8, lounger 4, towel 2. Two men or two women have at least two everywhere.

### Questions for the user

- None. Everything the starter spec left open has a choice in the spec, listed under What I added and Different from the starter spec.

## Decisions from the user

- 2026-12-26: Build from the starter spec, improve it and add what helps, without stopping for approval.
- 2026-12-26: No subtitles. People have their own dialogue, so use the lines that match. Flirt and Actions go on the side and the list stays beside the person. The other differences from the starter spec are fine.

## Checks

- `python3 -I tools/gen_data.py <vi-data checkout>` rebuilds the clip and furniture data, and stops on a name that isn't in the game.

## Entries for new work

For each completed change, record the requirement ID or feature name, changed behavior,
test command and result, and the specific behavior still to inspect in-game.
