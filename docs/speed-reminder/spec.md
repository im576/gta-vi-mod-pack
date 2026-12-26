---
title: Speed Reminder
kicker: Grand Theft Auto VI / Story mode mod
tagline: A small reminder on the screen when you drive too fast. It disappears when you slow down.
footer: Speed Reminder
fact: Design | Draft 1.0
fact: Mod | Version 0.1.0
fact: Date | 25 December 2026
fact: Status | Built, not yet played
---

## The short version

Drive over 65 mph for a moment and a small banner shows your speed.

::: contents
:::

::: stats
65 | mph is where the reminder starts
0.75 | seconds over the limit before it shows
62 | mph is where it goes away
:::

### The rules

| Situation | What happens |
| --- | --- |
| Over 65 mph | After three-quarters of a second, the banner shows your speed and the limit. |
| At 62 mph or less | The banner disappears. The gap keeps it from flickering around 65. |
| Leaving the driver's seat | The banner disappears at once. Passengers never see it. |
| Changing cars | The count starts again. |
| The speed can't be read | The banner disappears. |

There are no buttons. The mod only reads your speed and never changes how the car drives.

## What I built

Claude's build log. This was the first mod, a small one that proves the tools work from start to finish.

::: timeline
0.1.0 | First version | The reminder, its rules and its tests. It is also the example new mods are modeled on.
:::

::: status
done | The reminder | Shows, clears and starts over as described.
done | Offline tests | 12 tests pass, including whole simulated drives.
check | On the screen | Whether the banner sits well beside the game's own HUD.
check | The speed | Whether it matches the speed the car seems to go.
:::

### Easy to change

The limit, the point where it clears and the waiting time are three numbers at the top of the script.

## First playable version

Get in any car, find a long road and speed up slowly.

| ID | Try this | Expected result |
| --- | --- | --- |
| SPD-001 | Hold 70 mph for a second. | The banner appears with your speed. |
| SPD-002 | Slow down to 64 mph, then to 60. | It stays at 64 and is gone at 60. |
| SPD-003 | Touch 66 mph for a moment, then brake. | Nothing shows. |
| SPD-004 | Get out while the banner shows. | It disappears at once. |
| SPD-005 | Ride as a passenger over 65 mph. | Nothing shows. |
