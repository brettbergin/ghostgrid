//! In-app updates (Tauri's updater, the Windows and Linux counterpart of
//! Sparkle): checks the latest GitHub release's `latest-windows.json` or
//! `latest-linux.json` once a day and from the menu, and installs a signed
//! update, relaunching after.
//!
//! An installed ghostgrid only takes updates signed with the key whose
//! public half is built in (GHOSTGRID_UPDATER_PUBKEY at build time; see
//! README, "Windows releases", and docs/linux.md). A build without it never
//! checks.
//!
//! On Linux an update replaces the package the app came in: the AppImage
//! file itself, or the .deb / .rpm (installed through pkexec, which asks
//! for the user's password). A build that is not one of those (cargo, a
//! distribution's own package) never checks: it would not know what to
//! replace. Neither does a .deb installed from ghostgrid's apt repository:
//! apt updates it with the rest of the system, and two updaters replacing
//! the same package would fight.

use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager, Runtime};

const PUBKEY: Option<&str> = option_env!("GHOSTGRID_UPDATER_PUBKEY");
#[cfg(windows)]
const ENDPOINT: &str = "https://github.com/brettbergin/ghostgrid/releases/latest/download/latest-windows.json";
#[cfg(not(windows))]
const ENDPOINT: &str = "https://github.com/brettbergin/ghostgrid/releases/latest/download/latest-linux.json";
const DAY: f64 = 86_400.0;
/// How often the footer's "new version" note looks again (quietly).
const FOOTER_PROBE: f64 = 6.0 * 3600.0;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateInfo {
    pub version: String,
    pub notes: Option<String>,
}

pub fn configured() -> bool {
    PUBKEY.is_some_and(|k| !k.trim().is_empty()) && packaged() && !via_apt()
}

/// ghostgrid's apt repository, as its install instructions add it.
#[cfg(not(windows))]
const APT_REPO: &str = "brettbergin.github.io/ghostgrid/apt";

/// Whether this is a .deb and the system has ghostgrid's apt repository in
/// its sources, so apt (not the app) updates it.
#[cfg(windows)]
pub fn via_apt() -> bool {
    false
}

#[cfg(not(windows))]
pub fn via_apt() -> bool {
    matches!(tauri::utils::platform::bundle_type(), Some(tauri::utils::config::BundleType::Deb))
        && apt_sources_name_repo(std::path::Path::new("/etc/apt"))
}

/// Whether sources.list or a file in sources.list.d under `etc_apt` names
/// ghostgrid's apt repository on a line that is not commented out.
#[cfg(not(windows))]
fn apt_sources_name_repo(etc_apt: &std::path::Path) -> bool {
    let mut files = vec![etc_apt.join("sources.list")];
    if let Ok(dir) = std::fs::read_dir(etc_apt.join("sources.list.d")) {
        files.extend(dir.flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "list" || x == "sources")));
    }
    files.iter().filter_map(|f| std::fs::read_to_string(f).ok()).any(|text| {
        text.lines().any(|line| {
            let line = line.trim_start();
            !line.starts_with('#') && line.contains(APT_REPO)
        })
    })
}

/// Whether this build came in a package the updater can replace (Linux:
/// AppImage, .deb or .rpm, as `tauri build` marks them).
#[cfg(windows)]
fn packaged() -> bool {
    true
}

#[cfg(not(windows))]
fn packaged() -> bool {
    tauri::utils::platform::bundle_type().is_some()
}

pub fn plugin<R: Runtime>(builder: tauri::Builder<R>) -> tauri::Builder<R> {
    match PUBKEY {
        Some(key) if configured() => builder.plugin(tauri_plugin_updater::Builder::new().pubkey(key).build()),
        _ => builder,
    }
}

async fn find(handle: &AppHandle) -> Result<Option<tauri_plugin_updater::Update>, String> {
    use tauri_plugin_updater::UpdaterExt;
    let url = ENDPOINT.parse().map_err(|e: url::ParseError| e.to_string())?;
    let updater = handle.updater_builder().endpoints(vec![url]).map_err(|e| e.to_string())?.build().map_err(|e| e.to_string())?;
    updater.check().await.map_err(|e| e.to_string())
}

pub async fn check(handle: &AppHandle) -> Result<Option<UpdateInfo>, String> {
    if !configured() {
        return Err(if via_apt() {
            "this ghostgrid came from its apt repository, so apt updates it (sudo apt update && sudo apt upgrade)".into()
        } else if PUBKEY.is_some_and(|k| !k.trim().is_empty()) {
            "this ghostgrid was not installed from a release package (AppImage, .deb or .rpm), so it does not update itself".into()
        } else {
            "this build of ghostgrid has no update key, so it does not update itself".into()
        });
    }
    let update = find(handle).await?;
    let info = update.map(|u| UpdateInfo { version: u.version.clone(), notes: u.body.clone() });
    // The footer shows it until a check finds none.
    *handle.state::<crate::App>().available_update.lock().unwrap() = info.as_ref().map(|u| u.version.clone());
    Ok(info)
}

pub async fn install(handle: &AppHandle) -> Result<(), String> {
    let update = find(handle).await?.ok_or("ghostgrid is up to date")?;
    update.download_and_install(|_, _| {}, || {}).await.map_err(|e| e.to_string())?;
    handle.restart();
}

/// The daily check: on launch when the last one was a day ago or more,
/// telling every window when there is an update. In between, a quiet look
/// on launch and every six hours keeps the footer's note current (no
/// banner; the daily check still offers the update).
pub fn schedule(handle: &AppHandle) {
    if !configured() {
        return;
    }
    let handle = handle.clone();
    tauri::async_runtime::spawn(async move {
        let mut last_probe: Option<f64> = None;
        loop {
            let app = handle.state::<crate::App>();
            let mut settings = app.store.settings();
            let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0);
            if settings.check_for_updates && settings.last_update_check.is_none_or(|last| now - last >= DAY) {
                settings.last_update_check = Some(now);
                app.store.set_settings(settings);
                last_probe = Some(now);
                if let Ok(Some(update)) = check(&handle).await {
                    let _ = handle.emit("update-available", update);
                }
            } else if settings.check_for_updates && last_probe.is_none_or(|last| now - last >= FOOTER_PROBE) {
                last_probe = Some(now);
                let _ = check(&handle).await;
            }
            tokio::time::sleep(std::time::Duration::from_secs(3600)).await;
        }
    });
}

#[cfg(all(test, not(windows)))]
mod tests {
    use super::*;

    #[test]
    fn finds_the_apt_repo_in_sources() {
        let dir = std::env::temp_dir().join(format!("gg-apt-{}", std::process::id()));
        let d = dir.join("sources.list.d");
        std::fs::create_dir_all(&d).unwrap();
        assert!(!apt_sources_name_repo(&dir));
        std::fs::write(d.join("ghostgrid.list"), "# deb [signed-by=/etc/apt/keyrings/ghostgrid.gpg] https://brettbergin.github.io/ghostgrid/apt stable main\n").unwrap();
        assert!(!apt_sources_name_repo(&dir), "a commented-out line does not count");
        std::fs::write(d.join("ghostgrid.sources"), "Types: deb\nURIs: https://brettbergin.github.io/ghostgrid/apt\nSuites: stable\nComponents: main\n").unwrap();
        assert!(apt_sources_name_repo(&dir));
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
