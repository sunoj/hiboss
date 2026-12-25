// A boss's signed session command: checks the row against the signature, and runs each command once.
// Exports CommandAction, SignedCommand, signed_command, claim, Claim and briefing; a message is a command only when verified.
// Dependencies: message_security (verification), boss_pins (directory), std::fs.

use crate::helpers::plain_id;
use crate::message_security::{MessageAssurance, verify_message};
use crate::types::Message;
use serde::Deserialize;
use std::fs;
use std::io;
use std::path::Path;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// A command older than this is never run. Run records outlive it, so a pruned one cannot run again.
const MAX_AGE: Duration = Duration::from_secs(7 * 86_400);
const KEEP_RECORDS: Duration = Duration::from_secs(9 * 86_400);

/// The `action` of a signed command payload.
#[derive(Deserialize)]
pub(crate) struct CommandAction {
    session_id: String,
    name: String,
    args: String,
}

/// The command as the boss signed it, never as the server's metadata describes it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SignedCommand {
    /// The signed id, unlike the row id, which the server chooses.
    pub signed_id: String,
    pub issued_at: i64,
    pub session_id: String,
    pub name: String,
    pub args: String,
}

#[derive(Debug, PartialEq, Eq)]
pub enum Claim {
    New,
    /// This machine already took the command; the server delivered it again.
    Repeated,
    Expired,
}

impl SignedCommand {
    pub(crate) fn new(action: &CommandAction, signed_id: &str, issued_at: i64) -> Self {
        Self {
            signed_id: signed_id.to_owned(),
            issued_at,
            session_id: action.session_id.clone(),
            name: action.name.clone(),
            args: action.args.clone(),
        }
    }

    /// The row must be the signed command and nothing else: same session, text and metadata.
    pub(crate) fn check(&self, message: &Message, body: &str) -> Result<(), &'static str> {
        let expected = match self.args.as_str() {
            "" => format!("/{}", self.name),
            args => format!("/{} {args}", self.name),
        };
        // The server chooses the row id, and the briefing prints it next to the verified text.
        if plain_id(&message.id).is_none() {
            return Err("signed command row id is not a plain id");
        }
        if body != expected {
            return Err("signed command text mismatch");
        }
        if message.reply_to.is_some() {
            return Err("a signed command is not a reply");
        }
        if message.target_session_id.as_deref() != Some(self.session_id.as_str()) {
            return Err("signed command session mismatch");
        }
        let stored = message.metadata.as_ref().and_then(|metadata| metadata.get("command"));
        let field = |name: &str| stored?.get(name)?.as_str();
        if field("name") != Some(self.name.as_str()) || field("args") != Some(self.args.as_str()) {
            return Err("signed command metadata mismatch");
        }
        Ok(())
    }
}

/// The verified command in this message, if it is one.
pub fn signed_command(message: &Message) -> Option<SignedCommand> {
    match verify_message(message) {
        Ok(MessageAssurance::Verified { command, .. }) => command,
        _ => None,
    }
}

/// Takes the command for this machine. Two processes cannot both get `New`.
pub fn claim(command: &SignedCommand) -> io::Result<Claim> {
    claim_in(&crate::boss_pins::pins_dir().join("commands-taken"), command, SystemTime::now())
}

fn claim_in(directory: &Path, command: &SignedCommand, now: SystemTime) -> io::Result<Claim> {
    let issued = UNIX_EPOCH + Duration::from_secs(u64::try_from(command.issued_at).unwrap_or(0));
    if now.duration_since(issued).is_ok_and(|age| age > MAX_AGE) {
        return Ok(Claim::Expired);
    }
    if plain_id(&command.signed_id).is_none() {
        return Err(io::Error::other("the signed command id is not a plain id"));
    }
    fs::create_dir_all(directory)?;
    prune(directory, now);
    let record = directory.join(command.signed_id.to_ascii_lowercase());
    match fs::OpenOptions::new().write(true).create_new(true).open(record) {
        Ok(_) => Ok(Claim::New),
        Err(error) if error.kind() == io::ErrorKind::AlreadyExists => Ok(Claim::Repeated),
        Err(error) => Err(error),
    }
}

fn prune(directory: &Path, now: SystemTime) {
    for entry in fs::read_dir(directory).into_iter().flatten().flatten() {
        let modified = entry.metadata().and_then(|metadata| metadata.modified());
        if modified.is_ok_and(|at| now.duration_since(at).is_ok_and(|age| age > KEEP_RECORDS)) {
            let _ = fs::remove_file(entry.path());
        }
    }
}

/// What an agent is told about a command it receives. Takes the command, so it is told once.
pub fn briefing(message: &Message, command: &SignedCommand) -> String {
    let name = &command.name;
    match claim(command) {
        Ok(Claim::New) => {
            let args = match command.args.as_str() {
                "" => "none".to_owned(),
                args => args.replace('\n', "\n    "),
            };
            format!(
                "COMMAND /{name} from the boss (signature verified), one this session offers.\n    \
                 arguments: {args}\n    \
                 Carry it out, then answer with: hiboss reply {} \"...\"",
                message.id
            )
        }
        // A woken session reads its inbox and then meets the same message in its hook output.
        Ok(Claim::Repeated) => format!(
            "/{name} here is the command {} already delivered, not a second request. Run it once only.",
            message.id
        ),
        Ok(Claim::Expired) => format!("/{name} is more than 7 days old. Do not run it; ask the boss to send it again."),
        Err(error) => format!("/{name} cannot be recorded ({error}), so it may be a repeat. Do not run it."),
    }
}

#[cfg(test)]
#[path = "boss_command_tests.rs"]
mod tests;
