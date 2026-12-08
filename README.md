<h1 align="center">ghostgrid</h1>

<p align="center">
  A terminal where every tab is an animated, self-balancing grid of panes.<br>
  Built on Ghostty's engine on macOS, with Windows and Linux apps that work the same way.
</p>

<p align="center">
  <a href="https://github.com/brettbergin/ghostgrid/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/brettbergin/ghostgrid/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/brettbergin/ghostgrid/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/brettbergin/ghostgrid"></a>
  <img alt="Platforms: macOS, Windows and Linux" src="https://img.shields.io/badge/platforms-macOS%20%7C%20Windows%20%7C%20Linux-blue">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-green"></a>
</p>

<p align="center">
  <img src="docs/images/ghostgrid.gif" alt="ghostgrid adding panes one at a time while the grid rebalances, then cycling layouts and zooming a pane" width="900">
</p>

Open a pane and the grid makes room for it. Close one and the rest fill the
space. You never pick a split direction: ghostgrid lays panes out for you,
animates every change so you can follow it, and gets out of the way.

It is made for running several things at once, such as a few coding agents,
a build, a log tail and a shell, and for knowing which of them needs you.

```bash
brew install --cask brettbergin/tap/ghostgrid
```

## Contents

- [Features](#features)
- [Install](#install)
- [Quick start](#quick-start)
- [LLM integration](#llm-integration)
- [Your Ghostty config](#your-ghostty-config)
- [Build from source](#build-from-source)
- [How it is put together](#how-it-is-put-together)
- [Contributing](#contributing)
- [License](#license)

## Features

### A grid that arranges itself

- **Auto-balanced panes.** Panes fill balanced rows (1, 1x2, 2+1, 2x2,
  3+2, ...), and a tall window turns the grid into columns.
- **Three layouts.** Grid, Main + Stack and Columns, cycled with one key.
  Rotate any of them, zoom a pane to fill the tab, or drag the gap between
  two panes to resize just those two.
- **Animated, not jumpy.** New panes launch out of the pane you were in,
  and terminal text moves with its pane. Pick Springy, Smooth or Off.
- **Drag to reorder.** Drag a pane by its header onto another to swap
  them, or onto a tab to move it there.

<p align="center">
  <img src="docs/images/grid.png" alt="A ghostgrid tab with five panes, pane headers showing shell, folder and git branch, and three tabs, two of them renamed and colored" width="900">
</p>

### Tabs

- Each tab is its own grid with its own layout, zoom and broadcast.
- Rename tabs, color them, drag them along the bar, onto another window,
  or out into a window of their own. Shells keep running through the move.

### Shells that outlive the app

- **Quit without losing anything.** Every shell runs in a small background
  helper, so builds, agents and editors keep going when you quit ghostgrid
  or it updates itself. Relaunch and each pane reattaches with its recent
  output.
- **Session restore.** Windows, tabs, panes, focus and zoom come back
  where you left them.

### Knowing where to look

- **Pane headers** show each pane's shell, folder and git branch.
- **Activity badges** mark panes you are not looking at: a bell, a long
  command that finished, or one that failed with its exit code. Background
  tabs show the same badge.
- **Attention grid.** A pane that is waiting for you (a bell, a
  notification from an agent, a long command finishing) grows a little
  until you focus it. Nothing else moves the grid.
- **Footer.** A thin bar along the bottom of each window shows the
  ghostgrid version you are running, a new version when there is one
  (click it to install), the model LLM integration uses (when it is on),
  then CPU, memory in use, network traffic per second and the time. It
  samples every two seconds only while it shows; turn it off in
  Settings > Footer.

### Working across panes

- **Command blocks.** Every command becomes a block with its output, exit
  status and duration. Fold, copy or rerun any of them, or copy the last
  command's output with one key.
- **Broadcast typing.** Type into every pane of a tab at once, with an
  unmistakable red BROADCAST state while it is on.
- **Shell picker and app launcher.** Choose a shell per pane (zsh, nushell
  or bash on macOS; PowerShell, Command Prompt, Git Bash, WSL and nushell
  on Windows; zsh, nushell, bash and fish on Linux), then optionally launch an app in it from your own list,
  such as `claude`, `opencode`, `lazygit` or `btop`.
- **`gg`.** `gg` opens a pane in the current folder from any terminal, and
  `gg ~/code/api ~/code/web` opens one per folder.

<table>
  <tr>
    <td width="50%"><img src="docs/images/command-blocks.png" alt="The Command Blocks panel listing five commands with their output, duration and exit status"></td>
    <td width="50%"><img src="docs/images/broadcast.png" alt="Three panes with red BROADCAST headers showing the same command typed into each"></td>
  </tr>
  <tr>
    <td align="center">Command blocks</td>
    <td align="center">Broadcast typing</td>
  </tr>
</table>

### Optional LLM help, on your machine

Ask a local model why a command failed, or what a piece of output means.
It is off until you turn it on. See [LLM integration](#llm-integration).

### Three platforms, one design

| | macOS | Windows | Linux |
|---|---|---|---|
| Terminal engine | [libghostty](https://ghostty.org) (Ghostty's engine) | [xterm.js](https://xtermjs.org) | [xterm.js](https://xtermjs.org) |
| App | Swift and AppKit | [Tauri 2](https://tauri.app), Rust and TypeScript | the Windows app, built for Linux (WebKitGTK) |
| Runs on | macOS 14 or later, Apple silicon | Windows 10 (1809 or later) and 11, x64 | x86_64 and aarch64 with WebKitGTK 4.1 (Ubuntu 22.04+, Debian 12, Fedora 38+, Arch), X11 and Wayland |
| Shortcuts | Cmd | Ctrl+Shift and Ctrl+Alt | Ctrl+Shift and Ctrl+Alt |
| Docs | [docs/macos.md](docs/macos.md) | [windows/README.md](windows/README.md) | [docs/linux.md](docs/linux.md) |

libghostty has no embedding API for Windows or Linux yet, so those apps
pair the same grid, tabs, kept shells, command blocks and explain panel
with xterm.js, and map what they can from your Ghostty config.

## Install

### macOS

With [Homebrew](https://brew.sh):

```bash
brew install --cask brettbergin/tap/ghostgrid
```

The app is signed and notarized, and the cask puts `gg` on your PATH. You
can also download the DMG from the
[latest release](https://github.com/brettbergin/ghostgrid/releases/latest).

ghostgrid checks for a new release once a day and updates itself in place;
your shells keep running through the update. **ghostgrid > Check for
Updates...** checks now, and `brew upgrade --cask ghostgrid` works too.

### Linux

On Debian, Ubuntu and their derivatives (amd64 and arm64), add ghostgrid's
apt repository and install it; updates then arrive with your system updates
(`sudo apt upgrade`):

```bash
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://brettbergin.github.io/ghostgrid/apt/ghostgrid.gpg | sudo tee /etc/apt/keyrings/ghostgrid.gpg >/dev/null
curl -fsSL https://brettbergin.github.io/ghostgrid/apt/ghostgrid.sources | sudo tee /etc/apt/sources.list.d/ghostgrid.sources >/dev/null
sudo apt update && sudo apt install ghostgrid
```

Every release also has an AppImage, a .deb and an .rpm for x86_64 and
aarch64 on the [latest release](https://github.com/brettbergin/ghostgrid/releases/latest)
page:

```bash
sudo apt install ./ghostgrid_<version>_amd64.deb     # Debian, Ubuntu
sudo dnf install ./ghostgrid-<version>-1.x86_64.rpm  # Fedora
chmod +x ghostgrid_<version>_amd64.AppImage && ./ghostgrid_<version>_amd64.AppImage  # anywhere
```

Each of those updates itself in place, as on macOS, and your shells keep
running through the update. (Installed from the apt repository, ghostgrid
leaves updates to apt.) Turn on **Settings > Put gg on PATH** for `gg`. More in
[docs/linux.md](docs/linux.md).

### Windows

Releases do not include a Windows installer yet, so build it from source.
With Node.js, Rust and the Visual Studio C++ build tools installed:

```powershell
cd windows
.\build.cmd install   # builds the installer and installs it for the current user
```

Prerequisites and the other build tasks are in
[windows/README.md](windows/README.md#build-and-run).

## Quick start

Open ghostgrid, pick a shell, then add panes and watch the grid rebalance.

| Action | macOS | Windows and Linux |
|---|---|---|
| New pane | Cmd+D | Ctrl+Shift+D |
| New pane, choosing the shell | Cmd+Shift+D | Ctrl+Alt+Shift+D |
| New tab | Cmd+T | Ctrl+Shift+T |
| Close pane | Cmd+W | Ctrl+Shift+W |
| Focus the pane in a direction | Cmd+Option+arrows | Ctrl+Alt+arrows |
| Swap with the neighbouring pane | Cmd+Shift+arrows | Ctrl+Alt+Shift+arrows |
| Zoom the pane and back | Cmd+Shift+Enter | Ctrl+Shift+Enter |
| Next layout | Cmd+Shift+L | Ctrl+Shift+L |
| Rotate the layout | Cmd+Ctrl+R | Ctrl+Alt+R |
| Broadcast typing on/off | Cmd+Option+I | Ctrl+Alt+I |
| Command blocks | Cmd+Shift+B | Ctrl+Shift+B |
| Explain the last failure | Cmd+Shift+E | Ctrl+Shift+E |
| Settings | Cmd+, | Ctrl+, |

From any terminal:

```bash
gg             # a pane in the current folder (launches ghostgrid if needed)
gg ~/code/api  # a pane in that folder; several folders open several panes
```

On macOS you can also drop a folder on the Dock icon. On Windows, turn on
**Settings > Put gg on PATH**, or use **Open in ghostgrid** in Explorer;
on Linux, the same setting puts `gg` in `~/.local/bin`.

Every key, setting and behavior is in the reference for
[macOS](docs/macos.md), [Windows](windows/README.md) and
[Linux](docs/linux.md).

## LLM integration

ghostgrid can ask a language model to explain what is on your screen. It
is built for a model running on your own machine, and it is **off by
default**: until you turn it on, nothing is sent to any model server.

<p align="center">
  <img src="docs/images/explain.png" alt="The explain panel under a failed git command, naming the typo and suggesting the corrected command" width="900">
</p>

Turn it on in **Settings > LLM integration**. That one switch covers every
feature that asks the model, and each feature has its own toggle under it:

- **Explain failures.** When a command fails in the pane you are working
  in, a panel at the bottom of the pane says why it failed and suggests one
  command to fix it, streaming in as the model writes. The panel never
  takes the keyboard, so a reflexive Return cannot run the suggestion.
  Press Cmd+Shift+E (Ctrl+Shift+E on Windows and Linux) to focus it; then Return
  types the fix and runs it, and Escape dismisses it.
- **Explain This.** Select any text in a pane (a command, an error, a
  log), right-click and choose **Explain This**. The panel says what it
  means and, when a command would fix a problem it shows, that command.
- **Model in the footer.** The footer names the model in use: the one set
  in Settings, else the one the server has loaded (looked up once a
  minute), or "no model" when none is.
- **Copy and Run.** A suggested command has **Copy** and **Run** buttons
  to its right: Copy puts it on the clipboard, and Run types it into the
  pane and runs it, as Return does. From the keyboard: Cmd+Shift+E
  (Ctrl+Shift+E on Windows and Linux) focuses the panel, then Return runs the
  command and Cmd+C (Ctrl+C) copies it.

What is sent, and where:

- A failure sends its command line and the end of its output; Explain This
  sends your selection. Either way it is 6 KB at most.
- The default server is [LM Studio](https://lmstudio.ai)'s local server at
  `http://localhost:1234/v1`, using a model it already has loaded. Any
  OpenAI-style server works; set the server and model in Settings.
- Output leaves your machine only if you point ghostgrid at a server on
  another one.
- Interrupted commands (Ctrl+C, Ctrl+Z, kill) are not explained.

## Your Ghostty config

ghostgrid has no theme or font settings of its own. It reads your Ghostty
config (`~/.config/ghostty` on macOS), so your theme, font, padding, cursor
and opacity carry over, and its own Settings cover only what ghostgrid
adds: the grid, tabs, shells, accent color and LLM integration.

- **macOS** renders with libghostty, so most options behave as they do in
  Ghostty. Custom shaders need a local libghostty build (`make
  libghostty`). The
  [coverage table](docs/macos.md#ghostty-feature-coverage) lists what the
  Ghostty app provides that ghostgrid replaces or leaves out.
- **Windows and Linux** map the options xterm.js can honor. The
  [coverage table](windows/README.md#ghostty-feature-coverage) lists them.

## Build from source

### macOS

Needs macOS 14 or later and Swift 6.2 or later. The Command Line Tools are
enough; full Xcode is only needed for `make libghostty`.

```bash
git clone https://github.com/brettbergin/ghostgrid.git
cd ghostgrid
make run       # debug build, assembled into build/ghostgrid.app and opened
make test      # unit tests
make check     # tests, the release app and shellcheck (what CI runs)
make install   # release build into /Applications, and gg into ~/.local/bin
```

Color themes are copied from an installed Ghostty.app at build time, so
install [Ghostty](https://ghostty.org) first if you want theme names to
resolve.

### Windows

Needs Node.js with npm, Rust 1.86 or later with the MSVC toolchain, and
WebView2 (part of Windows 11).

```powershell
git clone https://github.com/brettbergin/ghostgrid.git
cd ghostgrid\windows
.\build.cmd run       # dev build with hot reload
.\build.cmd test      # vitest and cargo test
.\build.cmd check     # typecheck, tests, clippy and the release app (what CI runs)
.\build.cmd install   # build the installer and install it for the current user
```

### Linux

Needs Node.js 20+, Rust 1.86+ and the WebKitGTK 4.1 and GTK 3 development
files ([docs/linux.md](docs/linux.md#build-from-source) lists the packages
per distribution).

```bash
git clone https://github.com/brettbergin/ghostgrid.git
cd ghostgrid/windows
./build.sh run       # dev build with hot reload
./build.sh test      # vitest and cargo test
./build.sh check     # typecheck, tests, clippy and the release app (what CI runs)
./build.sh install   # build the AppImage and install it in ~/.local/bin with a menu entry
```

## How it is put together

```
Sources/GhostGrid            the macOS app (AppKit): windows, grid, panes, menus
Sources/GhostGridCore        platform-free logic with unit tests: layout, sessions,
                             config flattening, shells, command blocks
Sources/ghostgrid-sessiond   the helper that owns every pane's shell
Tests/GhostGridTests         tests for the core module and the helper
Scripts/                     bundling, releases, the gg command
windows/src                  the Windows and Linux front end (TypeScript, xterm.js)
windows/src-tauri            the Windows and Linux app process (Rust, Tauri)
windows/crates               their core and helper, ported from the Swift ones
docs/macos.md                the macOS reference, including releases
docs/linux.md                the Linux reference, including releases
```

The macOS app links
[libghostty-spm](https://github.com/Lakr233/libghostty-spm), a prebuilt
libghostty with AppKit terminal views, pinned to an exact version because
libghostty's embedding API is not stable yet. In-app updates use
[Sparkle](https://sparkle-project.org). The two helpers speak the same
wire protocol on both platforms.

## Contributing

Issues and pull requests are welcome.

- **Found a bug?** [Open an issue](https://github.com/brettbergin/ghostgrid/issues)
  with your ghostgrid version, your OS, and the steps that show it. For
  shells that ended unexpectedly on macOS, attach
  `~/Library/Logs/ghostgrid/sessiond.log`.
- **Sending a change?** Run `make check` on macOS, `.\build.cmd check`
  in `windows\` on Windows, or `./build.sh check` in `windows/` on Linux
  first. CI runs all three on every pull request. A first-time
  contributor's run waits for approval.
- **Keep logic testable.** Behavior that does not need the UI lives in
  `GhostGridCore` (and its Windows counterparts `windows/src/core` and
  `windows/crates/ghostgrid-core`) with unit tests beside it. New logic
  should come with tests.
- **Two apps, one behavior.** The Windows and Linux app mirrors the
  macOS one. If
  your change affects both and you can only do one, say so in the pull
  request.
- **New LLM features** sit behind the LLM integration master switch, with
  their own toggle under it, and stay off by default.

## License

ghostgrid is released under the [MIT License](LICENSE).

It builds on [Ghostty](https://ghostty.org) by Mitchell Hashimoto and
contributors, [libghostty-spm](https://github.com/Lakr233/libghostty-spm),
[Sparkle](https://sparkle-project.org), [Tauri](https://tauri.app) and
[xterm.js](https://xtermjs.org). ghostgrid is an independent project and
is not affiliated with Ghostty.
