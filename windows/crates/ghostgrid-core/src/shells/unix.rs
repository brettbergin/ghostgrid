//! The shells a Linux pane can start, where each is found, and how each is
//! launched (the Linux counterpart of [`super::resolve`] and
//! [`super::launch`]). Like the rest of ghostgrid-core it works on strings
//! and callbacks, so it is tested the same on any host.
//!
//! The menu is the Mac's (zsh, nushell, bash) plus fish. zsh and bash run
//! through ghostgrid's own hooks ([`super::hooks`]: prompt marks, folder
//! and command-line reports); fish and nushell mark their own prompts.

use std::collections::BTreeMap;

use super::{LaunchResources, ShellChoice};
use crate::protocol::SessionLaunch;

/// The shells offered in every new pane, in menu order: (name, title,
/// program).
const CATALOG: [(&str, &str, &str); 4] = [
    ("zsh", "zsh", "zsh"),
    ("nushell", "nushell", "nu"),
    ("bash", "bash", "bash"),
    ("fish", "fish", "fish"),
];

/// Shells after which the app launcher menu is offered (they run
/// ghostgrid's hooks, so the first prompt is seen and the app's command
/// can be typed at it).
pub const LAUNCHER_SHELLS: [&str; 2] = ["zsh", "bash"];

fn set(env: &dyn Fn(&str) -> Option<String>) -> impl Fn(&str) -> Option<String> + '_ {
    move |key| env(key).filter(|v| !v.is_empty())
}

/// `name` in folder `dir`.
fn in_dir(dir: &str, name: &str) -> String {
    format!("{}/{name}", dir.trim_end_matches('/'))
}

/// PATH's folders (absolute ones only: a relative entry depends on the
/// folder the app started in).
pub fn path_entries(env: &dyn Fn(&str) -> Option<String>) -> Vec<String> {
    env("PATH")
        .unwrap_or_default()
        .split(':')
        .map(str::trim)
        .filter(|entry| entry.starts_with('/'))
        .map(String::from)
        .collect()
}

/// Where programs are looked for: PATH (an app started from the desktop
/// may have a shorter one than a terminal), then the usual system folders
/// and per-user install locations often missing from it (Claude Code's and
/// pipx's ~/.local/bin, cargo's, bun's, opencode's, Homebrew on Linux,
/// Nix). Each folder once, in that order.
pub fn search_dirs(env: &dyn Fn(&str) -> Option<String>) -> Vec<String> {
    let var = set(env);
    let mut dirs = path_entries(env);
    for dir in ["/usr/local/bin", "/usr/bin", "/bin", "/home/linuxbrew/.linuxbrew/bin", "/run/current-system/sw/bin", "/snap/bin"] {
        dirs.push(dir.to_string());
    }
    if let Some(home) = var("HOME") {
        for sub in [".local/bin", ".cargo/bin", ".bun/bin", ".opencode/bin", ".linuxbrew/bin", ".nix-profile/bin"] {
            dirs.push(in_dir(&home, sub));
        }
    }
    let mut seen: Vec<String> = Vec::new();
    dirs.retain(|dir| {
        let key = dir.trim_end_matches('/').to_string();
        if seen.contains(&key) {
            false
        } else {
            seen.push(key);
            true
        }
    });
    dirs
}

/// Every shell in menu order, each with where it was found. `env` reads
/// an environment variable; `is_file` checks for an executable file.
pub fn resolve(env: &dyn Fn(&str) -> Option<String>, is_file: &dyn Fn(&str) -> bool) -> Vec<ShellChoice> {
    let dirs = search_dirs(env);
    CATALOG
        .iter()
        .enumerate()
        .map(|(index, (name, title, program))| ShellChoice {
            name: name.to_string(),
            title: title.to_string(),
            hotkey: (index + 1).to_string(),
            executable: dirs.iter().map(|dir| in_dir(dir, program)).find(|path| is_file(path)),
        })
        .collect()
}

