<p align="center">
  <img src="design/logo.png" width="128" alt="Deskterm icon" />
</p>

<h1 align="center">Deskterm</h1>

<p align="center">
  A terminal that is always there: a widget on your desktop,<br/>
  and one that grows out of the screen edge.<br/>
  <em>Formerly Concha.</em>
</p>

<p align="center">
  🌐 <a href="https://deskterm.vercel.app"><strong>deskterm.vercel.app</strong></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-blue?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9-orange?logo=swift" alt="Swift 5.9" />
  <img src="https://img.shields.io/badge/license-MIT-lightgrey" alt="MIT" />
</p>

---

<p align="center">
  <img src="docs/drawer.png" width="520" alt="The edge terminal: a header with the current folder and a pin, and the shell below" />
</p>
<p align="center"><em>The edge terminal. Rest the pointer against the side of the screen and it grows out of the edge; move away and it sinks back.</em></p>

<p align="center">
  <img src="docs/large.png" width="270" alt="The desktop widget, large size" />
  &nbsp;&nbsp;
  <img src="docs/idle.png" width="270" alt="The desktop widget at rest, with the idle rain" />
</p>
<p align="center">
  <img src="docs/medium.png" width="270" alt="The desktop widget, medium size" />
</p>
<p align="center"><em>The desktop widget: large, large at rest, and medium — the footprints of native macOS widgets.</em></p>

**Deskterm** gives you a real terminal without opening one. Two ways in, each
with its own shell:

- **The edge terminal.** Rest the pointer against a side of the screen: a seam
  lights up under it and swells into a terminal, joined to the edge, with the
  keyboard, right where your hand is. Run the command, move the pointer away,
  and it sinks back. The shell keeps running while it is hidden, so it returns
  exactly as you left it.
- **The desktop widget.** A terminal in the footprint of a native macOS
  widget, just above the wallpaper and under your windows, on every Space,
  always in the same place. Click it and type. When you leave it alone, a
  slow rain of glyphs falls over it until you come back.

