// Wakes an idle agent session when the boss writes to it: Claude Code through the messaging
// socket it exports to the session's hooks, terminal Codex through its app-server daemon.
// Sends fixed fields only, never a body.
// Exports Inbox, Probe, deliver, wake_notice, wake_for_unread_spool; deps: serde_json, sockets.

use crate::session;
use serde_json::Value;
use std::io;
use std::path::PathBuf;
use std::time::Duration;

const SOCKET_VAR: &str = "CLAUDE_CODE_MESSAGING_SOCKET";
const TOKEN_VAR: &str = "CLAUDE_CODE_MESSAGING_TOKEN";
const CODEX_THREAD_VAR: &str = "CODEX_THREAD_ID";
const PUSH_TIMEOUT: Duration = Duration::from_secs(3);
/// Starting the proxy and a JSON-RPC handshake takes longer than one socket write.
const CODEX_PUSH_TIMEOUT: Duration = Duration::from_secs(15);

/// Where this session's wake goes, as its runtime exported it. A token stays in memory.
#[derive(Clone)]
pub(crate) struct Inbox {
    target: Target,
}

#[derive(Clone)]
enum Target {
    Claude { socket: PathBuf, token: String },
    Codex { thread_id: String },
}

/// Whether the session is still there to be woken.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Probe {
    Alive,
    /// The Claude Code process exited.
    Gone,
    /// No Codex TUI holds the thread: a Desktop or exec session never had one, a TUI session ended.
    NotHosted,
    Unknown,
}

impl Inbox {
    /// Claude Code's socket wins: a Claude session started from a Codex shell inherits the thread id.
    pub fn from_env() -> Option<Self> {
        claude_from_env().or_else(codex_from_env).map(|target| Self { target })
    }

    /// The wake target of the current process's session, for comparing with a running daemon's.
    pub fn target_from_env() -> Option<String> {
        Self::from_env().map(|inbox| inbox.describe())
    }

    fn describe(&self) -> String {
        match &self.target {
            Target::Claude { socket, .. } => socket.to_string_lossy().into_owned(),
            Target::Codex { thread_id } => format!("codex-thread:{thread_id}"),
        }
    }

    #[cfg(test)]
    pub fn new(socket: PathBuf, token: &str) -> Self {
        Self { target: Target::Claude { socket, token: token.to_owned() } }
    }

    /// Whether a wake can reach the session now: a Claude socket always may, a Codex thread
    /// only while a TUI holds it in the app-server daemon.
    pub async fn reachable(&self) -> bool {
        matches!(self.target, Target::Claude { .. }) || self.probe().await == Probe::Alive
    }

    /// Tells a live session from one that ended, without waking it.
    pub async fn probe(&self) -> Probe {
        match &self.target {
            Target::Claude { socket, .. } => match std::os::unix::net::UnixStream::connect(socket) {
                Ok(_) => Probe::Alive,
                Err(err) if is_gone(&err) => Probe::Gone,
                Err(_) => Probe::Unknown,
            },
            Target::Codex { thread_id } => super::codex_wake::probe(thread_id).await,
        }
    }

    /// Delivers one user turn to the session, bounded so a stuck target never holds the daemon.
    pub async fn push(&self, text: String) -> io::Result<()> {
        match &self.target {
            Target::Claude { socket, token } => {
                let (socket, token) = (socket.clone(), token.clone());
                let write = tokio::task::spawn_blocking(move || write_notice(&socket, &token, &text));
                match tokio::time::timeout(PUSH_TIMEOUT, write).await {
                    Ok(Ok(result)) => result,
                    Ok(Err(join)) => Err(io::Error::other(join)),
                    Err(_) => Err(timed_out()),
                }
            }
            Target::Codex { thread_id } => {
                let start = super::codex_wake::start_turn(thread_id, &text);
                tokio::time::timeout(CODEX_PUSH_TIMEOUT, start).await.unwrap_or_else(|_| Err(timed_out()))
            }
        }
    }
}

fn claude_from_env() -> Option<Target> {
    let socket = std::env::var_os(SOCKET_VAR).filter(|value| !value.is_empty())?;
    let token = std::env::var(TOKEN_VAR).ok().filter(|value| !value.is_empty())?;
    Some(Target::Claude { socket: PathBuf::from(socket), token })
}

/// A Claude Code session started from a Codex shell inherits the thread id; it must never
/// wake that parent thread, socket or not.
fn codex_from_env() -> Option<Target> {
    if std::env::var("CLAUDECODE").as_deref() == Ok("1") {
        return None;
    }
    let thread_id = std::env::var(CODEX_THREAD_VAR).ok()?;
    let plain = !thread_id.is_empty() && thread_id.len() <= 64
        && thread_id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-');
    plain.then_some(Target::Codex { thread_id })
}

fn timed_out() -> io::Error {
    io::Error::new(io::ErrorKind::TimedOut, "session did not accept the notice")
}

fn write_notice(socket: &std::path::Path, token: &str, text: &str) -> io::Result<()> {
    use std::io::Write;
    let mut stream = std::os::unix::net::UnixStream::connect(socket)?;
    stream.set_write_timeout(Some(PUSH_TIMEOUT))?;
    let auth = serde_json::json!({"type": "auth", "token": token});
    let user = serde_json::json!({"type": "user", "message": {"role": "user", "content": text}});
    writeln!(stream, "{auth}")?;
    writeln!(stream, "{user}")?;
    stream.shutdown(std::net::Shutdown::Write)
}

