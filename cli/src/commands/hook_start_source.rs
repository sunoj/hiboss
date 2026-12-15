// Selects the local session for a manual or runtime-provided SessionStart.
// Exports SessionStart and session_start. Uses the runtime identity, private state and hook JSON.

use crate::{runtime::RuntimeIdentity, session};
use serde::Deserialize;
use std::io::{IsTerminal, Read};

#[derive(Deserialize)]
struct Input {
    source: Option<String>,
}

pub(super) enum SessionStart {
    Fresh,
    Resume(String),
    CodexThread(String),
}

/// A Codex thread already selects a private project/profile directory, even without hook JSON.
/// Only read this directory's ID. A session registered in another project cannot continue here.
pub(super) fn session_start() -> SessionStart {
    let codex = RuntimeIdentity::detect().runtime == "codex";
    let source = start_source(&mut std::io::stdin());
    if !source.as_deref().map_or(codex, continues) {
        return SessionStart::Fresh;
    }
    let stored = session::read_state(session::SESSION);
    match stored.as_deref().map(str::trim).filter(|id| !id.is_empty()) {
        Some(id) if codex => SessionStart::CodexThread(id.to_owned()),
        Some(id) => SessionStart::Resume(id.to_owned()),
        None => SessionStart::Fresh,
    }
}

/// The hook's `source` field: Claude Code and Codex send "startup", "resume", "clear" or "compact";
/// Codex also sends "fork", a new conversation.
fn start_source(stdin: &mut std::io::Stdin) -> Option<String> {
    if stdin.is_terminal() {
        return None;
    }
    parse_source(stdin.take(65_536))
}

fn parse_source(reader: impl Read) -> Option<String> {
    let mut text = String::new();
    reader.take(65_536).read_to_string(&mut text).ok()?;
    serde_json::from_str::<Input>(&text).ok()?.source
}

/// Same conversation, same HiBoss session: the transcript, its cards and its peers carry on.
fn continues(source: &str) -> bool {
    matches!(source, "compact" | "resume")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compaction_and_resume_continue_and_a_new_conversation_does_not() {
        assert!(continues("compact"));
        assert!(continues("resume"));
        assert!(!continues("startup"));
        assert!(!continues("fork"));
        assert!(!continues("clear"));
    }

    #[test]
    fn reads_the_source_and_tolerates_missing_or_invalid_input() {
        let input = br#"{"session_id":"abc","hook_event_name":"SessionStart","source":"compact"}"#;
        assert_eq!(parse_source(&input[..]).as_deref(), Some("compact"));
        assert_eq!(parse_source(&br#"{"session_id":"abc"}"#[..]), None);
        assert_eq!(parse_source(&b""[..]), None);
        assert_eq!(parse_source(&b"not json"[..]), None);
    }
}
