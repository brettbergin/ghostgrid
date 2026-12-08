//! Where ghostgrid keeps its files.
//!
//! Windows:
//! - `%APPDATA%\ghostgrid\settings.json`: ghostgrid's own options (roams).
//! - `%LOCALAPPDATA%\ghostgrid\`: what belongs to this machine: the session
//!   (`session.json`, which names shells running here), the shell hooks,
//!   the helper's copy of itself (`bin\`) and logs (`logs\`).
//!
//! Linux (the XDG base directories):
//! - `$XDG_CONFIG_HOME/ghostgrid/settings.json` (`~/.config/ghostgrid`).
//! - `$XDG_DATA_HOME/ghostgrid/` (`~/.local/share/ghostgrid`): the session,
//!   the shell hooks and the helper's copy of itself (`bin/`).
//! - `$XDG_STATE_HOME/ghostgrid/logs/` (`~/.local/state/ghostgrid/logs`).

use std::path::PathBuf;

#[cfg(windows)]
fn env_dir(key: &str) -> PathBuf {
    std::env::var_os(key).map(PathBuf::from).unwrap_or_else(|| home().join("AppData"))
}

/// An XDG base directory: the variable when it holds an absolute path,
/// else its default under home.
#[cfg(not(windows))]
fn xdg_dir(key: &str, default: &str) -> PathBuf {
    std::env::var_os(key)
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| home().join(default))
}

pub fn home() -> PathBuf {
    #[cfg(windows)]
    let found = std::env::var_os("USERPROFILE").or_else(|| std::env::var_os("HOME"));
    #[cfg(not(windows))]
    let found = std::env::var_os("HOME").filter(|h| !h.is_empty());
    found.map(PathBuf::from).unwrap_or_else(|| PathBuf::from(if cfg!(windows) { "C:\\" } else { "/" }))
}

#[cfg(windows)]
pub fn roaming() -> PathBuf {
    env_dir("APPDATA").join("ghostgrid")
}

#[cfg(not(windows))]
pub fn roaming() -> PathBuf {
    xdg_dir("XDG_CONFIG_HOME", ".config").join("ghostgrid")
}

#[cfg(windows)]
pub fn local() -> PathBuf {
    env_dir("LOCALAPPDATA").join("ghostgrid")
}

#[cfg(not(windows))]
pub fn local() -> PathBuf {
    xdg_dir("XDG_DATA_HOME", ".local/share").join("ghostgrid")
}

pub fn settings_file() -> PathBuf {
    roaming().join("settings.json")
}

pub fn session_file() -> PathBuf {
    local().join("session.json")
}

pub fn hooks_dir() -> PathBuf {
    local().join("hooks")
}

pub fn bin_dir() -> PathBuf {
    local().join("bin")
}

#[cfg(windows)]
pub fn logs_dir() -> PathBuf {
    local().join("logs")
}

#[cfg(not(windows))]
pub fn logs_dir() -> PathBuf {
    xdg_dir("XDG_STATE_HOME", ".local/state").join("ghostgrid").join("logs")
}

/// Writes `contents` to `path` through a temporary file, so a crash never
/// leaves half a file behind.
pub fn write_atomic(path: &std::path::Path, contents: &[u8]) -> std::io::Result<()> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let temp = path.with_extension("tmp");
    std::fs::write(&temp, contents)?;
    std::fs::rename(&temp, path)
}
