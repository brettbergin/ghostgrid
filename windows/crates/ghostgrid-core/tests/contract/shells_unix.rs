//! Contract for the shells a Linux pane can start (ShellCatalogTests and
//! ShellLaunchTests adapted to Linux): where each is looked for, the menu,
//! how each is launched, and what of an AppImage's environment the shells
//! never see.

use ghostgrid_core::shells::unix;
use ghostgrid_core::shells::{LaunchResources, ShellChoice};
use std::collections::{BTreeMap, HashMap, HashSet};

fn env_of(pairs: &[(&str, &str)]) -> HashMap<String, String> {
    pairs.iter().map(|(k, v)| (k.to_string(), v.to_string())).collect()
}

fn resolve(env: &HashMap<String, String>, installed: &[&str]) -> Vec<ShellChoice> {
    let installed: HashSet<String> = installed.iter().map(|s| s.to_string()).collect();
    unix::resolve(&|key| env.get(key).cloned(), &|path| installed.contains(path))
}

fn standard() -> HashMap<String, String> {
    env_of(&[("PATH", "/opt/tools/bin:relative:/usr/bin"), ("HOME", "/home/me")])
}

fn exe(choices: &[ShellChoice], name: &str) -> Option<String> {
    choices.iter().find(|c| c.name == name).and_then(|c| c.executable.clone())
}

#[test]
fn menu_order_and_hotkeys() {
    let choices = resolve(&standard(), &[]);
    let names: Vec<&str> = choices.iter().map(|c| c.name.as_str()).collect();
    assert_eq!(names, ["zsh", "nushell", "bash", "fish"]);
    let keys: Vec<&str> = choices.iter().map(|c| c.hotkey.as_str()).collect();
    assert_eq!(keys, ["1", "2", "3", "4"]);
    assert!(choices.iter().all(|c| !c.is_installed()));
}

#[test]
fn path_wins_then_system_then_per_user_folders() {
    let env = standard();
    let choices = resolve(&env, &["/opt/tools/bin/zsh", "/bin/zsh", "/bin/bash", "/home/me/.cargo/bin/nu"]);
    assert_eq!(exe(&choices, "zsh").as_deref(), Some("/opt/tools/bin/zsh"));
    assert_eq!(exe(&choices, "bash").as_deref(), Some("/bin/bash"));
    assert_eq!(exe(&choices, "nushell").as_deref(), Some("/home/me/.cargo/bin/nu"));
    assert_eq!(exe(&choices, "fish"), None);
}

#[test]
fn search_dirs_skip_relative_entries_and_repeat_none() {
    let env = env_of(&[("PATH", "/usr/bin:/usr/bin/:.:/home/me/.local/bin"), ("HOME", "/home/me")]);
    let dirs = unix::search_dirs(&|k| env.get(k).cloned());
    assert_eq!(dirs[0], "/usr/bin");
    assert_eq!(dirs[1], "/home/me/.local/bin");
    assert!(!dirs.iter().any(|d| d == "."));
    assert_eq!(dirs.iter().filter(|d| d.trim_end_matches('/') == "/usr/bin").count(), 1);
    assert!(dirs.contains(&"/home/me/.cargo/bin".to_string()));
}

fn choice(name: &str, path: &str) -> ShellChoice {
    ShellChoice { name: name.into(), title: name.into(), hotkey: "1".into(), executable: Some(path.into()) }
}

fn resources(integration: bool) -> LaunchResources {
    LaunchResources { hooks_dir: "/home/me/.local/share/ghostgrid/hooks/".into(), integration }
}

fn base() -> BTreeMap<String, String> {
    [("PATH", "/usr/bin"), ("HOME", "/home/me"), ("TERM", "xterm-kitty"), ("VTE_VERSION", "7600")]
        .into_iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect()
}

#[test]
fn every_shell_gets_ghostgrids_environment() {
    let launch = unix::launch("abc", &choice("fish", "/usr/bin/fish"), &base(), &resources(true), Some("/tmp")).unwrap();
    let env = &launch.environment;
    assert_eq!(env["TERM"], "xterm-256color");
    assert_eq!(env["COLORTERM"], "truecolor");
    assert_eq!(env["TERM_PROGRAM"], "ghostgrid");
    assert_eq!(env["GHOSTGRID"], "1");
    assert_eq!(env["GHOSTGRID_SHELL"], "fish");
    assert_eq!(env["GHOSTGRID_SESSION"], "abc");
    assert_eq!(env["PATH"], "/usr/bin");
    assert!(!env.contains_key("VTE_VERSION"));
    assert_eq!(launch.arguments, ["/usr/bin/fish", "-l"]);
    assert_eq!(launch.working_directory.as_deref(), Some("/tmp"));
}

