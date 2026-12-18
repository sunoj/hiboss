// Wakes an idle terminal Codex session: starts a turn in its thread through the local Codex
// app-server daemon, which hosts every plain `codex` TUI. The Desktop app is not reachable.
// Exports probe and start_turn; deps: tokio process, tokio-tungstenite, serde_json.

use super::daemon_wake::Probe;
use futures_util::{SinkExt, StreamExt};
use serde_json::{Value, json};
use std::io;
use std::process::Stdio;
use std::time::Duration;
use tokio::process::{Child, ChildStdin, ChildStdout, Command};
use tokio_tungstenite::{WebSocketStream, client_async, tungstenite::Message};

type Pipe = tokio::io::Join<ChildStdout, ChildStdin>;

#[derive(Debug, PartialEq, Eq)]
enum Status {
    Idle,
    /// A turn is running: a new turn would steer it and cut its output off.
    Busy,
    /// No TUI holds the thread: the session ended, or it lives in the Desktop app.
    NotLoaded,
}

/// A probe runs inside every Codex Stop hook, so a proxy that never answers must not hold it.
const PROBE_TIMEOUT: Duration = Duration::from_secs(5);

/// Whether a TUI holds the thread in the daemon, so a wake can reach it.
pub(crate) async fn probe(thread_id: &str) -> Probe {
    let Ok(status) = tokio::time::timeout(PROBE_TIMEOUT, status(thread_id)).await else {
        return Probe::Unknown;
    };
    match status {
        Ok(Status::NotLoaded) => Probe::NotHosted,
        Ok(_) => Probe::Alive,
        // No `codex` binary, or no daemon behind the proxy.
        Err(err) if super::daemon_wake::is_gone(&err) => Probe::NotHosted,
        Err(_) => Probe::Unknown,
    }
}

/// Starts one turn carrying `text`, only while the thread is idle. A busy thread is refused
/// with ResourceBusy (a Claude socket write timeout is WouldBlock); a thread the daemon no
/// longer holds with NotFound.
pub(crate) async fn start_turn(thread_id: &str, text: &str) -> io::Result<()> {
    let mut server = Connection::open().await?;
    match read_status(&mut server, thread_id).await? {
        Status::Idle => {}
        Status::Busy => return Err(io::Error::new(io::ErrorKind::ResourceBusy, "Codex thread is busy")),
        Status::NotLoaded => return Err(not_loaded()),
    }
    let input = json!([{"type": "text", "text": text}]);
    server.call("turn/start", json!({"threadId": thread_id, "input": input})).await?;
    Ok(())
}

async fn status(thread_id: &str) -> io::Result<Status> {
    read_status(&mut Connection::open().await?, thread_id).await
}

async fn read_status(server: &mut Connection, thread_id: &str) -> io::Result<Status> {
    let result = server.call("thread/read", json!({"threadId": thread_id})).await?;
    Ok(parse_status(&result))
}

fn parse_status(result: &Value) -> Status {
    match result["thread"]["status"]["type"].as_str() {
        Some("idle") => Status::Idle,
        Some("notLoaded") => Status::NotLoaded,
        _ => Status::Busy,
    }
}

fn not_loaded() -> io::Error {
    io::Error::new(io::ErrorKind::NotFound, "Codex thread is no longer loaded")
}

/// One JSON-RPC session with the daemon, over `codex app-server proxy`, which finds the
/// daemon's socket and relays bytes. The transport is WebSocket; the proxy dies with this value.
struct Connection {
    _proxy: Child,
    socket: WebSocketStream<Pipe>,
    next_id: u64,
}

impl Connection {
    async fn open() -> io::Result<Self> {
        let mut proxy = Command::new("codex")
            .args(["app-server", "proxy"])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()?;
        let (Some(stdout), Some(stdin)) = (proxy.stdout.take(), proxy.stdin.take()) else {
            return Err(io::Error::other("Codex proxy has no pipes"));
        };
        // No daemon behind the proxy means no TUI is hosted there to wake.
        let (socket, _) = client_async("ws://localhost/", tokio::io::join(stdout, stdin))
            .await
            .map_err(|err| io::Error::new(io::ErrorKind::NotFound, format!("Codex app-server unreachable: {err}")))?;
        let mut server = Self { _proxy: proxy, socket, next_id: 0 };
        let client = json!({"name": "hiboss", "version": env!("CARGO_PKG_VERSION")});
        server.call("initialize", json!({"clientInfo": client})).await?;
        server.send(json!({"jsonrpc": "2.0", "method": "initialized"})).await?;
        Ok(server)
    }

    async fn send(&mut self, message: Value) -> io::Result<()> {
        self.socket.send(Message::Text(message.to_string().into())).await.map_err(io::Error::other)
    }

    /// Sends a request and returns its result, skipping notifications and server requests.
    async fn call(&mut self, method: &str, params: Value) -> io::Result<Value> {
        self.next_id += 1;
        let id = self.next_id;
        self.send(json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params})).await?;
        while let Some(frame) = self.socket.next().await {
            let text = match frame.map_err(io::Error::other)? {
                Message::Text(text) => text,
                Message::Ping(payload) => {
                    self.socket.send(Message::Pong(payload)).await.map_err(io::Error::other)?;
                    continue;
                }
                Message::Close(_) => break,
                _ => continue,
            };
            let message: Value = serde_json::from_str(&text)?;
            if message["id"] != id || message.get("method").is_some() {
                continue;
            }
            if let Some(error) = message.get("error") {
                return Err(io::Error::other(format!("Codex {method} failed: {error}")));
            }
            return Ok(message["result"].clone());
        }
        Err(io::Error::new(io::ErrorKind::UnexpectedEof, format!("Codex app-server closed during {method}")))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_an_idle_thread_may_take_a_turn() {
        let status = |kind: &str| parse_status(&json!({"thread": {"status": {"type": kind}}}));
        assert_eq!(status("idle"), Status::Idle);
        assert_eq!(status("notLoaded"), Status::NotLoaded);
        assert_eq!(status("active"), Status::Busy);
        assert_eq!(status("systemError"), Status::Busy);
        assert_eq!(parse_status(&json!({})), Status::Busy);
    }
}