/// Variables an AppImage's runtime adds for the app itself (its mount
/// point, its own libraries and data) that must not reach the user's
/// shells or the programs they start.
const APPIMAGE_ONLY: [&str; 5] = ["APPDIR", "APPIMAGE", "ARGV0", "OWD", "APPIMAGE_SILENT_INSTALL"];

/// The environment for a shell (or the helper), without what ghostgrid's
/// own packaging added: running as an AppImage, every list entry inside the
/// image's mount (`$APPDIR`, in LD_LIBRARY_PATH, XDG_DATA_DIRS,
/// GSETTINGS_SCHEMA_DIR, PATH and the like) is dropped, and a variable left
/// empty by that goes. Outside an AppImage nothing changes.
pub fn clean_environment(mut env: BTreeMap<String, String>) -> BTreeMap<String, String> {
    let Some(appdir) = env.get("APPDIR").filter(|d| d.len() > 1).map(|d| d.trim_end_matches('/').to_string()) else {
        return env;
    };
    let inside = |entry: &str| entry == appdir || entry.starts_with(&format!("{appdir}/"));
    for key in APPIMAGE_ONLY {
        env.remove(key);
    }
    env.retain(|_, value| {
        if !value.contains(&appdir) {
            return true;
        }
        let kept: Vec<&str> = value.split(':').filter(|entry| !inside(entry)).collect();
        *value = kept.join(":");
        !value.is_empty()
    });
    env
}

/// How sessiond starts `shell` for pane `id` in `cwd`: ghostgrid's
/// environment on top of `base_env`, a login shell, and with integration
/// zsh and bash through ghostgrid's hooks (prompt marks, folder and
/// command-line reports). None when the shell is not installed.
pub fn launch(
    id: &str,
    shell: &ShellChoice,
    base_env: &BTreeMap<String, String>,
    resources: &LaunchResources,
    cwd: Option<&str>,
) -> Option<SessionLaunch> {
    let executable = shell.executable.clone()?;
    let mut env = clean_environment(base_env.clone());
    for (key, value) in [
        ("TERM", "xterm-256color"),
        ("COLORTERM", "truecolor"),
        ("TERM_PROGRAM", "ghostgrid"),
        ("TERM_PROGRAM_VERSION", env!("CARGO_PKG_VERSION")),
        ("GHOSTGRID", "1"),
        ("GHOSTGRID_SHELL", shell.name.as_str()),
        ("GHOSTGRID_SESSION", id),
    ] {
        env.insert(key.to_string(), value.to_string());
    }
    // A terminal that started ghostgrid leaves its own marks behind.
    for key in ["VTE_VERSION", "WINDOWID", "KITTY_WINDOW_ID", "ALACRITTY_WINDOW_ID", "GHOSTTY_RESOURCES_DIR", "TERMINFO"] {
        env.remove(key);
    }

    let hooks = resources.hooks_dir.trim_end_matches('/');
    let integration = resources.integration;
    let exe = executable.clone();
    let arguments: Vec<String> = match shell.name.as_str() {
        "zsh" => {
            if integration {
                // The hook's .zshenv puts the user's ZDOTDIR back first.
                match env.get("ZDOTDIR").cloned() {
                    Some(dir) => env.insert("GHOSTGRID_ZDOTDIR".into(), dir),
                    None => env.remove("GHOSTGRID_ZDOTDIR"),
                };
                env.insert("ZDOTDIR".into(), format!("{hooks}/zsh"));
            }
            vec![exe, "-l".into()]
        }
        "bash" => {
            if integration {
                // The rcfile loads the login files itself, then the marks.
                vec![exe, "--rcfile".into(), format!("{hooks}/bash/ghostgrid.bash"), "-i".into()]
            } else {
                vec![exe, "--login".into(), "-i".into()]
            }
        }
        // fish (3.6+ / 4) and nushell emit their own OSC 133 and OSC 7.
        _ => vec![exe, "-l".into()],
    };

    Some(SessionLaunch {
        id: id.to_string(),
        executable,
        arguments,
        environment: env,
        working_directory: cwd.filter(|c| c.starts_with('/')).map(String::from),
        columns: 80,
        rows: 24,
    })
}
