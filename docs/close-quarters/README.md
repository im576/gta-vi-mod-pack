<img src="card.png" alt="Close Quarters" width="100%">

Hold someone's hand, walk to a lounger, a railing or the open sand, and start a scene made from the game's own animations. Free the cameras the game keeps locked, and have more to say to strangers.

**Version 0.2.0** · Built, not yet played in the real game

[Spec (PDF)](Close-Quarters-Spec.pdf) · [Spec text](spec.md) · [Build notes](build-notes.md) · [All the code](../../mods/close-quarters)

| | |
| --- | --- |
| ![The Start Scene prompt beside a low wall](images/UI-01-start.jpg) | ![The Flirt and Actions prompts](images/UI-04-talk.jpg) |

*Mockups drawn over gameplay frames.*

## The two rules

| Rule | What it does | Code |
| --- | --- | --- |
| Adults only | Checks everyone against a list of 1,010 adult models. Children, named characters and unknown models never get a prompt | [mk_adults](../../modkit/lib/mk_adults.luau), [cq_people](../../mods/close-quarters/mod/scripts/lib/cq_people.luau) |
| They have to want to | Only your partner, or a stranger you've won over. Nobody cuffed, carried, knocked out, badly hurt, frightened or dead, and a scene stops at once if that changes | [cq_people](../../mods/close-quarters/mod/scripts/lib/cq_people.luau), [cq_rapport](../../mods/close-quarters/mod/scripts/lib/cq_rapport.luau) |

## Scenes

| Feature | What it does | Code |
| --- | --- | --- |
| Places | Finds beds, sofas, loungers, benches, counters, showers, cars, railings, walls, shallow water and open ground | [cq_spots](../../mods/close-quarters/mod/scripts/lib/cq_spots.luau), [cq_models](../../mods/close-quarters/mod/scripts/lib/cq_models.luau) |
| 204 positions | Each one leads into the next with the game's own movement, where there is one | [cq_book](../../mods/close-quarters/mod/scripts/lib/cq_book.luau), [cq_book_data](../../mods/close-quarters/mod/scripts/lib/cq_book_data.luau) |
| Playing a scene | Walks both people there, keeps them in step, and lets them go cleanly | [cq_scene](../../mods/close-quarters/mod/scripts/lib/cq_scene.luau) |
| Pace, freeze, swap and finish | The controls during a scene | [cq_play](../../mods/close-quarters/mod/scripts/lib/cq_play.luau) |
| Line Up | Nudge either person until everything fits. It is remembered for that place | [cq_nudge](../../mods/close-quarters/mod/scripts/lib/cq_nudge.luau) |
| Clothes | Dressed, partly dressed or undressed, and back again. Needs Clothing & Handcuffs 0.4.0 | [cq_looks](../../mods/close-quarters/mod/scripts/lib/cq_looks.luau), [ch_look](../../mods/clothing-handcuffs/mod/scripts/lib/ch_look.luau) |
| Favorites | The ones you mark come first next time | [cq_saves](../../mods/close-quarters/mod/scripts/lib/cq_saves.luau) |

## Cameras

| Feature | What it does | Code |
| --- | --- | --- |
| Five scene views | Orbit, close-up, over the shoulder, first person and a camera you fly | [cq_camera](../../mods/close-quarters/mod/scripts/lib/cq_camera.luau) |
| Free Camera | Tap R3 in the shower, tattoo chair, barber or mirror to look from any side | [cq_studio](../../mods/close-quarters/mod/scripts/lib/cq_studio.luau) |
| Washing | Turn your character in the shower and change how they wash | [cq_wash](../../mods/close-quarters/mod/scripts/lib/cq_wash.luau) |
| Fly Camera | Hold R3 anywhere on foot, with no leash | [cq_studio](../../mods/close-quarters/mod/scripts/lib/cq_studio.luau) |

## Strangers

| Feature | What it does | Code |
| --- | --- | --- |
| Flirt and Actions | Two prompts on the right when you focus on someone with L2, and a list beside them | [cq_actions](../../mods/close-quarters/mod/scripts/lib/cq_actions.luau) |
| Voices | You and they speak with the game's own recorded lines, picked to fit the moment | [cq_voice](../../mods/close-quarters/mod/scripts/lib/cq_voice.luau) |
| Rapport | Stranger, friendly, receptive. Two noes are final | [cq_rapport](../../mods/close-quarters/mod/scripts/lib/cq_rapport.luau) |
| Holding hands and following | They walk with you until you let go, draw a weapon or get into trouble | [cq_company](../../mods/close-quarters/mod/scripts/lib/cq_company.luau) |

## Everything else

| Feature | What it does | Code |
| --- | --- | --- |
| Settings | One page in the VISE overlay | [cq_settings](../../mods/close-quarters/mod/scripts/lib/cq_settings.luau) |
| Prompts | Draws the buttons in the style of the game's own | [mk_prompts](../../modkit/lib/mk_prompts.luau) |
| What shows when | Decides which part of the mod has the controller | [cq_mod](../../mods/close-quarters/mod/scripts/lib/cq_mod.luau) |
| Game calls | The only part that touches the game | [cq_game](../../mods/close-quarters/mod/scripts/lib/cq_game.luau) |
| Start of the mod | Puts all of this together | [close_quarters](../../mods/close-quarters/mod/scripts/close_quarters.luau) |
| Tests | 57 offline tests | [tests](../../mods/close-quarters/tests) |

## Still to check in the game

Whether two bodies line up, whether railings and walls are found, whether every locked camera is recognized, which lines each voice has, and whether a stranger's hand really closes around yours. The [build notes](build-notes.md#still-to-check-in-the-game) have the full list.

[Back to the docs library](../README.md)
