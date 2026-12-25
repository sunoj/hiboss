// Registers the slash commands the boss is offered in the current session.
// Exports CommandCommand, run and read_commands; the server validates the list and names a bad field.
// Dependencies: clap, HiBossClient session methods, session state.

use super::hook_helpers::restart_daemon_if_running;
use crate::{client::HiBossClient, session};
use clap::Subcommand;
use serde_json::Value;
use std::error::Error;
use std::io::Read;
use std::path::{Path, PathBuf};

#[derive(Debug, Subcommand)]
pub enum CommandCommand {
    /// Replace this session's commands with a JSON list: [{"name", "description", "input"?: {"hint", "required"?}}]
    Set {
        /// A JSON file, or `-` for stdin
        file: PathBuf,
    },
    /// Print this session's commands as JSON
    List,
    /// Offer no commands in this session
    Clear,
}

pub async fn run(command: &CommandCommand, client: &HiBossClient) -> Result<(), Box<dyn Error>> {
    let id = session::read_session_id().ok_or("No current session; run hiboss hook session-start")?;
    match command {
        CommandCommand::Set { file } => {
            let accepted = client.set_session_commands(&id, &read_commands(file)?).await?;
            let names: Vec<String> = accepted["commands"].as_array().into_iter().flatten()
                .filter_map(|command| command["name"].as_str())
                .map(|name| format!("/{name}"))
                .collect();
            // A daemon started before a CLI upgrade would refuse the signed command.
            restart_daemon_if_running();
            println!("Session {id} offers: {}", names.join(" "));
        }
        CommandCommand::List => println!("{}", client.session_commands(&id).await?),
        CommandCommand::Clear => {
            client.set_session_commands(&id, &Value::Array(Vec::new())).await?;
            println!("Session {id} offers no commands");
        }
    }
    Ok(())
}

/// A list of commands, or an object holding it under `commands`, as the API takes it.
pub(crate) fn read_commands(path: &Path) -> Result<Value, Box<dyn Error>> {
    let shown = path.display();
    let mut text = String::new();
    if path == Path::new("-") {
        std::io::stdin().read_to_string(&mut text)?;
    } else {
        text = std::fs::read_to_string(path).map_err(|err| format!("cannot read {shown}: {err}"))?;
    }
    let value: Value = serde_json::from_str(&text).map_err(|err| format!("{shown} is not JSON: {err}"))?;
    let list = value.get("commands").cloned().unwrap_or(value);
    if list.is_array() { Ok(list) } else { Err(format!("{shown} must hold a list of commands").into()) }
}
