//! The helper's Unix socket on Linux: where it lives, who may connect, and
//! connecting to it.
//!
//! The socket is `ghostgrid/sessiond-v<protocol>.sock` in the user's
//! runtime folder (`$XDG_RUNTIME_DIR`, which only the user can enter), or
//! in `/tmp/ghostgrid-<uid>` (made 0700 and checked to be the user's) when
//! there is none. The protocol version in the name keeps an update from
//! talking to an older helper. The socket itself is 0600, and the helper
//! also checks each client's user (SO_PEERCRED) and refuses any other.

use std::io;
use std::os::unix::fs::{DirBuilderExt, MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use tokio::net::{UnixListener, UnixStream};

use crate::PROTOCOL_VERSION;

/// The current user's id.
pub fn uid() -> u32 {
    // SAFETY: getuid cannot fail.
    unsafe { libc::getuid() }
}

/// The folder the socket lives in, for `runtime_dir` ($XDG_RUNTIME_DIR)
/// and user `uid`. Pure, for tests.
pub fn socket_dir(runtime_dir: Option<&str>, uid: u32) -> PathBuf {
    match runtime_dir.filter(|d| !d.is_empty() && Path::new(d).is_absolute()) {
        Some(dir) => Path::new(dir).join("ghostgrid"),
        None => PathBuf::from(format!("/tmp/ghostgrid-{uid}")),
    }
}

/// The helper's socket path for this user and protocol version.
pub fn socket_path() -> io::Result<String> {
    let runtime = std::env::var("XDG_RUNTIME_DIR").ok();
    let dir = socket_dir(runtime.as_deref(), uid());
    Ok(dir.join(format!("sessiond-v{PROTOCOL_VERSION}.sock")).display().to_string())
}

/// Makes the socket's folder (0700), and refuses one that another user
/// owns or that others may enter (someone could have made it first in
/// /tmp to listen in).
pub fn ensure_private_dir(dir: &Path) -> io::Result<()> {
    std::fs::DirBuilder::new().recursive(true).mode(0o700).create(dir)?;
    let meta = std::fs::symlink_metadata(dir)?;
    if !meta.is_dir() || meta.uid() != uid() {
        return Err(io::Error::new(io::ErrorKind::PermissionDenied, format!("{} is not this user's folder", dir.display())));
    }
    if meta.mode() & 0o077 != 0 {
        std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700))?;
    }
    Ok(())
}

/// Starts listening on `path`. Fails with `AddrInUse` when a helper is
/// already serving it; a socket file left by one that is gone is removed
/// first.
pub async fn bind(path: &str) -> io::Result<UnixListener> {
    let path = Path::new(path);
    if let Some(dir) = path.parent() {
        ensure_private_dir(dir)?;
    }
    if path.exists() {
        if UnixStream::connect(path).await.is_ok() {
            return Err(io::Error::new(io::ErrorKind::AddrInUse, "another helper is serving this socket"));
        }
        std::fs::remove_file(path)?;
    }
    let listener = UnixListener::bind(path)?;
    std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600))?;
    Ok(listener)
}

/// Connects to the helper, retrying while it is starting (up to `timeout`).
pub async fn connect(path: &str, timeout: Duration) -> io::Result<UnixStream> {
    let deadline = Instant::now() + timeout;
    loop {
        match UnixStream::connect(path).await {
            Ok(stream) => return Ok(stream),
            // The helper is between bind and listen, or its backlog is full.
            Err(e) if e.kind() == io::ErrorKind::WouldBlock && Instant::now() < deadline => {
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            Err(e) => return Err(e),
        }
    }
}

/// The user and process on the other end of a connection.
pub fn peer(stream: &UnixStream) -> Option<(u32, Option<u32>)> {
    let cred = stream.peer_cred().ok()?;
    Some((cred.uid(), cred.pid().and_then(|p| u32::try_from(p).ok())))
}

/// The executable of a running process, if it is still there and we may
/// ask.
pub fn process_path(pid: u32) -> Option<String> {
    std::fs::read_link(format!("/proc/{pid}/exe")).ok().map(|p| p.display().to_string())
}

/// The parent of a process, from `/proc/<pid>/stat`, for the log.
pub fn parent_pid(pid: u32) -> Option<u32> {
    let stat = std::fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
    parse_parent(&stat)
}

/// The ppid field of a `/proc/<pid>/stat` line. The command name (field 2)
/// is in parentheses and may itself hold spaces and parentheses, so fields
/// are counted from the last `)`.
pub fn parse_parent(stat: &str) -> Option<u32> {
    let rest = &stat[stat.rfind(')')? + 1..];
    let mut fields = rest.split_whitespace();
    let _state = fields.next()?;
    fields.next()?.parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn puts_the_socket_in_the_runtime_folder() {
        assert_eq!(socket_dir(Some("/run/user/1000"), 1000), PathBuf::from("/run/user/1000/ghostgrid"));
        assert_eq!(socket_dir(None, 1000), PathBuf::from("/tmp/ghostgrid-1000"));
        assert_eq!(socket_dir(Some(""), 7), PathBuf::from("/tmp/ghostgrid-7"));
        assert_eq!(socket_dir(Some("relative"), 7), PathBuf::from("/tmp/ghostgrid-7"));
    }

    #[test]
    fn reads_the_parent_from_proc_stat() {
        assert_eq!(parse_parent("1234 (bash) S 99 1234 1234 0 -1"), Some(99));
        assert_eq!(parse_parent("1234 (we ird) (name)) R 4321 1 1"), Some(4321));
        assert_eq!(parse_parent("garbage"), None);
    }

    #[test]
    fn knows_its_own_parent() {
        let me = std::process::id();
        assert_eq!(parent_pid(me), Some(std::os::unix::process::parent_id()));
        assert!(process_path(me).is_some());
    }
}
