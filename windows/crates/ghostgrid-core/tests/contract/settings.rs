//! Contract for ghostgrid's own settings (SettingsModelTests and the macOS
//! app's defaults): every value has the macOS default, a stored value out
//! of range or of the wrong kind falls back, and unreadable settings mean
//! all defaults.

use ghostgrid_core::launcher;
use ghostgrid_core::settings::{clamped_gap, Settings};

#[test]
fn the_gap_clamps_into_range_with_a_default() {
    assert_eq!(clamped_gap(None), 8.0);
    assert_eq!(clamped_gap(Some(-5.0)), 0.0);
    assert_eq!(clamped_gap(Some(100.0)), 24.0);
    assert_eq!(clamped_gap(Some(12.0)), 12.0);
    assert_eq!(clamped_gap(Some(f64::NAN)), 8.0);
    assert_eq!(clamped_gap(Some(f64::INFINITY)), 8.0);
}

#[test]
fn defaults_match_the_mac_app() {
    let s = Settings::default();
    assert!(s.new_pane_uses_last_shell);
    assert!(s.offer_apps_after_shell);
    assert_eq!(s.last_shell, None);
    assert_eq!(s.pane_gap, 8.0);
    assert_eq!(s.animation_style, "springy");
    assert!(s.show_pane_headers);
    assert_eq!(s.default_layout, "grid");
    assert_eq!(s.launcher_entries, launcher::defaults());
    assert!(s.show_activity_badges);
    assert!(s.keep_shells_running);
    assert!(!s.llm_enabled);
    assert!(s.explain_failures);
    assert!(s.explain_selection);
    assert!(s.attention_grid);
    assert_eq!(s.model_endpoint, "http://localhost:1234/v1");
    assert_eq!(s.model_name, "");
    assert!(s.check_for_updates);
    assert_eq!(s.last_update_check, None);
}

#[test]
fn unreadable_settings_are_all_defaults() {
    assert_eq!(Settings::load(""), Settings::default());
    assert_eq!(Settings::load("nope"), Settings::default());
    assert_eq!(Settings::load("[1,2]"), Settings::default());
}

