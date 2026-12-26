<p align="center">
  <img src="design/logo.png" width="128" alt="Concha icon" />
</p>

<h1 align="center">Concha</h1>

<p align="center">
  A terminal that lives on your desktop, like a widget.<br/>
  <em>concha</em> · Latin for "shell"
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-blue?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-5.9-orange?logo=swift" alt="Swift 5.9" />
  <img src="https://img.shields.io/badge/license-MIT-lightgrey" alt="MIT" />
</p>

---

<p align="center">
  <img src="docs/large.png" width="300" alt="Concha, large size" />
  &nbsp;&nbsp;
  <img src="docs/idle.png" width="300" alt="Concha at rest, with the idle rain" />
</p>

<p align="center">
  <img src="docs/medium.png" width="300" alt="Concha, medium size" />
</p>
<p align="center"><em>Large, large at rest, and medium — the footprints of native macOS widgets.</em></p>

**Concha** puts a real terminal on your desktop, in the footprint of a native
macOS widget. It sits just above the wallpaper and under your windows, on
every Space, always in the same place — click it and type. When you leave it
alone, a slow rain of glyphs falls over it until you come back.

It is the sibling of [Rota](https://github.com/aalemoro/Rota), and behaves the
same way: fixed position, native grid, no Dock icon.

## ✨ Features

- 🐚 **A real shell** — your own login shell (zsh with your `~/.zshrc`,
  `~/.zprofile`…) on a real pseudo-terminal. Colours, `vim`, `htop`, `ssh`,
  everything a terminal runs. Emulation by
  [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm).
- 🖥 **A true desktop widget** — above the wallpaper, below every window,
  visible on all Spaces, back after every reboot.
- 📐 **Native widget sizes** — medium (2 × 1) and large (2 × 2), snapped to
  the same grid as macOS's own widgets.
- 🧊 **Fixed, like a real widget** — a stray drag never moves it. Relocate
  with **⌘-drag**; it settles into the nearest grid slot.
- ⌨️ **One shortcut away** — **⌃⌥T** lifts the widget above everything and
  gives it the keyboard; press it again and it sinks back to the desktop.
- 🌧 **Alive when idle** — after two minutes with no key and no new output,
  a quiet rain of characters covers the terminal. The session underneath is
  untouched; a click, a key or new output brings it straight back. The
  animation pauses whenever the widget is covered, and respects
  *Reduce Motion*.
- ♻️ **Never a dead prompt** — `exit` or ⌃D starts a fresh shell.
- 🫥 **Chrome-free** — no Dock icon, no menu bar item, no window buttons.
  Everything lives in the right-click menu.
- 🇮🇹 **English and Italian** interface.

## ⌨️ Shortcuts

| | |
|---|---|
| **⌃⌥T** (anywhere) | Bring the widget to the front / send it back |
| **⌘-drag** | Move the widget |
| **⌘C** / **⌘V** | Copy the selection / paste |
| **⌘K** | Clear the screen |
| **⌘+** / **⌘−** / **⌘0** | Text bigger / smaller / default |
| **Right-click** | Size, idle animation, keep on top, launch at login, quit |

The global shortcut can be changed with `defaults` (a virtual key code and a
Carbon modifier mask), then relaunch:

```bash
# ⌃⌥T is key code 17 with modifiers 6144 (control 4096 + option 2048)
defaults write io.github.aalemoro.concha hotKeyCode -int 17
```

## 📦 Install

### Option 1 — Download the app

1. Grab **`Concha-x.y.z-macOS.zip`** from the
   [latest release](https://github.com/aalemoro/Concha/releases/latest)
   (Apple silicon).
2. Unzip it and drag **Concha.app** into **Applications**.
3. First launch: the build is ad-hoc signed, so macOS blocks it once. Clear
   the quarantine flag, then open it:

   ```bash
   # Tells Gatekeeper you trust the app you just downloaded
   xattr -dr com.apple.quarantine /Applications/Concha.app
   ```

### Option 2 — Homebrew

```bash
brew install --cask aalemoro/tap/concha
```

Recent Homebrew versions refuse casks from a tap you haven't trusted yet: run
the `brew trust` command Homebrew prints, then repeat the install. Finally
clear the quarantine flag as in step 3 above (Homebrew prints that command
too).

### Option 3 — Build from source

Concha builds with the Swift toolchain alone — Xcode is not needed, the
Command Line Tools are enough.

```bash
git clone https://github.com/aalemoro/Concha.git && cd Concha && make install
```

`make install` compiles a release build, assembles `Concha.app` (ad-hoc
signed) and copies it into `/Applications`.

Either way: launch it once, and from then on it starts at login. The widget
appears in the bottom-right corner of the desktop — under your windows, so
look there, or press **⌃⌥T**. Launching Concha again while it runs also
brings the widget to the front.

## 🔒 Good to know

- **Not sandboxed.** A terminal has to run your shell with your permissions,
  so Concha cannot be sandboxed and cannot ship on the Mac App Store.
- **Privacy prompts.** The first time a command touches Desktop, Documents or
  Downloads, macOS asks whether *Concha* may access that folder — the same
  prompt Terminal shows. Rebuilding the app (ad-hoc signature) makes macOS
  ask again.
- **Clipboard.** Programs can copy *to* the clipboard (OSC 52), but a
  program's request to *read* it is refused: otherwise any file you `cat`
  could read what you last copied.
- **⌥ types characters.** Option is not sent as Meta, so `@ # [ ] { } ~`
  work on Italian and other European keyboards.

## 🛠 Development

```bash
make test       # unit tests: grid snapping, idle timer, rain model
```

```bash
make selftest   # scripted run of the real app, with snapshots and a report
```

```bash
make run        # build and launch from ./build
```

`make selftest` starts the app, types commands into a shell with a throwaway
configuration (nothing reaches your history file), waits for the
idle animation, wakes it with new output, a click and a key, uses the
bring-to-front path, runs `exit`, changes size — and writes PNG snapshots plus
`report.json` into `build/selftest`. The app draws itself, so no
screen-recording permission is involved.

```
Sources/ConchaKit   pure logic, no AppKit — WidgetGrid, IdleTracker, RainField
Sources/Concha      the app — panel, terminal, rain view, hot key, menu
Tests/ConchaKitTests
scripts/            Info.plist template, icon generator
```

## 🙏 Acknowledgements

Terminal emulation is [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)
by Miguel de Icaza (MIT) — see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## 📄 License

MIT — © 2026 Alessandro Gaudio
