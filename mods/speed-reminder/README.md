# Speed Reminder

Notes for working on the code. Features, spec and build notes are on [the mod page](../../docs/speed-reminder/README.md).

While you are in the driver's seat, shows a HUD reminder after three-quarters of a second over 65 mph. It clears at 62 mph, when you leave the driver's seat, or when the speed reading is lost.

Built on modkit: `mk_driving` reads the driven vehicle (on top of VISE's `vehicle_helpers`) and `mk_latch` handles the threshold, the hold time, and the gap between 65 and 62 mph. Change `LIMIT_MPH`, `CLEAR_BELOW_MPH`, or `HOLD_SECONDS` at the top of `mod/scripts/speed_reminder.luau`, then update the tests.

| Test file | What it checks |
| --- | --- |
| `tests/logic.test.luau` | The timing rules on their own |
| `tests/natives.test.luau` | The exact natives and arguments the mod uses, against fixed fake answers |
| `tests/driving.sim.test.luau` | Whole drives in the mk_sim world: accelerating, braking, passengers, switching cars |

```sh
modkit test speed-reminder
modkit pack speed-reminder
```
