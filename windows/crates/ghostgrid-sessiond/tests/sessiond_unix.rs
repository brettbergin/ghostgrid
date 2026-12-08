//! End to end against the built ghostgrid-sessiond on Linux (the Unix
//! socket counterpart of tests/sessiond.rs): a shell keeps running when its
//! pane disconnects, a reattach replays its output and takes input again,
//! terminating it ends it, only one helper serves a socket, and the socket
//! is private to the user.
//!
//! Every test starts its own helper on its own socket and kills it (and the
//! shells under it) when done. The shell is /bin/sh.
#![cfg(unix)]

use std::collections::BTreeMap;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use ghostgrid_core::protocol::{FrameDecoder, SessionLaunch, SessionMessage, PROTOCOL_VERSION};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::UnixStream;

const HELPER: &str = env!("CARGO_BIN_EXE_ghostgrid-sessiond");
const TIMEOUT: Duration = Duration::from_secs(15);

struct Helper {
    child: Option<Child>,
    socket: String,
    dir: PathBuf,
}

fn unique_dir() -> PathBuf {
    static COUNTER: AtomicU32 = AtomicU32::new(0);
    std::env::temp_dir().join(format!("gg-sd-{}-{}", std::process::id(), COUNTER.fetch_add(1, Ordering::SeqCst)))
}

impl Helper {
    async fn start() -> Helper {
        let dir = unique_dir();
        let socket = dir.join("s.sock").display().to_string();
        let child = spawn(&socket, &dir);
        let helper = Helper { child: Some(child), socket, dir };
        let deadline = Instant::now() + TIMEOUT;
        while UnixStream::connect(&helper.socket).await.is_err() {
            assert!(Instant::now() < deadline, "the helper never listened");
            tokio::time::sleep(Duration::from_millis(30)).await;
        }
        helper
    }
}

fn spawn(socket: &str, dir: &Path) -> Child {
    Command::new(HELPER)
        .args(["--pipe", socket, "--log"])
        .arg(dir.join("log.txt"))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .expect("start ghostgrid-sessiond")
}

impl Drop for Helper {
    fn drop(&mut self) {
        if let Some(mut child) = self.child.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

struct Client {
    stream: UnixStream,
    decoder: FrameDecoder,
    pending: Vec<SessionMessage>,
}

impl Client {
    async fn connect(socket: &str) -> Client {
        let stream = ghostgrid_sessiond::unix::connect(socket, TIMEOUT).await.expect("connect");
        let mut client = Client { stream, decoder: FrameDecoder::new(), pending: Vec::new() };
        client.send(SessionMessage::Hello { version: PROTOCOL_VERSION }).await;
        assert_eq!(client.next().await, SessionMessage::Welcome { version: PROTOCOL_VERSION });
        client
    }

    async fn send(&mut self, message: SessionMessage) {
        self.stream.write_all(&message.encode()).await.expect("write");
    }

    async fn next(&mut self) -> SessionMessage {
        let mut buffer = vec![0u8; 65536];
        loop {
            if !self.pending.is_empty() {
                return self.pending.remove(0);
            }
            let n = tokio::time::timeout(TIMEOUT, self.stream.read(&mut buffer)).await.expect("timed out").expect("read");
            assert!(n > 0, "the helper closed the connection");
            self.pending.extend(self.decoder.push(&buffer[..n]));
        }
    }

    /// Reads until the shell's output (or a replay) contains `needle`.
    async fn wait_for(&mut self, needle: &str) -> String {
        let mut seen = String::new();
        let deadline = Instant::now() + TIMEOUT;
        while Instant::now() < deadline {
            match self.next().await {
                SessionMessage::Output(data) => seen.push_str(&String::from_utf8_lossy(&data)),
                SessionMessage::Attached { replay, .. } => seen.push_str(&String::from_utf8_lossy(&replay)),
                _ => {}
            }
            if seen.contains(needle) {
                return seen;
            }
        }
        panic!("never saw {needle:?} in {seen:?}");
    }
}

fn launch(id: &str) -> SessionLaunch {
    let mut environment = BTreeMap::new();
    environment.insert("PATH".to_string(), "/usr/bin:/bin".to_string());
    environment.insert("PS1".to_string(), "$ ".to_string());
    SessionLaunch {
        id: id.into(),
        executable: "/bin/sh".into(),
        arguments: vec!["/bin/sh".into()],
        environment,
        working_directory: Some("/".into()),
        columns: 80,
        rows: 24,
    }
}

#[tokio::test]
async fn a_shell_outlives_its_pane_and_replays_on_reattach() {
    let helper = Helper::start().await;
    let mut pane = Client::connect(&helper.socket).await;
    pane.send(SessionMessage::Create(launch("one"))).await;
    pane.send(SessionMessage::Input(b"echo gg-$((40+2))\n".to_vec())).await;
    pane.wait_for("gg-42").await;
    drop(pane);

    let mut again = Client::connect(&helper.socket).await;
    again.send(SessionMessage::Attach { id: "one".into() }).await;
    again.wait_for("gg-42").await;
    again.send(SessionMessage::Input(b"echo back-$((1+1))\n".to_vec())).await;
    again.wait_for("back-2").await;

    again.send(SessionMessage::Terminate).await;
    let deadline = Instant::now() + TIMEOUT;
    loop {
        if let SessionMessage::Exited { .. } = again.next().await {
            break;
        }
        assert!(Instant::now() < deadline);
    }
    let mut late = Client::connect(&helper.socket).await;
    late.send(SessionMessage::Attach { id: "one".into() }).await;
    assert_eq!(late.next().await, SessionMessage::Failure("no such session".into()));
}

#[tokio::test]
async fn backspace_erases_a_whole_utf8_character() {
    let helper = Helper::start().await;
    let mut pane = Client::connect(&helper.socket).await;
    pane.send(SessionMessage::Create(launch("utf8"))).await;
    // "é" is two bytes; one backspace must take both (IUTF8), leaving "x".
    pane.send(SessionMessage::Input("echo [xé\u{7f}]\n".as_bytes().to_vec())).await;
    pane.wait_for("[x]").await;
}

#[tokio::test]
async fn only_one_helper_serves_a_socket_and_it_is_private() {
    let mut helper = Helper::start().await;
    let mode = std::fs::metadata(&helper.socket).unwrap().permissions().mode() & 0o777;
    assert_eq!(mode, 0o600);
    let dir_mode = std::fs::metadata(&helper.dir).unwrap().permissions().mode() & 0o777;
    assert_eq!(dir_mode, 0o700);

    let mut second = spawn(&helper.socket, &helper.dir);
    let status = tokio::task::spawn_blocking(move || second.wait()).await.unwrap().unwrap();
    assert!(status.success(), "a second helper steps aside quietly");
    // The first still answers.
    Client::connect(&helper.socket).await;

    // A socket left behind by a helper that is gone is taken over.
    let mut first = helper.child.take().unwrap();
    first.kill().unwrap();
    first.wait().unwrap();
    assert!(std::path::Path::new(&helper.socket).exists());
    helper.child = Some(spawn(&helper.socket, &helper.dir));
    let deadline = Instant::now() + TIMEOUT;
    while UnixStream::connect(&helper.socket).await.is_err() {
        assert!(Instant::now() < deadline, "the new helper never listened");
        tokio::time::sleep(Duration::from_millis(30)).await;
    }
    Client::connect(&helper.socket).await;
}