Use both, or switch either one off: click the Dock icon and the Settings
window has a switch for each. It is the sibling of
[Desktune](https://github.com/aalemoro/Desktune); the two share a desktop at
[deskapps.vercel.app](https://deskapps.vercel.app).

<p align="center">
  <img src="docs/settings.png" width="340" alt="The Settings window: a switch, an edge and a size for the edge terminal; a switch, a size and the idle animation for the widget" />
</p>

## ✨ Features

### The edge terminal

- 🫳 **Out when you reach for it** — rest the pointer against the edge and a
  seam lights up under it; a moment later it swells into the terminal, right
  where the pointer is, with the keyboard. Left, right, top or bottom: your
  choice.
- 🪟 **A tab of the edge, not a window beside it** — it is joined to the
  screen edge and grows out of it with a small spring, in under half a
  second. Nothing slides across your work.
- 🫴 **Back the moment you move away** — no button to press, no waiting: it
  sinks into the seam in under two tenths of a second. A text selection
  dragged past the border, or an open menu, does not send it back.
- 📌 **Pin it** when you want it to stay, with the pin in its header; the
  arrow next to the pin sends it back.
- 🧭 **A header that knows where you are** — the shell's current folder and
  the program in the foreground (`zsh`, `vim`, `npm`…), read from the system:
  nothing to add to your dotfiles.
- 🎯 **Hard to trigger by accident** — it ignores drags that end at the edge,
  and leaves the corners to macOS's hot corners.
- 📐 **Three sizes**, tall on the sides and wide on top and bottom, and its
  own text size.

<p align="center">
  <img src="docs/drawer-top.png" width="640" alt="The edge terminal at the top of the screen: a wide drawer under the menu bar" />
</p>
<p align="center"><em>From the top or the bottom edge, it is wide.</em></p>

### The desktop widget

- 🖥 **A true desktop widget** — above the wallpaper, below every window,
  visible on all Spaces, back after every reboot.
- 📐 **Native widget sizes** — medium (2 × 1) and large (2 × 2), snapped to
  the same grid as macOS's own widgets.
- 🧊 **Fixed, like a real widget** — a stray drag never moves it. Relocate
  with **⌘-drag**; it settles into the nearest grid slot.
- 🧭 **It says where you are** — a line at the bottom shows the shell's
  folder and the program that is running.
- ⌨️ **One shortcut away** — **⌃⌥T** lifts the widget above everything and
  gives it the keyboard; press it again and it sinks back to the desktop.
- 🌧 **Alive when idle** — after two minutes with no key and no new output,
  a quiet rain of characters covers the terminal. The session underneath is
  untouched; a click, a key or new output brings it straight back. The
  animation pauses whenever the widget is covered, and respects
  *Reduce Motion*.

### Both

- 🐚 **A real shell** — your own login shell (zsh with your `~/.zshrc`,
  `~/.zprofile`…) on a real pseudo-terminal. Colours, `vim`, `htop`, `ssh`,
  everything a terminal runs. Emulation by
  [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).
- ♻️ **Never a dead prompt** — `exit` or ⌃D starts a fresh shell.
- 🖤 **Black and violet** — nearly opaque, so the wallpaper never gets in
  the way of what you are reading.
- ⚙️ **Easy to find, easy to switch off** — the Dock icon opens Settings, and
  its right-click menu has the two switches. The same choices are in each
  terminal's right-click menu. Prefer no Dock icon? Turn it off in Settings.
- 🇮🇹 **English and Italian** interface.

## ⌨️ Shortcuts

| | |
|---|---|
| **Pointer against the edge** | Bring the edge terminal out; move away to send it back |
| **⌃⌥T** (anywhere) | Bring the widget to the front / send it back. With the widget switched off, it opens the edge terminal instead |
| **⌘-drag** | Move the widget |
| **⌘C** / **⌘V** | Copy the selection / paste |
| **⌘K** | Clear the screen |
| **⌘+** / **⌘−** / **⌘0** | Text bigger / smaller / default |
| **⌘,** | Settings |
| **Dock icon** | Settings; right-click it to switch the edge terminal or the widget on and off |
| **Right-click** on a terminal | Edge and size of the drawer, widget on or off, idle animation, launch at login, quit |

The global shortcut can be changed with `defaults` (a virtual key code and a
Carbon modifier mask), then relaunch:

```bash
# ⌃⌥T is key code 17 with modifiers 6144 (control 4096 + option 2048)
defaults write io.github.aalemoro.deskterm hotKeyCode -int 17
```

## 📦 Install

### The quick way — one line in Terminal

```bash
curl -fsSL https://deskterm.vercel.app/install.sh | bash
```

It downloads the latest release, checks its signature, puts it in
Applications and opens it. [Read the script](docs/install.sh) first if you
like; it is short.

### Option 1 — Download the app

1. Grab **`Deskterm-x.y.z-macOS.zip`** from the
   [latest release](https://github.com/aalemoro/Deskterm/releases/latest)
   (Apple silicon).
2. Unzip it and drag **Deskterm.app** into **Applications**.
3. First launch: the build is ad-hoc signed, so macOS blocks it once. Clear
   the quarantine flag, then open it:

   ```bash
   # Tells Gatekeeper you trust the app you just downloaded
   xattr -dr com.apple.quarantine /Applications/Deskterm.app
   ```

### Option 2 — Homebrew

```bash
brew install --cask aalemoro/tap/deskterm
```

Recent Homebrew versions refuse casks from a tap you haven't trusted yet: run
the `brew trust` command Homebrew prints, then repeat the install. Finally
clear the quarantine flag as in step 3 above (Homebrew prints that command
too).

### Option 3 — Build from source

Deskterm builds with the Swift toolchain alone — Xcode is not needed, the
Command Line Tools are enough.

```bash
git clone https://github.com/aalemoro/Deskterm.git && cd Deskterm && make install
```

`make install` compiles a release build, assembles `Deskterm.app` (ad-hoc
signed) and copies it into `/Applications`.

Either way: launch it once, and from then on it starts at login. The widget
appears in the bottom-right corner of the desktop — under your windows, so
look there, or press **⌃⌥T**. The edge terminal is on the right edge of the
screen (the left one if your Dock is on the right): push the pointer against
it, away from the corners. To change the edge, the sizes, or to switch
either terminal off, click Deskterm's icon in the Dock.

**Coming from Concha?** Deskterm is the same app under a new name. Quit and
delete Concha.app, then install Deskterm: on first launch it takes over
Concha's settings and the widget's position. With Homebrew, uninstall the
`concha` cask first.

## 🔒 Good to know

- **Not sandboxed.** A terminal has to run your shell with your permissions,
  so Deskterm cannot be sandboxed and cannot ship on the Mac App Store.
- **No permissions to grant.** The edge terminal only needs to know where the
  pointer is, which macOS lets any app follow. Deskterm never reads keys typed
  in other apps.
- **Privacy prompts.** The first time a command touches Desktop, Documents or
  Downloads, macOS asks whether *Deskterm* may access that folder — the same
  prompt Terminal shows. Rebuilding the app (ad-hoc signature) makes macOS
  ask again.
- **Edges macOS already uses.** The top edge is the menu bar's, the bottom
  one usually the Dock's, and with Stage Manager the left one shows its
  strip. The drawer works there too, but the side that is free is the most
  comfortable. Where two displays touch there is no edge to push against:
  the drawer uses the outer ones.
- **Clipboard.** Programs can copy *to* the clipboard (OSC 52), but a
  program's request to *read* it is refused: otherwise any file you `cat`
  could read what you last copied.
- **⌥ types characters.** Option is not sent as Meta, so `@ # [ ] { } ~`
  work on Italian and other European keyboards.

## 🛠 Development

```bash
make test       # unit tests: drawer geometry and open/close rule, grid, idle timer, rain
```

```bash
make selftest   # scripted run of the real app, with snapshots and a report
```

```bash
make run        # build and launch from ./build
```

`make selftest` starts the app and types commands into shells with a
throwaway configuration (nothing reaches your history file). It waits for the
idle animation, wakes it with new output, a click and a key, uses the
bring-to-front path, runs `exit`, changes size; then it works the edge
terminal with a pointer of its own — the real one is never moved — checking
that it comes out, takes the keys, keeps its session, goes back, stays when
pinned and ignores corners and drags. It writes PNG snapshots plus
`report.json` into `build/selftest`. It takes the keyboard twice, for a
fraction of a second each time, to check that it can.

```
Sources/DesktermKit   pure logic, no AppKit — EdgeDrawer, WidgetGrid, IdleTracker, RainField
Sources/Deskterm      the app — widget, edge drawer, terminal, rain view, hot key, menus
Tests/DesktermKitTests
scripts/              Info.plist template, icon generator
```

## 🙏 Acknowledgements

Terminal emulation is [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)
by Miguel de Icaza (MIT) — see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## 📄 License

MIT — © 2026 Alessandro Gaudio