#[test]
fn zsh_starts_through_the_hooks_and_keeps_the_users_zdotdir() {
    let mut env = base();
    env.insert("ZDOTDIR".into(), "/home/me/.config/zsh".into());
    let launch = unix::launch("z", &choice("zsh", "/usr/bin/zsh"), &env, &resources(true), None).unwrap();
    assert_eq!(launch.arguments, ["/usr/bin/zsh", "-l"]);
    assert_eq!(launch.environment["ZDOTDIR"], "/home/me/.local/share/ghostgrid/hooks/zsh");
    assert_eq!(launch.environment["GHOSTGRID_ZDOTDIR"], "/home/me/.config/zsh");
    assert_eq!(launch.working_directory, None);

    let plain = unix::launch("z", &choice("zsh", "/usr/bin/zsh"), &base(), &resources(false), None).unwrap();
    assert!(!plain.environment.contains_key("ZDOTDIR"));
    assert!(!plain.environment.contains_key("GHOSTGRID_ZDOTDIR"));
}

#[test]
fn bash_starts_with_the_hook_rcfile_or_as_a_login_shell() {
    let launch = unix::launch("b", &choice("bash", "/bin/bash"), &base(), &resources(true), Some("relative")).unwrap();
    assert_eq!(launch.arguments, ["/bin/bash", "--rcfile", "/home/me/.local/share/ghostgrid/hooks/bash/ghostgrid.bash", "-i"]);
    assert_eq!(launch.working_directory, None, "only absolute folders");
    let plain = unix::launch("b", &choice("bash", "/bin/bash"), &base(), &resources(false), None).unwrap();
    assert_eq!(plain.arguments, ["/bin/bash", "--login", "-i"]);
}

#[test]
fn a_shell_that_is_not_installed_does_not_launch() {
    let missing = ShellChoice { name: "zsh".into(), title: "zsh".into(), hotkey: "1".into(), executable: None };
    assert!(unix::launch("x", &missing, &base(), &resources(true), None).is_none());
}

#[test]
fn an_appimages_own_environment_never_reaches_the_shells() {
    let env: BTreeMap<String, String> = [
        ("APPDIR", "/tmp/.mount_ghostXY"),
        ("APPIMAGE", "/home/me/Apps/ghostgrid.AppImage"),
        ("ARGV0", "ghostgrid"),
        ("OWD", "/home/me"),
        ("LD_LIBRARY_PATH", "/tmp/.mount_ghostXY/usr/lib:/opt/mine/lib"),
        ("GSETTINGS_SCHEMA_DIR", "/tmp/.mount_ghostXY/usr/share/glib-2.0/schemas"),
        ("PATH", "/tmp/.mount_ghostXY/usr/bin:/usr/bin"),
        ("XDG_DATA_DIRS", "/tmp/.mount_ghostXY/usr/share:/usr/share"),
        ("NOTE", "/tmp/.mount_ghostXYZ/not-inside"),
        ("HOME", "/home/me"),
    ]
    .into_iter()
    .map(|(k, v)| (k.to_string(), v.to_string()))
    .collect();
    let clean = unix::clean_environment(env);
    for gone in ["APPDIR", "APPIMAGE", "ARGV0", "OWD", "GSETTINGS_SCHEMA_DIR"] {
        assert!(!clean.contains_key(gone), "{gone} should be gone");
    }
    assert_eq!(clean["LD_LIBRARY_PATH"], "/opt/mine/lib");
    assert_eq!(clean["PATH"], "/usr/bin");
    assert_eq!(clean["XDG_DATA_DIRS"], "/usr/share");
    assert_eq!(clean["NOTE"], "/tmp/.mount_ghostXYZ/not-inside");
    assert_eq!(clean["HOME"], "/home/me");
}

#[test]
fn outside_an_appimage_the_environment_is_untouched() {
    let env = base();
    assert_eq!(unix::clean_environment(env.clone()), env);
}

#[test]
fn launcher_follows_the_hooked_shells() {
    assert_eq!(unix::LAUNCHER_SHELLS, ["zsh", "bash"]);
}

#[test]
fn the_app_launcher_finds_programs_in_linux_folders() {
    use ghostgrid_core::launcher;
    let env = env_of(&[("PATH", "/usr/bin"), ("HOME", "/home/me")]);
    let dirs = unix::search_dirs(&|k| env.get(k).cloned());
    let installed: HashSet<String> = ["/home/me/.local/bin/claude", "/usr/bin/btop"].iter().map(|s| s.to_string()).collect();
    let apps = launcher::resolve(&launcher::defaults(), &dirs, &[String::new()], &|p| installed.contains(p));
    let found = |name: &str| apps.iter().find(|a| a.name == name).and_then(|a| a.executable.clone());
    assert_eq!(found("claude").as_deref(), Some("/home/me/.local/bin/claude"));
    assert_eq!(found("btop").as_deref(), Some("/usr/bin/btop"));
    assert_eq!(found("lazygit"), None);
}
