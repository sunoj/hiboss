// The session a command bot offers its commands in, and the program it runs for each one.
// Exports BotSession, answer, answer_waiting, parse_program and parse_name for the bot command.
// Dependencies: boss_command (verified commands, run-once record), HiBossClient, session state.

use super::bot::{BotArgs, handle_message, run_handler};
use crate::{
    boss_command::{Claim, SignedCommand, claim, signed_command},
    client::HiBossClient,
    helpers::short_id,
    session,
    types::Message,
};
use serde_json::{Value, json};
use std::error::Error;

pub(super) struct BotSession {
    pub id: String,
}

impl BotSession {
    /// Registers the bot's own session, so its commands never reach an agent session beside it.
    pub async fn start(args: &BotArgs, client: &HiBossClient) -> Result<Self, Box<dyn Error>> {
        if !crate::boss_pins::any_pins() {
            return Err("a command runs a program, so its signing key must be pinned first: run `hiboss boss keys --pin`".into());
        }
        let commands = described(args)?;
        let slot = format!("bot-session-{}", args.name);
        let stored = session::read_profile_state(&slot).map(|id| id.trim().to_owned()).filter(|id| !id.is_empty());
        let id = stored.unwrap_or_else(super::hook_helpers::generate_session_id);
        let label = format!("{}/{}", session::project_name(), args.name);
        client.register_session(&id, None, Some(&session::project_dir()), Some(&label), Some("waiting"), None,
            Some(&commands)).await?;
        session::write_profile_state(&slot, &id)?;
        eprintln!("Session {id} ({label}) offers {} command(s)", args.command.len());
        Ok(Self { id })
    }
}

/// The list to register. A described command without a program would be offered and never answered.
fn described(args: &BotArgs) -> Result<Value, Box<dyn Error>> {
    let Some(file) = &args.commands_file else {
        return Ok(args.command.iter().map(|(name, _)| json!({
            "name": name, "description": format!("Run {name}"), "input": { "hint": "text", "required": false },
        })).collect());
    };
    let list = super::command::read_commands(file)?;
    let names: Vec<&str> = list.as_array().into_iter().flatten().filter_map(|entry| entry["name"].as_str()).collect();
    if let Some(name) = names.iter().find(|name| program(args, name).is_none()) {
        return Err(format!("{} describes /{name}, but no --command {name}=PROGRAM was given", file.display()).into());
    }
    if let Some((name, _)) = args.command.iter().find(|(name, _)| !names.contains(&name.as_str())) {
        return Err(format!("--command {name} is not described in {}", file.display()).into());
    }
    Ok(list)
}

fn program<'a>(args: &'a BotArgs, name: &str) -> Option<&'a str> {
    args.command.iter().find(|(known, _)| known == name).map(|(_, program)| program.as_str())
}

/// Commands sent while no stream was open: before the bot started, or between two streams. Only
/// signed commands are taken from the backlog; `claim` drops one that also arrives on the stream.
pub(super) async fn answer_waiting(args: &BotArgs, bot: &BotSession, client: &HiBossClient) {
    let listed = client.list_messages(true, false, 100, None, None, None, None, Some("boss_to_agent"), Some(&bot.id),
        None, None).await;
    let waiting = match listed {
        Ok(response) => response.messages,
        Err(error) => return eprintln!("Waiting commands could not be read: {error}"),
    };
    for message in waiting.iter().rev() {
        if let Some(command) = signed_command(message) {
            answer(args, Some(&bot.id), None, client, message, &command).await;
        }
    }
}

/// Runs one command at most once on this machine and replies under it.
pub(super) async fn answer(
    args: &BotArgs, bot: Option<&str>, handler: Option<&str>, client: &HiBossClient, message: &Message,
    command: &SignedCommand,
) {
    let session = bot.map(str::to_owned).or_else(session::read_session_id);
    if session.as_ref() != Some(&command.session_id) {
        return;
    }
    let (id, name) = (short_id(&message.id), &command.name);
    match claim(command) {
        Ok(Claim::New) => {}
        Ok(refused) => return eprintln!("Command /{name} ({id}) was not run: {refused:?}"),
        Err(error) => return eprintln!("Command /{name} ({id}) was not run: it cannot be recorded ({error})"),
    }
    let Some(program) = program(args, name) else {
        // A bot started with only --handler sees the command as its text, as before.
        if let Some(handler) = handler.filter(|_| bot.is_none()) {
            handle_message(handler, client, message).await;
        }
        return;
    };
    eprintln!("[command] /{name} ({id})");
    let reply = match run_handler(program, &command.args).await {
        Ok(Some(output)) => output,
        Ok(None) => format!("/{name} failed or returned nothing."),
        Err(error) => { eprintln!("Command /{name} failed: {error}"); format!("/{name} could not run.") }
    };
    if let Err(error) = client.reply_to(&message.id, &reply).await {
        eprintln!("Failed to reply to {id}: {error}");
    }
    if let Err(error) = client.update_status(&message.id, "read").await {
        eprintln!("Failed to mark {id} as read: {error}");
    }
}

pub(super) fn parse_program(value: &str) -> Result<(String, String), String> {
    match value.split_once('=') {
        Some((name, program)) if !name.is_empty() && !program.trim().is_empty() => {
            Ok((name.to_owned(), program.to_owned()))
        }
        _ => Err("expected NAME=PROGRAM".to_owned()),
    }
}

/// The name becomes part of a state file name.
pub(super) fn parse_name(value: &str) -> Result<String, String> {
    let plain = !value.is_empty() && value.len() <= 32
        && value.bytes().all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'-');
    plain.then(|| value.to_owned()).ok_or_else(|| "use 1-32 lowercase letters, digits or hyphens".to_owned())
}
