<img src="card.png" alt="Speed Reminder" width="100%">

A small reminder on the screen when you drive too fast. It disappears when you slow down.

**Version 0.1.0** · Built, not yet played in the real game

[Spec (PDF)](Speed-Reminder-Spec.pdf) · [Spec text](spec.md) · [Build notes](build-notes.md) · [All the code](../../mods/speed-reminder)

| Feature | What it does | Code |
| --- | --- | --- |
| Reminder | Shows your speed and the limit after 0.75 seconds over 65 mph | [speed_reminder](../../mods/speed-reminder/mod/scripts/speed_reminder.luau) |
| No flicker | Stays until you are down to 62 mph | [mk_latch](../../modkit/lib/mk_latch.luau) |
| Drivers only | Reads the car you are driving, and disappears when you leave the seat | [mk_driving](../../modkit/lib/mk_driving.luau) |
| Tests | 12 offline tests | [tests](../../mods/speed-reminder/tests) |

[Back to the docs library](../README.md)
