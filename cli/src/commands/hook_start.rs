// Starts or refreshes a session and injects the shared HiBoss delivery instructions.
// Exports run; registers the session and checks inbound messages and receipts.
// Dependencies: session storage, hook helpers, and the embedded agent prompt.

use super::{
    hook_helpers::*,
    hook_start_source::{SessionStart, session_start},
    hook_unacked::unacknowledged_outbound_warning,
    session_register::{register_new_session, register_session_id},
    setup_agents::PROMPT,
};
use crate::{client::HttpError, session};
use std::{error::Error, process::Command};

pub(super) async fn run() -> Result<(), Box<dyn Error>> {
    // Without a usable state directory nothing could hold the session id, spool or pid.
    let session_id = match session::state_dir() {
        Some(_) => {
            let session_id = register_session(session_start()).await.unwrap_or_else(|err| {
                eprintln!("hiboss: session registration failed: {err}");
                session::read_session_id().unwrap_or_default()
            });
            if let Err(err) = ensure_session_daemon() {
                eprintln!("hiboss: daemon start failed: {err}");
            }
            session_id
        }
        None => String::new(),
    };
    println!("{PROMPT}");
    println!(
        "CHOICES: Repeat singular --option or --action for each choice. Use --option-image \
        LABEL=PATH for image comparisons. Labels name the action or actor, never I/you; when you \
        can run it, ask approve or decline. A timeout default is not a human decision or execution \
        authorization."
    );
    println!(
        "NOTIFY CONTEXT: send/ask accept --content for useful context and --summary for a \
        non-sensitive private-mode push summary."
    );
    if crate::hiboss_dir::should_hint_register() {
        println!(
            "Run: hiboss progress team register --display-name \"{}\"",
            session::project_name().replace('"', "")
        );
    }
    // Listing is read-only; peer notification requires explicit authorization.
    show_peer_sessions(&session_id).await;
    show_inbox();
    if let Ok(client) = build_client() {
        super::hook_notes::refresh(&client, &session_id).await;
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        super::hook_notes::announce(now);
        if let Some(warning) = unacknowledged_outbound_warning(&client, &session_id).await {
            println!("{warning}");
        }
    }
    Ok(())
}

async fn register_session(start: SessionStart) -> Result<String, Box<dyn Error>> {
    if let SessionStart::CodexThread(id) = start {
        // Keep the ID readable for concurrent sends and leave pending deliveries in the spool.
        session::clear_idle();
        session::clear_resume_pending();
        let client = build_client()?;
        return match register_session_id(&client, id).await {
            Err(err) if foreign_registration(err.as_ref()) => {
                stop_daemon();
                session::clear_session_markers();
                register_new_session(&client).await
            }
            result => result,
        };
    }
    session::clear_session_markers();
    let client = build_client()?;
    if let SessionStart::Resume(id) = start {
        if let Ok(id) = register_session_id(&client, id).await {
            return Ok(id);
        }
    }
    register_new_session(&client).await
}

/// Only an ownership conflict warrants replacing a Codex thread's ID on registration.
fn foreign_registration(err: &(dyn Error + 'static)) -> bool {
    err.downcast_ref::<HttpError>().is_some_and(|err| {
        err.status == reqwest::StatusCode::CONFLICT && err.body == "session belongs to another agent"
    })
}

fn show_inbox() {
    let count = get_inbox_count() + get_a2a_inbox_count();
    if count == 0 {
        return;
    }
    println!("You have {count} unread messages:");
    if let Ok(output) = Command::new("hiboss").args(["inbox"]).output() {
        print!("{}", String::from_utf8_lossy(&output.stdout));
    }
    println!("Handle these messages first. Reply with: hiboss reply <id> \"response\"");
}
