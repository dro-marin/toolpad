<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Resources/Logo/wordmark-white.svg">
    <img alt="Toolpad" src="Resources/Logo/wordmark-black.svg" width="360">
  </picture>
</h1>

Control your Mac from an Xbox or PlayStation controller. Move the pointer, click, type shortcuts and switch windows, and hold a trigger or bumper for more buttons. It also buzzes when an [OpenCode](https://opencode.ai) session needs an answer, and works with [Hex](https://anoma.ly/hex) for voice dictation.

Toolpad lives in the menu bar and is free and open source. Made by [Dro](https://www.dromarin.com) at [BuildX](https://buildx.pro).

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Apple's Command Line Tools (`xcode-select --install`). There is no ready-made download yet, so you build it yourself:

```sh
git clone https://github.com/dro-marin/toolpad.git
cd toolpad
./scripts/setup-signing.sh       # once: a local signing certificate, so permissions survive rebuilds
INSTALL=1 ./scripts/build.sh     # builds Toolpad.app and copies it to ~/Applications
open ~/Applications/Toolpad.app
```

macOS asks for your password to trust the certificate, and may ask to let `codesign` use its key when you build. Choose **Allow** rather than **Always Allow**: any program on your Mac that can sign as Toolpad can also use its permissions. To remove the certificate, run `security delete-identity -t -c "Toolpad Local Signing"`.

OpenCode and Hex are both optional. Without Hex, X on the base layer is Space and the other Hex buttons do nothing. If you install Hex later, choose **Reload Config** in the menu.

### Permissions

Opened normally, Toolpad needs its own permissions:

1. **Accessibility** (required): posts clicks, keys and scroll events. Open the menu-bar game-controller icon → **Grant Accessibility Permission…**, then switch Toolpad on under System Settings → Privacy & Security → Accessibility.
2. **Input Monitoring** (recommended): lets the GameController framework read input while Toolpad is in the background. Add Toolpad under Privacy & Security → Input Monitoring.

The cheat sheet and the menu both show permission state. Builds are signed with a local certificate named `Toolpad Local Signing` so macOS records the grant against that stable identity: you grant Accessibility once, and later rebuilds keep it. `./scripts/setup-signing.sh` creates that certificate in your login keychain if it is missing (and `scripts/build.sh` falls back to ad-hoc signing, which resets Accessibility after every rebuild). Keep the installed copy at a stable path.

**Pause Toolpad** in the menu bar stops all synthetic input while leaving the app running (for example, before playing a game with the same controller). **Launch at Login** installs a per-user LaunchAgent at `~/Library/LaunchAgents/ai.buildx.toolpad.plist`.

## Controllers

Xbox, DualSense and DualShock 4 controllers work by position, so one config fits all of them. The tables below use Xbox names; the menu, cheat sheet and button guide switch between Xbox and PlayStation names to match your controller. With two controllers on, Toolpad follows whichever was touched last.

| Xbox | PlayStation |
| --- | --- |
| A · B · X · Y | ✕ · ○ · □ · △ |
| LB · RB · LT · RT | L1 · R1 · L2 · R2 |
| ☰ Menu · ⧉ View | Options · Create (Share on DualShock 4) |
| Share | Touchpad press |

## Agent alerts

The OpenCode plugin in `opencode-plugin/` tells Toolpad which session tabs are busy, waiting or finished. Open Toolpad once first, then install the plugin and restart OpenCode:

```sh
mkdir -p ~/.config/opencode/plugins/toolpad
cp opencode-plugin/tui.ts ~/.config/opencode/plugins/toolpad/tui.ts
```

| Buzz | Meaning |
| --- | --- |
| Two strong | An agent needs an answer |
| One soft | An agent finished |
| Three short | An agent stopped with an error |

A notice names the session, and the menu bar shows how many are waiting. **RB + R3** opens the next one: agents that need an answer come first, and pressing again within 6 seconds moves down the list. Only sessions open in a tab count, so session tabs must be on in OpenCode. On PlayStation controllers the light bar turns orange while an agent needs an answer.

The plugin reads tab titles and status only. It never reads messages and never answers a permission. The two programs talk through files in `~/Library/Application Support/Toolpad/agents`.

## Controls

Hold a trigger or bumper to switch layers. When several are held, priority is LB, RB, LT, RT. Hold a layer for about half a second and a guide shows what each button does, and each key sinks as you press it. `Share` dictates with Hex on every layer, and the Xbox button (`Home`) is left unbound because the controller reserves it.

The base layer (no layer held):

| Input | Action |
| --- | --- |
| Left stick | Move the pointer |
| Right stick | Scroll |
| A (hold and move) | Left click; hold and move to drag |
| B | Right click |
| X, Share | Dictate with Hex (start/stop) |
| Y | Enter |
| D-pad | Arrow keys (repeat while held) |
| ☰ Menu | Backspace (repeat) |
| ⧉ View | Escape |
| L3 | Hold to talk (Hex dictation) · release to finish |
| R3 | Tab |

### Hold LB — Hex

Voice dictation, screenshots, meetings and the Hex window.

| Input | Action |
| --- | --- |
| A | Hold to talk · release to finish |
| L3 | Hold to talk · release to finish |
| B | Cancel dictation |
| X | Paste last dictation |
| Y | Annotate the screen |
| D-pad ↑ | Screenshot picker (area or window) |
| D-pad ↓ | Screenshot display under the pointer |
| D-pad ← | Record a meeting |
| D-pad → | Stop meeting and transcribe |
| ☰ Menu | Show Hex window |
| ⧉ View | Hide Hex window |
| R3 | Control-C (`⌃C`), sent to the focused window |

### Hold RB — OpenCode, or the app in front

Drives the OpenCode TUI running in iTerm2, using its own keymap. `<leader>` is `ctrl+x` (change it with `opencodeLeader`). There are no `⌘` chords here because the terminal keeps those for itself.

| Input | Action |
| --- | --- |
| A | New session (`<leader>n`) |
| B | Interrupt / close modal (`Esc`) |
| X | Toggle sidebar (`<leader>b`) |
| Y | Command palette (`⌃P`) |
| D-pad ↑ | Arrow up (repeat) |
| D-pad ↓ | Arrow down (repeat) |
| D-pad ← | Previous tab (`⌥↑`) |
| D-pad → | Next tab (`⌥↓`) |
| ☰ Menu | List sessions (`<leader>l`) |
| ⧉ View | Find (`<leader>f`) |
| L3 | Previous window, any app |
| R3 | Jump to the waiting agent |

RB changes in two kinds of app. R3 always stays the jump button.

| Input | Browsers | Final Cut Pro |
| --- | --- | --- |
| A | Address bar | Play / pause |
| B | Back | Undo |
| X | Reload | Cut at playhead |
| Y | Forward | Redo |
| D-pad ↑ / ↓ | Top / bottom of page | Previous / next edit |
| D-pad ← / → | Previous / next tab | Back / forward one frame |
| ☰ Menu | New tab | Zoom in |
| ⧉ View | Reopen closed tab | Zoom out |
| L3 | Find | Add marker |

### Hold LT — System

Window and app switching is native: Toolpad brings the chosen window forward itself, so it works whichever app is in front and however many windows that app has.

| Input | Action |
| --- | --- |
| A | Next app |
| B | Close tab / window (`⌘W`) |
| X | New tab (`⌘T`) |
| Y | Previous app |
| D-pad ↑ | Mission Control (`⌃↑`) |
| D-pad ↓ | App Exposé (`⌃↓`) |
| D-pad ← | Previous window |
| D-pad → | Next window |
| ☰ Menu | Spotlight (`⌘Space`) |
| ⧉ View | Reopen closed tab (`⇧⌘T`) |
| L3 | Previous window |
| R3 | Next window |

Presses less than 4 seconds apart keep walking the same list, so you can reach every window. After a longer pause the list starts again from the current window. It includes windows on other Spaces and minimized windows, and skips windows smaller than 450×300.

### Hold RT — Edit

| Input | Action |
| --- | --- |
| A | Copy (`⌘C`) |
| B | Paste (`⌘V`) |
| X | Cut (`⌘X`) |
| Y | Undo (`⌘Z`) |
| D-pad ↑ | Select all (`⌘A`) |
| D-pad ↓ | Backspace (repeat) |
| D-pad ← | Word left (`⌥←`, repeat) |
| D-pad → | Word right (`⌥→`, repeat) |
| ☰ Menu | Find (`⌘F`) |
| ⧉ View | Redo (`⇧⌘Z`) |
| L3 | Line start (`Home`) |
| R3 | Line end (`End`) |

The menu-bar icon shows `SETUP` until Accessibility is granted, then the active layer badge (`PAD`, `HEX`, `CODE`, `SYS`, `EDIT`), `NO PAD`, `OFF`, or how many agents are waiting (`2 WAITING`). **Cheat Sheet…** opens a live window with every layer and the buttons currently held.

## Configuration

`~/.config/toolpad/config.json` is written with the defaults on first run. Every field is optional: a partial file overrides only what it names. An unknown button or action shows a warning and keeps its default. A file with broken JSON or the wrong kind of value, such as text where a number belongs, is not used at all. Edit the file, then choose **Reload Config** from the menu.

```json
{
  "enabled": true,
  "opencodeLeader": "ctrl+x",
  "pointer": {
    "speed": 1350,
    "deadzone": 0.16,
    "curve": 1.7,
    "scrollSpeed": 1300,
    "scrollDeadzone": 0.22
  },
  "layers": {
    "base": {
      "a": "click:left",
      "dpadUp": { "press": "key:up", "repeat": true },
      "x": "hex:dictation toggle"
    },
    "hex": {
      "a": { "press": "hex:dictation start", "release": "hex:dictation stop", "label": "Hold to talk" },
      "b": "hex:dictation cancel"
    }
  }
}
```

- Layer names: `base`, `hex`, `opencode`, `system`, `edit`.
- Button names: `a`, `b`, `x`, `y`, `dpadUp`, `dpadDown`, `dpadLeft`, `dpadRight`, `menu`, `view`, `l3`, `r3`, `share`, `home`. The layer modifiers (`lb`, `rb`, `lt`, `rt`) cannot be bound.
- Action strings: `none`, mouse actions `click:left`, `click:right`, `click:middle`; keyboard shortcuts like `cmd+shift+t`, `alt+up`, or multi-stroke sequences like `<leader>n` / `key:<leader>l`; Hex commands `hex:<hex args>` such as `hex:screenshot --pick`, `hex:window show`, `hex:meetings record`, `hex:dictation toggle`; window switching `window:next`, `window:prev`, `app:next`, `app:prev`.
- Bindings can be a string (press only) or an object with `press`, `release`, `label`, and `repeat` (repeat the press while held). The 0.34 s delay and 0.068 s interval for repeats are fixed in `Engine.swift`.
- `agent:next` jumps to the waiting agent.
- `"alerts": { "needsAnswer": true, "finished": true, "failed": true }` turns each kind of buzz and notice on or off.
- `"guide": { "enabled": true, "delay": 0.45 }` controls the on-screen button guide.
- `"apps"` changes the RB layer for an app. Use `browser` or `finalcut` to adjust the built-in ones, or add your own:
  `"apps": { "notes": { "title": "Notes", "bundleIDs": ["com.apple.Notes"], "buttons": { "a": "cmd+n" } } }`
- A config can press any keys for you, so treat one you get from someone else like code: read it first.
- Pointer tuning is clamped to safe ranges; pointer and scroll run only on the base layer.

## Status and verification

While running, the app writes `~/Library/Application Support/Toolpad/runtime.json` with `pid`, `axTrusted`, `inputMonitoring`, `controllerConnected`, `controllerName`, `batteryPercent`, `layer`, `lastAction`, `lastHexError`, `configWarnings`, `launchAtLogin`, `controllerFamily`, `frontApp` and `waitingAgents`, among others.

```sh
./scripts/test.sh                               # core tests, rebuild, event-pipeline self test
./build/Toolpad.app/Contents/MacOS/Toolpad --probe 5
./build/Toolpad.app/Contents/MacOS/Toolpad --render-cheatsheet out.png --appearance dark
```

- `scripts/test.sh` runs the core state-machine suite, tries the Hex 4 commands against a stand-in socket, rebuilds the app, and runs `--selftest`: it posts real key and scroll events through a tap that swallows them, checks the modifier key down/up sequence around a chord, checks that shortcuts carry the same flags as a real keyboard, posts a live pointer event at the current cursor position, checks mouse event construction without posting (click states, drag deltas, right/middle clicks), verifies leader-sequence timing and, if Hex 3 is installed, runs `hex --help`.
- `--agents` lists what the OpenCode plugin reports; `--rumble` plays the three buzz patterns.
- `--windows` lists the windows that switching will cycle through, without touching them.
- `--probe [seconds]` prints permission state and logs controller input it sees.
- `--selftest` and `--probe` require the invoking terminal (or app) to have Accessibility permission.

## Layout

```
Sources/ToolpadCore/   PadState, Action/KeyParser, Config, Engine, AppProfile, AgentTracker (pure Swift, tested)
Sources/ToolpadApp/    ControllerMonitor, EventPoster, ActionExecutor, WindowCycler, HexRunner, BloodHexClient, AgentCenter, Rumbler, Overlay,
                       AppDelegate, Theme, CheatSheetView, Probe, SelfTest
opencode-plugin/       reports OpenCode tab status and switches tabs on request
Resources/Fonts/       InterVariable + Open Mono (with licenses)
Tests/main.swift       core test suite
Tests/Hex/             Hex 4 commands against a stand-in socket
scripts/build.sh       build + optional install
scripts/setup-signing.sh  one-time stable code-signing identity in the login keychain
scripts/test.sh        core tests + build + selftest
```

## Known limits

- PlayStation support follows Apple's controller API but has not been tried on a real PlayStation controller yet.
- The `Share` and `Home` buttons have not been seen reaching the app from an Xbox Wireless Controller, so do not rely on them.
- Toolpad does not take the controller away from other apps, so a game in front still gets the same buttons. Pause Toolpad while gaming.
- The controller does nothing while the Mac is locked.
- OpenCode actions are ordinary keystrokes sent to the focused window. Tab switching and agent alerts need the plugin.
- Hex actions need an official build of the Hex app, signed by Anomaly. Hex 4 (Blood Hex) has to be running; if it is closed, starting something opens it. Hex 3 needs its `hex` command in `~/.local/bin`, `/opt/homebrew/bin` or `/usr/local/bin`. If both are installed and Hex 4 is closed, Hex 3 is used.
- With Hex 4, custom `hex:` actions work only for the commands on the default buttons, and **Paste last dictation** presses `⌥⇧V`. If you changed that shortcut in Hex, set the button to your own keys, such as `"x": "cmd+shift+v"`.

## Privacy

Toolpad makes no network connections and has no analytics. It writes its settings, status and a local log to `~/.config/toolpad` and `~/Library/Application Support/Toolpad`. The log holds button presses, actions, the names of apps you switch to and the titles of OpenCode sessions, and is cleared when it passes 512 KB. The status file names the app in front. Neither holds what you type or window titles. Accessibility permission lets it press keys and click for you, so install it only from source you trust.

## License

[MIT](LICENSE). The pop-ups adapt the keycap, capsule, colors and motion of [Hex](https://github.com/anomalyco/hex) and its [Rune](https://github.com/anomalyco/rune) toolkit, also MIT (`Resources/Licenses`). Inter and Open Mono are bundled under the SIL Open Font License (`Resources/Fonts`). Toolpad is not affiliated with Anomaly, Microsoft or Sony.
