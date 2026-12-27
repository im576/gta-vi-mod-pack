<img src="card.png" alt="Clothing & Handcuffs" width="100%">

Take clothes from anyone who can't defend themselves, one piece at a time or all at once. Cuff people, walk them, carry them and let them go.

**Version 0.4.0** · Built, not yet played in the real game

[Spec (PDF)](Clothing-and-Handcuffs-Spec.pdf) · [Spec text](spec.md) · [Build notes](build-notes.md) · [All the code](../../mods/clothing-handcuffs)

| | |
| --- | --- |
| ![Clothing and Strip All prompts](images/UI-01-clothing.jpg) | ![The Cuff prompt](images/UI-06-cuff.jpg) |

*Mockups drawn over gameplay frames.*

## Clothing

| Feature | What it does | Code |
| --- | --- | --- |
| Who can be stripped | Dead, knocked out, hurt, cuffed or carried people. Never anyone who can fight back | [ch_people](../../mods/clothing-handcuffs/mod/scripts/lib/ch_people.luau) |
| Adults only | Checks everyone against a list of 1,010 adult models. Everybody else never gets a prompt | [mk_adults](../../modkit/lib/mk_adults.luau) |
| One piece at a time | Tap Clothing, then the arrow beside a garment | [ch_flow](../../mods/clothing-handcuffs/mod/scripts/lib/ch_flow.luau), [ch_garments](../../mods/clothing-handcuffs/mod/scripts/lib/ch_garments.luau) |
| Strip All | Hold one button to take everything. Letting go early changes nothing | [mk_hold](../../modkit/lib/mk_hold.luau), [ch_taking](../../mods/clothing-handcuffs/mod/scripts/lib/ch_taking.luau) |
| Whole bodies | Rebuilds the body after the last piece so nothing is missing | [ch_body](../../mods/clothing-handcuffs/mod/scripts/lib/ch_body.luau), [plugin](../../mods/clothing-handcuffs/native/plugin.cpp) |

## Handcuffs

| Feature | What it does | Code |
| --- | --- | --- |
| Handcuffs item | Sits in the melee slot. Cuff only shows while it is in your hand | [ch_actions](../../mods/clothing-handcuffs/mod/scripts/lib/ch_actions.luau) |
| Three pairs at most | Counts your pairs for each story save. The only way to get one back is to pick it up | [ch_cuffs](../../mods/clothing-handcuffs/mod/scripts/lib/ch_cuffs.luau) |
| Police drops | An officer who dies has a 25% chance of dropping a pair | [ch_drops](../../mods/clothing-handcuffs/mod/scripts/lib/ch_drops.luau) |
| Cuff, walk and carry | Cuff from behind, walk the person, lift them and set them free | [ch_actions](../../mods/clothing-handcuffs/mod/scripts/lib/ch_actions.luau) |

## Everything else

| Feature | What it does | Code |
| --- | --- | --- |
| Prompts | Draws the buttons in the style of the game's own | [mk_prompts](../../modkit/lib/mk_prompts.luau) |
| Reactions | Awake people flinch, look at you and protest | [ch_reactions](../../mods/clothing-handcuffs/mod/scripts/lib/ch_reactions.luau) |
| The locker (on hold) | Keeps the clothes you take. Switched off until its new design is ready | [ch_locker](../../mods/clothing-handcuffs/mod/scripts/lib/ch_locker.luau), [ch_wardrobe](../../mods/clothing-handcuffs/mod/scripts/lib/ch_wardrobe.luau) |
| Start of the mod | Puts all of this together | [clothing_handcuffs](../../mods/clothing-handcuffs/mod/scripts/clothing_handcuffs.luau) |
| Clothes for other mods | Lets [Close Quarters](../close-quarters/README.md) undress an adult who agrees, and puts every piece back | [ch_look](../../mods/clothing-handcuffs/mod/scripts/lib/ch_look.luau) |
| Tests | 66 offline tests | [tests](../../mods/clothing-handcuffs/tests) |

## Still to check in the game

Whether every body looks whole, whether the game accepts the cuffs, and whether any button does two things at once. The [build notes](build-notes.md#still-to-check-in-the-game) have the full list.

[Back to the docs library](../README.md)
