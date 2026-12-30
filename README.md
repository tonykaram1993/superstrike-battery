# superstrike-battery

Shows the battery percentage of a Logitech PRO X2 SUPERSTRIKE mouse in the macOS menu bar,
without Logitech's software.

It only reads from the mouse and never changes its settings. It needs no macOS permissions.

## Install

Needs macOS 14 or later and the Swift command line tools.

```sh
make install    # builds, copies to ~/Applications and starts it
```

To have it run when you log in, turn on **Start at Login** in its menu.
`make uninstall` quits and removes it. Turn off **Start at Login** first.

## What it shows

| Menu bar | Meaning |
| --- | --- |
| Mouse and percentage | On battery, or fully charged |
| Bolt and percentage | Charging |
| Red | 15% or less |
| Dash | No reading yet: the mouse is asleep, off or not connected |

While the mouse sleeps, the last reading stays. The menu shows when it was taken.

## How it works

- `HIDPPDevice` speaks HID++ 2.0, Logitech's own protocol, to the USB receiver or to a mouse on
  its cable. It asks for feature `0x1004` (unified battery).
- `BatteryMonitor` finds the USB device and asks every 5 minutes, when the Mac wakes, and when the
  menu opens. It also takes updates the mouse sends by itself.
- `StatusItem` draws the menu bar item and its menu.

Other Logitech mice that have feature `0x1004` should work too, but only the SUPERSTRIKE is tested.

## License

[MIT](LICENSE)
