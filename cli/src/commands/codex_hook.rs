// Adapts Codex hook JSON to the existing HiBoss lifecycle command.
// Exports run; session and project context are scoped to a child process.
// Dependencies: serde_json, stdin, and the current executable; no shell evaluation.

use super::hook::HookEvent;
use serde::Deserialize;
use std::{error::Error, io::{Read, Write}, process::{Command, Stdio}};

/// Variables that name a Claude Code session: runtime detection, attribution and its wake socket.
const CLAUDE_IDENTITY: [&str; 5] = ["CLAUDECODE", "CLAUDE_CODE_SESSION_ID", "CLAUDE_CODE_ENTRYPOINT",
    "CLAUDE_CODE_MESSAGING_SOCKET", "CLAUDE_CODE_MESSAGING_TOKEN"];

#[derive(Deserialize)]
struct Input {
    session_id: String,
    cwd: String,
}

pub(super) fn run(event: &HookEvent) -> Result<(), Box<dyn Error>> {
    let mut text = String::new();
    std::io::stdin().take(65_537).read_to_string(&mut text)?;
    if text.len() > 65_536 {
        return Err("Codex hook input exceeds 64 KiB".into());
    }
    let input: Input = serde_json::from_str(&text)?;
    if input.session_id.trim().is_empty() || input.cwd.trim().is_empty() {
        return Err("Codex hook needs session_id and cwd".into());
    }
    let (event, name) = match event {
        HookEvent::SessionStart => ("session-start", "SessionStart"),
        HookEvent::PostToolUse => ("post-tool-use", "PostToolUse"),
        HookEvent::Stop => ("stop", "Stop"),
        HookEvent::BgCheck => ("bg-check", "PostToolUse"),
    };
    // SessionStart reads Codex's `source` from the same JSON, so a compaction or resume of this
    // thread keeps its session; the other events read nothing from stdin.
    let forwards = name == "SessionStart";
    let mut command = Command::new(std::env::current_exe()?);
    // A Codex started from a Claude Code shell inherits that session's identity and socket;
    // the lifecycle command must see only the Codex thread, or it acts for the Claude session.
    for name in CLAUDE_IDENTITY {
        command.env_remove(name);
    }
    let mut child = command
        .args(["hook", event])
        .env("HIBOSS_PROFILE", "codex")
        .env("CODEX_THREAD_ID", input.session_id)
        .env("HIBOSS_PROJECT_DIR", &input.cwd)
        .current_dir(input.cwd)
        .stdin(if forwards { Stdio::piped() } else { Stdio::null() })
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    if let Some(mut stdin) = child.stdin.take() {
        stdin.write_all(text.as_bytes())?;
    }
    let output = child.wait_with_output()?;
    eprint!("{}", String::from_utf8_lossy(&output.stderr));
    if !output.status.success() {
        return Err("Codex lifecycle command failed".into());
    }
    let text = String::from_utf8_lossy(&output.stdout);
    if event == "post-tool-use" {
        print!("{text}");
    } else if name == "Stop" {
        println!("{}", serde_json::json!({"systemMessage": text.trim()}));
    } else {
        println!(
            "{}",
            serde_json::json!({"hookSpecificOutput": {
                "hookEventName": name, "additionalContext": text
            }})
        );
    }
    Ok(())
}
