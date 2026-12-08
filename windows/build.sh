#!/bin/sh
# ghostgrid for Linux: build.ps1's counterpart (the same Tauri app, built
# and packaged on Linux). Needs Node 20+, Rust 1.86+ and WebKitGTK 4.1 and
# GTK 3 development files (docs/linux.md, Build from source).
#
#   ./build.sh run       # dev build with hot reload (tauri dev)
#   ./build.sh test      # unit tests: TypeScript (vitest) and Rust (cargo test)
#   ./build.sh app       # release build of the app: target/release/ghostgrid
#   ./build.sh check     # typecheck, lint, tests and the release app (what CI runs)
#   ./build.sh packages  # AppImage, .deb and .rpm: target/release/bundle/
#   ./build.sh install   # build the AppImage and put it in ~/.local/bin, with a menu entry
#   ./build.sh release   # signed packages + latest-linux.json in build/release (docs/linux.md, Releases)
#   ./build.sh clean
set -eu
cd "$(dirname "$0")"

step() {
    printf '\033[36m==> %s\033[0m\n' "$1"
    shift
    "$@"
}

deps() {
    [ -d node_modules ] || step "npm ci" npm ci
}

tests() {
    deps
    step "prepare (session helper, icons)" node scripts/prepare.mjs
    step "vitest" npx vitest run
    step "cargo test" cargo test --workspace
}

version() {
    node -p "require('./package.json').version"
}

unsigned='{"bundle":{"createUpdaterArtifacts":false}}'

case "${1:-run}" in
    run) deps; step "tauri dev" npx tauri dev ;;
    test) tests ;;
    app) deps; step "tauri build (no packages)" npx tauri build --no-bundle ;;
    check)
        deps
        step "typecheck" npx tsc --noEmit
        tests
        step "clippy" cargo clippy --workspace --all-targets -- -D warnings
        step "tauri build (no packages)" npx tauri build --no-bundle
        ;;
    packages) deps; step "tauri build" npx tauri build --config "$unsigned" ;;
    install)
        deps
        step "tauri build (AppImage)" npx tauri build --bundles appimage --config "$unsigned"
        image=$(ls -t target/release/bundle/appimage/*.AppImage | head -n 1)
        mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/128x128/apps"
        install -m 0755 "$image" "$HOME/.local/bin/ghostgrid.AppImage"
        install -m 0644 src-tauri/icons/128x128.png "$HOME/.local/share/icons/hicolor/128x128/apps/ghostgrid.png"
        cat > "$HOME/.local/share/applications/ghostgrid.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=ghostgrid
Comment=A terminal where each tab is an animated, auto-balanced grid of panes
Exec=$HOME/.local/bin/ghostgrid.AppImage %F
Icon=ghostgrid
Terminal=false
Categories=System;TerminalEmulator;
StartupWMClass=ghostgrid
DESKTOP
        echo "Installed ~/.local/bin/ghostgrid.AppImage and a menu entry. Settings > Put gg on PATH adds the gg command."
        echo "(A build from source has no update key: install a release package to get updates.)"
        ;;
    release)
        # Updates are signed with the updater key (docs/linux.md, Releases);
        # the app only accepts updates signed with it. CI does this on every
        # published release (.github/workflows/linux-release.yml); this is
        # the same by hand.
        [ -n "${TAURI_SIGNING_PRIVATE_KEY:-}" ] || { echo "set TAURI_SIGNING_PRIVATE_KEY (and TAURI_SIGNING_PRIVATE_KEY_PASSWORD) first" >&2; exit 1; }
        [ -n "${GHOSTGRID_UPDATER_PUBKEY:-}" ] || { echo "set GHOSTGRID_UPDATER_PUBKEY to the public key, so the build can check its own updates" >&2; exit 1; }
        deps
        step "tauri build (release)" npx tauri build --config "$(node scripts/updater-config.mjs)"
        v=$(version)
        rm -rf build/release && mkdir -p build/release
        for f in target/release/bundle/appimage/*"$v"*.AppImage target/release/bundle/deb/*"$v"*.deb target/release/bundle/rpm/*"$v"*.rpm; do
            cp "$f" "$f.sig" build/release/
            (cd build/release && sha256sum "$(basename "$f")" > "$(basename "$f").sha256")
        done
        node scripts/linux-feed.mjs build/release "$v" > build/release/latest-linux.json
        echo "Wrote build/release. Upload with: gh release upload v$v build/release/*"
        ;;
    clean) rm -rf target dist node_modules src-tauri/gen src-tauri/binaries src-tauri/icons ;;
    *) echo "unknown task '$1' (run, test, app, check, packages, install, release, clean)" >&2; exit 64 ;;
esac
