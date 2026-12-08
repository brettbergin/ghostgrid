//! Behavior contract for ghostgrid-core, ported from the macOS app's
//! Tests/GhostGridTests (adapted only where Windows differs), plus the
//! Windows-only behavior the port adds. One test binary, one module per
//! core module.

mod blocks;
mod config;
mod explain;
mod history;
mod hooks;
mod launcher;
mod links;
mod paneinfo;
mod protocol;
mod quit_sender;
mod session;
mod settings;
mod shells;
mod shells_unix;
mod support;
mod terminal;
