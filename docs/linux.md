# ghostgrid for Linux: reference

ghostgrid on Linux is the same app as ghostgrid on Windows, built for
Linux: a [Tauri 2](https://tauri.app) window (WebKitGTK) with
[xterm.js](https://xtermjs.org) panes, a Rust app process, and the same
session helper that keeps your shells running when the app quits. The
source is shared in [`windows/`](../windows) (the folder predates the Linux
port), so everything in the [Windows reference](../windows/README.md)
applies, with the Linux differences below.

Runs on x86_64 and aarch64 distributions with WebKitGTK 4.1 (Ubuntu 22.04
and later, Debian 12, Fedora 38 and later, Arch, openSUSE Tumbleweed), on
X11 and Wayland.

## Install

From the [latest release](https://github.com/brettbergin/ghostgrid/releases/latest),
pick one:

| Package | Install | Updates |
|---|---|---|
| AppImage (any distribution) | `chmod +x ghostgrid_<version>_amd64.AppImage`, then run it (keep it where you put it, e.g. `~/Applications`) | in place, no password |
| .deb (Debian, Ubuntu, Mint, Pop!_OS) | `sudo apt install ./ghostgrid_<version>_amd64.deb` | in app; asks for your password (pkexec) |
| .rpm (Fedora, RHEL, openSUSE) | `sudo dnf install ./ghostgrid-<version>-1.x86_64.rpm` | in app; asks for your password (pkexec) |

aarch64 machines take the `arm64` .deb, the `aarch64` .rpm or the
`aarch64` AppImage. The AppImage needs FUSE 2 (`libfuse2`, or `libfuse2t64`
on Ubuntu 24.04) to run.

ghostgrid checks for a new release once a day (Settings > Updates) and
offers it in the footer; installing it keeps every shell running and
relaunches the app. Each install only takes updates signed with ghostgrid's
release key, and an update replaces the package you installed (an AppImage
replaces itself; a .deb or .rpm installs the new package). A build from
source, or a package from somewhere else, never updates itself.

## Build from source

Needs Node.js 20+, Rust 1.86+ and the WebKitGTK and GTK development files:

```bash
# Debian / Ubuntu
sudo apt install libwebkit2gtk-4.1-dev libgtk-3-dev librsvg2-dev libssl-dev libxdo-dev file
# Fedora
sudo dnf install webkit2gtk4.1-devel gtk3-devel librsvg2-devel openssl-devel libxdo-devel file
# Arch
sudo pacman -S webkit2gtk-4.1 gtk3 librsvg openssl xdotool file
```

Then, in `windows/`:

```bash
./build.sh install   # builds the AppImage, puts it in ~/.local/bin with a menu entry
./build.sh run       # dev build with hot reload
./build.sh test      # vitest and cargo test
./build.sh check     # typecheck, tests, clippy and the release app (what CI runs)
./build.sh packages  # AppImage, .deb and .rpm in target/release/bundle/
```

## What is different from Windows

### Shells

The shell menu offers **1** zsh, **2** nushell, **3** bash, **4** fish
(the Mac's three, plus fish). Each is looked for on PATH, then in
`/usr/local/bin`, `/usr/bin`, `/bin`, Homebrew on Linux, Nix and
`/snap/bin`, then `~/.local/bin`, `~/.cargo/bin`, `~/.bun/bin`,
`~/.opencode/bin`, `~/.linuxbrew/bin` and `~/.nix-profile/bin`. Every shell
starts as a login shell in the pane's folder, with `TERM=xterm-256color`,
`COLORTERM=truecolor`, `TERM_PROGRAM=ghostgrid`, `TERM_PROGRAM_VERSION`,
`GHOSTGRID=1`, `GHOSTGRID_SHELL` and `GHOSTGRID_SESSION`.

| Shell | Started as | Prompt marks, folder, command lines |
|---|---|---|
| zsh | `zsh -l`, `ZDOTDIR` at ghostgrid's hook (your own `ZDOTDIR` is put back first) | ghostgrid's hook |
| bash | `bash --rcfile <hook> -i` (the hook loads your login files first) | ghostgrid's hook |
| fish | `fish -l` | fish's own (3.6 and later); no command-line report |
| nushell | `nu -l` | nushell's own |

The hooks are written to `~/.local/share/ghostgrid/hooks` on each launch.
`shell-integration = none` in the Ghostty config starts zsh and bash
plainly. Because every pane gets `TERM=xterm-256color`, ssh into hosts
without Ghostty's terminfo just works.

The app launcher (Settings > zsh and bash app launcher) opens after you
pick zsh or bash from the menu, as it does after zsh on macOS. Programs
are looked for in the same folders as shells.

### Files

| What | Where |
|---|---|
| Settings | `$XDG_CONFIG_HOME/ghostgrid/settings.json` (`~/.config/ghostgrid`) |
| Session, shell hooks, the helper's copy | `$XDG_DATA_HOME/ghostgrid/` (`~/.local/share/ghostgrid`) |
| Logs (`sessiond.log`, `ui.log` with `GHOSTGRID_DEBUG=1`) | `$XDG_STATE_HOME/ghostgrid/logs` (`~/.local/state/ghostgrid/logs`) |
| Ghostty config | `GHOSTGRID_CONFIG`, else `$XDG_CONFIG_HOME/ghostty/config.ghostty` or `config`, else `~/.config/ghostty/` (where Ghostty looks) |
| Ghostty themes | the config folder's `themes`, an installed Ghostty's (`/usr/share/ghostty/themes`), then the bundled ones |

### Shells that survive quitting

The session helper (`ghostgrid-sessiond`) runs in a session of its own, so
closing ghostgrid, or the terminal you started it from, does not end it.
It listens on a Unix socket in your runtime folder
(`$XDG_RUNTIME_DIR/ghostgrid/sessiond-v1.sock`; `/tmp/ghostgrid-<uid>`,
made private, without one), which only you can open: the folder is 0700,
the socket 0600, and the helper refuses any connection from another user.
It runs from a copy of itself in `~/.local/share/ghostgrid/bin`, so an
AppImage being unmounted at quit, or an update replacing the package,
does not touch it. Pseudoterminals are set to UTF-8 input (IUTF8), so
backspace erases a whole character.

When ghostgrid runs as an AppImage, the AppImage's own library and data
paths are removed from the environment your shells, links and editors
start with.

### Desktop

- **Clipboard:** X11 and Wayland (through the data-control protocol where
  the compositor has it, else XWayland). Copy-on-select copies to the
  clipboard, not the primary selection.
- **Links and files** open with `xdg-open`. **Open Config**
  (Ctrl+Alt+,) uses VS Code when `code` is installed, else your default
  app for text files.
- **gg:** Settings > Put gg on PATH writes `~/.local/bin/gg` (on PATH in
  most distributions' login shells). It starts ghostgrid in the background
  when it is not running, or hands the folders to the one that is.
- **Desktop notifications** (OSC 9 / 777) go through your desktop's
  notification service.
- **Moving tabs and panes between windows:** on X11 dropping a tab or pane
  on another ghostgrid window moves it there. Wayland does not tell apps
  where their windows are, so there a tab or pane let go outside its
  window always opens a new window.
- **Footer:** CPU from `/proc/stat`, memory in use (total less available)
  from `/proc/meminfo`, and network traffic of physical interfaces (not
  loopback, bridges, VPN tunnels or container interfaces) from
  `/proc/net/dev`.
- **Keys** are the Windows ones (Ctrl+Shift and Ctrl+Alt). Some desktops
  take Ctrl+Alt+arrows for switching workspaces; turn those off in your
  desktop's keyboard settings to use them for panes in ghostgrid.

### Ghostty feature coverage

As on Windows ([coverage table](../windows/README.md#ghostty-feature-coverage)):
xterm.js renders, so `custom-shader`, `background-blur`, `gtk-*` window
options and the other options it cannot honor are listed under
Settings > Ghostty > Not on Linux.

## Releases

Linux packages are built by GitHub Actions
([`linux-release.yml`](../.github/workflows/linux-release.yml)) whenever a
release is published, so the usual Mac release (`make release`, then
`gh release create v<version> ...`) also publishes Linux. About fifteen
minutes later the release has the AppImage, .deb and .rpm for x86_64 and
aarch64, each with its updater signature, and `latest-linux.json`, the feed
installed Linux apps read from the latest release. The workflow checks that
`windows/package.json` matches the release tag, so the version-bump PR
must bump it as it does today.

One-time setup, in the repository's Settings > Secrets and variables >
Actions:

1. Secret `TAURI_SIGNING_PRIVATE_KEY`: the updater signing key (the one
   Windows releases use, made by `npx tauri signer generate`), and secret
   `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` if it has a password.
2. Variable `GHOSTGRID_UPDATER_PUBKEY`: its public half, built into the app
   so it can check its own updates.

Without them the workflow stops with an error naming them. To add Linux
packages to a release that already exists, run the workflow by hand
(Actions > Linux release > Run workflow, with the tag). `./build.sh release`
does the same build on a Linux machine with the key in the environment,
writing `build/release/` for `gh release upload v<version> build/release/*`.
