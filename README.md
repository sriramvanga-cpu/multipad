# Multipad

Hold a key and use the edges of your Mac's trackpad as controls. Slide along an edge or tap it to change the volume or brightness, control your music, switch apps, or run something of your own.

Multipad is free and lives in the menu bar. It needs no permissions, unless you want it to press keyboard shortcuts, switch desktops or jump to places on a page.

## How it works

Hold **Fn** (🌐), then use one finger on an edge. You feel a light tick every few millimetres. Volume and brightness move in small steps, four per tick.

| Edge | Slide | Tap |
|---|---|---|
| Right | Volume | Mute |
| Left | Brightness | |
| Bottom | Previous or next track | Play or pause |
| Top | Switch apps | |

That's only the starting layout. Click the menu bar icon to change it. Each edge has one of these modes:

| Mode | What it does |
|---|---|
| Slide | Has an action for each direction and one for a tap. |
| 2, 3 or 4 buttons | Splits the edge into parts to tap, each with its own action. |
| App switcher | Shows a row of your open apps, like Command-Tab. Slide to choose one and lift your finger to switch. |
| Desktops | Moves between desktops and full-screen apps as you slide. |
| Page jump | Takes you to the place on a page where you tap: the top of the edge for the top of the page, the bottom for its end, or anywhere in between. |

An action can be any of these:

- Volume up or down, mute, brightness up or down
- Play or pause, next track, previous track
- A keyboard shortcut
- A shortcut from Apple's Shortcuts app
- A shell command

You can also hold Control, Option or Command instead of Fn, change how wide the edges are, and change how far your finger slides per tick.

Brightness changes the screen your pointer is on. For external monitors, Multipad uses DDC, a standard that most of them understand.

## Install

You need a Mac with Apple silicon and macOS 14 or later.

1. Download `Multipad.zip` from the [latest release](https://github.com/sriramvanga-cpu/multipad/releases/latest) and unzip it.
2. Move Multipad to your Applications folder and open it.
3. macOS blocks it the first time, because Multipad isn't notarized by Apple. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You have to do this once for every version.

Multipad opens by itself when you log in. You can turn that off in **System Settings › General › Login Items**.

If you can't see the menu bar icon, it may be hidden behind the notch. Open Multipad again to get to its settings.

## Permission for keyboard shortcuts, desktops and page jumps

macOS protects apps from pressing keys and scrolling for you, so these three need your permission. The place to give it, in **System Settings › Privacy & Security**, depends on your version of macOS:

| macOS | Where |
|---|---|
| 26 or earlier | **Accessibility** |
| 27.0 to 27.2 | **Device Control and Data Access** |
| 27.3 or later | **System & App Protection Override**. Click **+**, add Multipad and confirm the warnings. macOS then shows an indicator while Multipad is running. |

If one of your shell commands uses AppleScript, macOS also asks about that the first time it runs.

## Known limits

- It has only been tested on a MacBook Air (M3) with macOS 27.0. The steps for macOS 27.3 come from other people's reports.
- Apple has no official way to read the trackpad like this, so any macOS update could break Multipad.
- Changing the brightness of an external monitor hasn't been tested on a real one yet. Some monitors and docks don't allow it at all.
- macOS keeps some key combinations to itself, such as Command-Tab. Multipad can't record those.
- Switching desktops uses the shortcuts ⌃← and ⌃→. It stops working if you turn them off in **System Settings › Keyboard › Keyboard Shortcuts › Mission Control**.
- Page jumps to the top and bottom work wherever you can scroll. For places in between, the app has to tell where its text is. Mac apps, Safari and browsers built on Chrome do, but not every app does, and Firefox hasn't been tested. In apps built on Chrome, the first jump takes about two seconds.
- If you connect a Magic Trackpad while Multipad is running, quit and reopen Multipad to use it.

## Build it yourself

Open `Multipad.xcodeproj` in Xcode, or run:

```bash
scripts/build.sh
```

This puts the app and a zip in `build.noindex/`. Add `--install` to also replace the copy in your Applications folder and open it.

The script signs with a certificate called "Multipad" if your keychain has one. Without it, macOS forgets your permission after every rebuild.

## Credits

- [m1ddc](https://github.com/waydabber/m1ddc) by waydabber (MIT): how to change a monitor's brightness on Apple silicon
- [OpenEdgeBar](https://github.com/ilyassesalama/OpenEdgeBar) by ilyassesalama (MIT): how to read the trackpad and play ticks on it
- [TocaPad](https://github.com/getguruhat/tocapad-macos) by getguruhat (MIT): how to hold the pointer still

## License

[MIT](LICENSE)