#[test]
fn stored_values_are_normalized() {
    let s = Settings::load(
        r#"{"paneGap": 100, "animationStyle": "bouncy", "defaultLayout": "spiral", "lastShell": "wsl"}"#,
    );
    assert_eq!(s.pane_gap, 24.0);
    assert_eq!(
        s.animation_style, "springy",
        "defaults to springy for unknown values"
    );
    assert_eq!(s.default_layout, "grid");
    assert_eq!(s.last_shell.as_deref(), Some("wsl"));
    assert!(s.show_pane_headers, "what is not stored keeps its default");
    let kept = Settings::load(r#"{"animationStyle": "off", "defaultLayout": "mainStack"}"#);
    assert_eq!(kept.animation_style, "off");
    assert_eq!(kept.default_layout, "mainStack");
    assert_eq!(
        Settings::load(r#"{"animationStyle": "smooth", "defaultLayout": "columns"}"#)
            .default_layout,
        "columns"
    );
}

#[test]
fn a_value_of_the_wrong_kind_falls_back_alone() {
    let s = Settings::load(
        r#"{"paneGap": "wide", "showPaneHeaders": false, "launcherEntries": 7, "lastUpdateCheck": 1700000000.5}"#,
    );
    assert_eq!(s.pane_gap, 8.0);
    assert!(!s.show_pane_headers);
    assert_eq!(s.launcher_entries, launcher::defaults());
    assert_eq!(s.last_update_check, Some(1700000000.5));
}

#[test]
fn an_emptied_launcher_stays_empty() {
    assert!(Settings::load(r#"{"launcherEntries": []}"#)
        .launcher_entries
        .is_empty());
}

#[test]
fn settings_round_trip_in_camel_case() {
    let s = Settings {
        last_shell: Some("pwsh".into()),
        pane_gap: 4.0,
        model_name: "qwen".into(),
        last_update_check: Some(12.5),
        ..Default::default()
    };
    let json = s.to_json();
    assert_eq!(Settings::load(&json), s);
    let value: serde_json::Value = serde_json::from_str(&json).unwrap();
    for key in [
        "newPaneUsesLastShell",
        "offerAppsAfterShell",
        "lastShell",
        "paneGap",
        "animationStyle",
        "showPaneHeaders",
        "defaultLayout",
        "launcherEntries",
        "showActivityBadges",
        "keepShellsRunning",
        "llmEnabled",
        "explainFailures",
        "explainSelection",
        "attentionGrid",
        "modelEndpoint",
        "modelName",
        "checkForUpdates",
        "lastUpdateCheck",
        "settingsVersion",
    ] {
        assert!(value.get(key).is_some(), "{key}");
    }
}

#[test]
fn settings_deserialize_with_serde_defaults() {
    let s: Settings = serde_json::from_str(r#"{"modelName":"m"}"#).unwrap();
    assert_eq!(s.model_name, "m");
    assert_eq!(s.pane_gap, 8.0);
    assert!(s.keep_shells_running);
}

#[test]
fn the_accent_color_defaults_to_catppuccin_blue_and_round_trips() {
    // Settings > Accent color: stored by id; the front end resolves ids it
    // does not know to the default, so any stored string is kept.
    assert_eq!(Settings::default().accent_color, "catppuccin-blue");
    assert_eq!(Settings::load("{}").accent_color, "catppuccin-blue");
    let picked = Settings::load(r#"{"accentColor": "dracula-purple"}"#);
    assert_eq!(picked.accent_color, "dracula-purple");
    assert!(picked.to_json().contains(r#""accentColor": "dracula-purple""#) || picked.to_json().contains(r#""accentColor":"dracula-purple""#));
    assert_eq!(Settings::load(r#"{"accentColor": 7}"#).accent_color, "catppuccin-blue");
    assert_eq!(Settings::load(r#"{"accentColor": ""}"#).accent_color, "catppuccin-blue");
}

#[test]
fn llm_integration_is_off_by_default_and_once_for_old_files() {
    // A file from before settingsVersion 2 held explainFailures: true
    // whether or not it was chosen: the model stays off.
    let old = Settings::load(r#"{"explainFailures":true,"paneGap":4}"#);
    assert!(!old.llm_enabled);
    assert!(old.explain_failures, "the sub-toggle is ready for when it is on");
    assert_eq!(old.pane_gap, 4.0);
    assert_eq!(old.settings_version, ghostgrid_core::settings::SETTINGS_VERSION);
    // Turned on again, it stays on through a save and a load.
    let on = Settings { llm_enabled: true, ..old };
    assert!(Settings::load(&on.to_json()).llm_enabled);
    // Missing: off.
    assert!(!Settings::load("{}").llm_enabled);
    let s: Settings = serde_json::from_str("{}").unwrap();
    assert!(!s.llm_enabled);
}

#[test]
fn explain_failures_from_version_2_becomes_the_llm_switch() {
    // Version 2's explainFailures was the only model switch: on, it turns
    // LLM integration on with every feature; off, LLM integration is off.
    let chosen = Settings::load(r#"{"explainFailures":true,"settingsVersion":2}"#);
    assert!(chosen.llm_enabled && chosen.explain_failures && chosen.explain_selection);
    let off = Settings::load(r#"{"explainFailures":false,"settingsVersion":2}"#);
    assert!(!off.llm_enabled);
    assert!(off.explain_failures);
    // Once llmEnabled is stored, the sub-toggles are read as they are.
    let sub = Settings::load(
        r#"{"llmEnabled":true,"explainFailures":false,"explainSelection":false,"settingsVersion":3}"#,
    );
    assert!(sub.llm_enabled && !sub.explain_failures && !sub.explain_selection);
    assert!(!Settings::load(&sub.to_json()).explain_failures);
}
