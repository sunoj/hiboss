// Decides whether a SessionStart continues an existing conversation (compaction, resume).
// Exports continued_session and start_source; reads the hook JSON Claude Code or Codex pipes on stdin.
// Dependencies: serde_json, std::io, and this runtime's session state.

use crate::session;
use serde::Deserialize;
use std::io::{IsTerminal, Read};

#[derive(Deserialize)]
struct Input {
    source: Option<String>,
}

/// This conversation's own session id when the hook says the conversation continues; None for a
/// new conversation ("startup", "clear"), for a manual run, and when no session was stored.
pub(super) fn continued_session() -> Option<String> {
    let source = start_source(&mut std::io::stdin())?;
    if !continues(&source) {
        return None;
    }
    session::read_state(session::SESSION).map(|id| id.trim().to_owned()).filter(|id| !id.is_empty())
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
