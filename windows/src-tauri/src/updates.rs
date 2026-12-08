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
//! replace.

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
    PUBKEY.is_some_and(|k| !k.trim().is_empty()) && packaged()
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
        return Err(if PUBKEY.is_some_and(|k| !k.trim().is_empty()) {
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