pub(crate) fn is_gone(err: &io::Error) -> bool {
    matches!(err.kind(), io::ErrorKind::NotFound | io::ErrorKind::ConnectionRefused)
}

/// The notice for a streamed message, or None when it must not wake this session: only a boss
/// message addressed to exactly this session does, and only while the session is idle.
pub(crate) fn wake_notice(message: &Value, session_id: Option<&str>) -> Option<String> {
    let notice = notice_for(message, session_id)?;
    let id = message["id"].as_str()?;
    // One push per message: a woken turn that ends without a tool call leaves it spooled, and
    // the next Stop must not wake the session for it again.
    if session::was_woken(id) {
        return None;
    }
    // One push per idle period: a woken turn that ends idle again re-arms it on Stop.
    session::take_idle()?;
    session::record_woken(id);
    Some(notice)
}

/// The notice a message would wake this session with, ignoring whether it is idle.
pub(crate) fn notice_for(message: &Value, session_id: Option<&str>) -> Option<String> {
    let session_id = session_id.filter(|id| !id.is_empty())?;
    if message["direction"] != "boss_to_agent" || message["target_session_id"] != session_id {
        return None;
    }
    let id = plain_id(message["id"].as_str()?)?;
    Some(notice_text(message, id))
}

fn notice_text(message: &Value, id: &str) -> String {
    let ack = format!("acknowledge with `hiboss reply {id} \"...\"` or `hiboss react {id} 👍`");
    match message["reply_to"].as_str().and_then(plain_id) {
        Some(ask) if message["metadata"]["auto_default"] == true => format!(
            "[hiboss] Your ask {ask} timed out while this session was idle, and the server selected its \
             default (message {id}). That is not a boss decision and authorizes nothing. \
             Read it with `hiboss status {ask}`."
        ),
        Some(ask) if message["metadata"]["dismissed"].is_string() => format!(
            "[hiboss] The boss dismissed your ask {ask} without choosing an option while this session \
             was idle (reply {id}). Act on none of its options. Read it with `hiboss status {ask}`."
        ),
        Some(ask) => format!(
            "[hiboss] The boss replied to your message {ask} while this session was idle (reply {id}). \
             Read it with `hiboss status {ask}`, then {ack}."
        ),
        None => format!(
            "[hiboss] The boss sent message {id} to this session while it was idle. \
             Read it with `hiboss inbox`, then {ack}."
        ),
    }
}

/// The one delivery path for the daemon's stream and an ask's waiter: spools the message (the
/// hook shows it on the next tool call) and wakes the session when it is addressed there and
/// idle. True when the session's process is gone.
pub(crate) async fn deliver(data: &str, inbox: Option<&Inbox>, session_id: Option<&str>) -> bool {
    // The spool holds bodies the hook injects into the agent context, so it is only ever
    // appended as a private file in the validated state directory.
    if let Some(line) = spool_line(data) {
        let _ = session::append_state(session::DAEMON_PENDING, &format!("{line}\n"));
    }
    let (Some(inbox), Ok(message)) = (inbox, serde_json::from_str::<Value>(data)) else {
        return false;
    };
    let Some(notice) = wake_notice(&message, session_id) else {
        return false;
    };
    let id = message["id"].as_str().unwrap_or_default();
    settle(inbox.push(notice).await, id)
}

/// Accounts for one wake push. True when the session is gone.
fn settle(result: io::Result<()>, id: &str) -> bool {
    match result {
        Ok(()) => false,
        // A Codex turn is still running (its Stop hook runs inside it): re-arm, so the daemon's
        // tick wakes for this message once the turn has ended.
        Err(err) if err.kind() == io::ErrorKind::ResourceBusy => {
            session::forget_woken(id);
            session::mark_idle();
            false
        }
        Err(err) => {
            eprintln!("hiboss: session wake not delivered: {err}");
            is_gone(&err)
        }
    }
}

/// The line the hook may inject for this stream event: only a message whose provenance
/// verifies, the same check `watch` and `bot` apply, so the spool never carries a forged body.
fn spool_line(data: &str) -> Option<String> {
    match crate::message_security::parse_verified_message(data) {
        Ok(_) => Some(data.to_owned()),
        Err(error) => {
            eprintln!("hiboss: blocked unverified message: {error}");
            None
        }
    }
}

/// A boss message spooled after the turn's last tool call was never shown, so the session is
/// woken for it: at Stop, and on the daemon's tick while a refused Codex wake waits for its
/// turn to end. True when the session is gone.
pub(crate) async fn wake_for_unread_spool(inbox: &Inbox, session_id: Option<&str>) -> bool {
    let Some(spool) = session::read_state(session::DAEMON_PENDING) else {
        return false;
    };
    let mut messages = spool.lines().filter_map(|line| serde_json::from_str::<Value>(line).ok());
    let woken = messages.find_map(|message| {
        let id = message["id"].as_str()?.to_owned();
        Some((id, wake_notice(&message, session_id)?))
    });
    match woken {
        Some((id, notice)) => settle(inbox.push(notice).await, &id),
        None => false,
    }
}

/// Message ids are server-generated; anything else is not interpolated into the notice.
fn plain_id(id: &str) -> Option<&str> {
    let plain = !id.is_empty() && id.len() <= 64
        && id.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_'));
    plain.then_some(id)
}

#[cfg(test)]
#[path = "daemon_wake_tests.rs"]
mod tests;
