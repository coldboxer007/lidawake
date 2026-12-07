# Lidawake

Close your MacBook's lid and your Claude Code sessions keep working. When the work stops, the Mac sleeps again on its own.

<p align="center">
  <img src="docs/screenshot-dark.png" width="330" alt="The Lidawake menu bar panel: Awake, Auto mode selected, 2 of 3 sessions working, 68% battery, 30°C">
  <img src="docs/screenshot-light.png" width="330" alt="The same panel in light mode">
</p>

A Mac goes to sleep when you close the lid, even with a long agent run halfway through. `caffeinate` and most keep-awake apps don't stop that on battery without an external display. Lidawake does, and it only holds the Mac awake while there is work to do, so it doesn't stay hot in your bag all night.

It is one shell script (`lidawake`) plus an optional menu bar app that drives it. Free, MIT licensed, no account, no telemetry.

## Modes

| Mode | Holds the Mac awake | Lets go |
|---|---|---|
| **Auto** | while any Claude Code session is working | 10 minutes after the last one goes quiet |
| **Keep** | while any Claude Code session is open, working or not (handy for prompting from your phone) | 10 minutes after the last session closes |
| **Always** | until you turn it off, Claude or not | when you pick Off |
| **Off** | never | |

Every mode also lets go by itself when the battery reaches **45°C** or drops to **15% unplugged**, and picks up again once it cools to 40°C or is plugged in. If the lid is closed when Lidawake lets go and nobody has touched the keyboard for 5 minutes, the Mac goes to sleep straight away.

## Install

You need macOS 14 or later and `jq` (built into macOS 15 and later; on macOS 14 run `brew install jq`). Auto and Keep need [Claude Code](https://claude.com/claude-code); Always works without it.

```bash
git clone https://github.com/coldboxer007/lidawake.git
```

```bash
cd lidawake && sh lidawake install
```

The installer asks for your Mac password once (see [What runs as root](#what-runs-as-root)). Claude Code sessions that were already open pick up the hooks after a restart.

For the menu bar app, build it and move it to Applications. This needs Xcode or the Command Line Tools (`xcode-select --install`):

```bash
./build.sh && ditto build/Lidawake.app /Applications/Lidawake.app && open /Applications/Lidawake.app
```

The app can also run the installer for you: if Lidawake is not set up yet, its panel shows a **Set up in Terminal** button. Turn on **Open at login** in the panel to keep it in your menu bar.

## Use it

Pick a mode in the menu bar panel. The icon is a sun while the Mac is being held awake, a moon when it sleeps normally, and a thermometer when a guard is holding off.

From a terminal:

```bash
~/.lidawake/lidawake start            # Auto
~/.lidawake/lidawake start --keep     # Keep
~/.lidawake/lidawake start --always   # Always
~/.lidawake/lidawake stop             # Off
~/.lidawake/lidawake status           # what it is doing and why
```

Or just tell Claude. The installer adds a `lidawake` skill to Claude Code, so "start lidawake", "I'm closing the lid" or "keep it on until all sessions are closed" in any session works. One watcher serves every session on the Mac, so a command given in one covers all of them.

## How it works

The installer adds five hooks to `~/.claude/settings.json`. On every prompt and tool call a session writes a small file to `~/.lidawake/busy/`, and it removes the file when it stops. A launchd agent (`com.lidawake.watch`) checks those files every 15 seconds. While the current mode has something active, it runs `pmset -a disablesleep 1`, which stops macOS from sleeping, closed lid included. When the mode runs out of work, it runs `pmset -a disablesleep 0` and exits.

Lidawake ignores a working file whose session process has died, or that is more than an hour old. A mode you set does not survive a reboot.

### What runs as root

Only `pmset -a disablesleep 0` and `pmset -a disablesleep 1`. The installer adds one rule, `/etc/sudoers.d/lidawake`, that lets your user run exactly those two commands without a password, and nothing else. It also adds a LaunchDaemon (`com.lidawake.reset`) that runs `pmset -a disablesleep 0` at every boot, so a crash or a power cut can never leave the Mac unable to sleep. Everything else runs as you. The script is about 200 lines; read it before you install.

## Uninstall

```bash
sh ~/.lidawake/lidawake uninstall
```

This restores normal sleep, removes the sudoers rule, the LaunchDaemon, the launchd agent, the hooks (your other Claude Code settings are kept) and `~/.lidawake`. Delete `Lidawake.app` yourself if you installed it.

## Known limits

- A session whose turn ends without its Stop hook firing, such as one waiting on a permission prompt, counts as working for up to an hour.
- The guards read the battery's own sensor. A closed MacBook in a padded bag can get hot elsewhere before the battery reads 45°C, so don't bag it while it is working hard.
- Auto and Keep only see Claude Code. Other agents need Always.
- The app is signed ad hoc by `build.sh`, not notarized. That is fine for a copy you built yourself.

## Alternatives

If Lidawake doesn't fit, these do similar jobs:

- [Adrafinil](https://github.com/kageroumado/adrafinil) (free, MIT) and [Double Shot](https://github.com/noahelhadedy/double-shot) (free, MIT) are menu bar apps that detect several coding agents, not only Claude Code.
- [Lidnight](https://lidnight.app) is a polished paid app; lid-closed mode is in its Pro tier. Lidawake started as an attempt to understand how it works.
- [Amphetamine](https://apps.apple.com/app/amphetamine/id937984704) (free) keeps a Mac awake on a schedule or trigger and can do closed-lid mode with an extra script, but knows nothing about agents.

Lidawake's angle is a small, readable root footprint (two commands, reset at boot), conservative guards, and a Claude skill so you can control it by talking.

## Development

```bash
sh tests/lidawake-test.sh   # runs the script against fake pmset, ioreg, sudo and launchctl; touches nothing real
./build.sh                  # builds build/Lidawake.app for Apple Silicon and Intel
swiftc -D SNAPSHOT -parse-as-library app/Lidawake.swift tools/snapshot.swift -o build/snapshot && build/snapshot   # re-renders docs/screenshot-*.png
swift tools/make-icon.swift # redraws app/AppIcon.icns
```

The app never touches power settings itself: it calls `lidawake status --json` every few seconds and `lidawake start/stop` when you pick a mode. Keep all behaviour in the script, so the CLI, the hooks and the app always agree.

Issues and pull requests are welcome. Please run the tests before sending one.

## License

[MIT](LICENSE)
