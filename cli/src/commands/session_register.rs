// Registers this session with the server and repairs a session that belongs to another agent.
// Exports register_new_session, is_foreign_session, heal_foreign_session, send_with_session_heal.
// Dependencies: HiBossClient, session state, hook helpers for git context.

use super::hook_helpers::{generate_session_id, get_git_branch, restart_daemon_if_running};
use crate::client::{HiBossClient, HttpError};
use crate::session;
use crate::types::{SendRequest, SendResponse};
use serde_json::Value;
use std::error::Error;

const COMMANDS_FILE: &str = ".hiboss/commands.json";
const MAX_COMMANDS_FILE: u64 = 64 * 1024;

/// Exact plain-text body of the server's 400 for a session id registered by a different agent.
const FOREIGN_SESSION: &str = "session does not belong to calling agent";

/// Generate, persist and register a fresh session id in this session's state directory.
pub(crate) async fn register_new_session(client: &HiBossClient) -> Result<String, Box<dyn Error>> {
    let commands = project_commands();
    let id = generate_session_id();
    match register(client, id.clone(), commands.as_ref()).await {
        Err(err) if commands.is_some() && refused_commands(err.as_ref()) => {
            eprintln!("hiboss: {err}; {COMMANDS_FILE} was not registered");
            register(client, id, None).await
        }
        outcome => outcome,
    }
}

/// The commands a project offers in every new session. The file only describes them; it names no
/// program. A dispatched agent takes no commands from the boss.
fn project_commands() -> Option<Value> {
    if crate::runtime::RuntimeIdentity::detect().is_dispatched() {
        return None;
    }
    let path = std::path::Path::new(&session::project_dir()).join(COMMANDS_FILE);
    let info = std::fs::metadata(&path).ok()?;
    if !info.is_file() || info.len() > MAX_COMMANDS_FILE {
        eprintln!("hiboss: {COMMANDS_FILE} is not a file of at most 64 KiB; its commands were not registered");
        return None;
    }
    super::command::read_commands(&path)
        .inspect_err(|err| eprintln!("hiboss: {err}; its commands were not registered"))
        .ok()
}

/// The server names the bad field, as in `commands[0].name must match ...`.
fn refused_commands(err: &(dyn Error + 'static)) -> bool {
    err.downcast_ref::<HttpError>().is_some_and(|err| {
        err.status == reqwest::StatusCode::BAD_REQUEST && err.body.starts_with("commands")
    })
}

/// Persist and register `id`. Registering an id this agent already owns is an upsert on the
/// server, so a continued conversation keeps its session, cards and peer identity.
/// The commands registered earlier for this session stay as they are.
pub(crate) async fn register_session_id(client: &HiBossClient, id: String) -> Result<String, Box<dyn Error>> {
    register(client, id, None).await
}

async fn register(client: &HiBossClient, id: String, commands: Option<&Value>) -> Result<String, Box<dyn Error>> {
    // The runtime marker is what lets a dispatched sibling tell this directory apart.
    session::write_state(
        session::RUNTIME,
        &crate::runtime::RuntimeIdentity::detect().runtime,
    )?;
    session::write_session_id(&id)?;
    let branch = get_git_branch();
    let project = session::resolve_project(None).slug;
    let label = match &branch {
        Some(branch) => format!("{project}/{branch}"),
        None => project,
    };
    let cwd = session::project_dir();
    client
        .register_session(
            &id,
            branch.as_deref(),
            Some(&cwd),
            Some(&label),
            Some("working"),
            None,
            commands,
        )
        .await?;
    Ok(id)
}

pub(crate) fn is_foreign_session(err: &(dyn Error + 'static)) -> bool {
    err.downcast_ref::<HttpError>().is_some_and(|err| {
        err.status == reqwest::StatusCode::BAD_REQUEST && err.body == FOREIGN_SESSION
    })
}

/// Replace a session the server attributes to another agent with one for the current profile.
/// A running daemon is restarted so its SSE subscription follows the new session id.
pub(crate) async fn heal_foreign_session(client: &HiBossClient) -> Result<String, Box<dyn Error>> {
    let id = register_new_session(client).await?;
    restart_daemon_if_running();
    eprintln!(
        "hiboss: session belonged to another agent; registered session {id} for this profile and retried"
    );
    Ok(id)
}

/// Send once; on a foreign-session rejection, register a fresh session and retry once.
pub(crate) async fn send_with_session_heal(
    client: &HiBossClient,
    request: &mut SendRequest,
) -> Result<SendResponse, Box<dyn Error>> {
    if request.session_id.is_none() && crate::runtime::RuntimeIdentity::detect().runtime == "codex"
    {
        request.session_id = Some(register_new_session(client).await?);
    }
    match client.send_message(request).await {
        Err(err) if request.session_id.is_some() && is_foreign_session(err.as_ref()) => {
            request.session_id = Some(heal_foreign_session(client).await?);
            client.send_message(request).await
        }
        outcome => outcome,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use reqwest::StatusCode;

    fn rejection(status: StatusCode, body: &str, request_id: Option<&str>) -> Box<dyn Error> {
        let request_id = request_id.map(str::to_owned);
        Box::new(HttpError {
            prefix: "request failed",
            status,
            request_id,
            body: body.to_owned(),
        })
    }

    #[test]
    fn heals_only_the_exact_400_rejection() {
        assert!(is_foreign_session(
            rejection(StatusCode::BAD_REQUEST, FOREIGN_SESSION, None).as_ref()
        ));
        let longer = format!("{FOREIGN_SESSION}: other");
        assert!(!is_foreign_session(
            rejection(StatusCode::BAD_REQUEST, &longer, None).as_ref()
        ));
        assert!(!is_foreign_session(
            rejection(StatusCode::INTERNAL_SERVER_ERROR, FOREIGN_SESSION, None).as_ref()
        ));
        let in_request_id = rejection(StatusCode::BAD_REQUEST, "bad", Some(FOREIGN_SESSION));
        assert!(!is_foreign_session(in_request_id.as_ref()));
        let formatted: Box<dyn Error> = rejection(StatusCode::BAD_REQUEST, FOREIGN_SESSION, None)
            .to_string()
            .into();
        assert!(
            !is_foreign_session(formatted.as_ref()),
            "a formatted message is never matched"
        );
    }
}
