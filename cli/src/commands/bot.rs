// Purpose: Provide the hiboss bot command that auto-replies with an external handler.
// Exports: BotArgs CLI parser and run() to stream messages via SSE and reply; commands go to bot_commands.
// Dependencies: clap, tokio, crate::client, crate::config, crate::types, crate::sse.

use super::bot_commands::{self, BotSession, parse_name, parse_program};
use crate::{
    boss_command::signed_command,
    client::HiBossClient,
    config::Config,
    helpers::{short_id, truncate},
    message_security,
    session, sse,
    types::Message,
};
use clap::Args;
use std::{error::Error, process::Stdio};
use tokio::{
    io::AsyncWriteExt,
    process::Command as TokioCommand,
    signal,
    time::{Duration, sleep},
};

const HEARTBEAT: Duration = Duration::from_secs(120);

#[derive(Debug, Args)]
pub struct BotArgs {
    /// Shell program that answers each ordinary message (body on stdin, reply on stdout)
    #[arg(long, required_unless_present = "command")]
    pub handler: Option<String>,
    /// Shell program for one session command, as NAME=PROGRAM (repeatable; arguments on stdin)
    #[arg(long, value_name = "NAME=PROGRAM", value_parser = parse_program)]
    pub command: Vec<(String, String)>,
    /// JSON list describing the commands (default: a plain entry per --command)
    #[arg(long, value_name = "FILE", requires = "command")]
    pub commands_file: Option<std::path::PathBuf>,
    /// Name of the bot's session, kept across restarts (used with --command)
    #[arg(long, default_value = "bot", value_parser = parse_name)]
    pub name: String,
    #[arg(long, default_value_t = 5)]
    pub interval: u64,
}

pub async fn run(
    args: &BotArgs,
    config: &Config,
    client: &HiBossClient,
) -> Result<(), Box<dyn Error>> {
    let server = config.require_server()?;
    let key = config.require_key()?;
    let bot = if args.command.is_empty() { None } else { Some(BotSession::start(args, client).await?) };
    eprintln!("Bot mode active (Ctrl+C to stop)");

    let (tx, mut rx) = tokio::sync::mpsc::channel::<sse::SseEvent>(32);
    let mut sse_url = format!("{}/api/messages/stream", server);
    if let Some(sid) = bot.as_ref().map(|bot| bot.id.clone()).or_else(session::read_session_id) {
        sse_url = format!("{}?session={}", sse_url, sid);
    }
    let sse_client = reqwest::Client::new();
    let sse_key = key;

    tokio::spawn(async move {
        let mut backoff = 5u64;
        loop {
            eprintln!("Connecting to SSE stream...");
            match sse::connect_sse(&sse_client, &sse_url, &sse_key, tx.clone()).await {
                Err(e) => eprintln!("SSE error: {}, retrying in {}s...", e, backoff),
                Ok(_) => {
                    backoff = 5;
                    eprintln!("SSE stream closed, reconnecting in 5s...");
                }
            }
            sleep(Duration::from_secs(backoff)).await;
            backoff = (backoff * 2).min(60);
        }
    });

    let mut heartbeat = tokio::time::interval(HEARTBEAT);
    loop {
        tokio::select! {
            _ = signal::ctrl_c() => {
                eprintln!("Bot mode stopping");
                break;
            }
            _ = heartbeat.tick(), if bot.is_some() => {
                if let Some(bot) = &bot { let _ = client.heartbeat_session(&bot.id, None, None).await; }
            }
            Some(event) = rx.recv() => {
                if event.event_type == sse::OPENED {
                    if let Some(bot) = &bot { bot_commands::answer_waiting(args, bot, client).await; }
                } else if event.event_type == "message" {
                    match message_security::parse_verified_message(&event.data) {
                        Ok(message) => answer(args, bot.as_ref(), client, &message).await,
                        Err(error) => eprintln!("Blocked unverified message: {error}"),
                    }
                }
            }
        }
    }
    if let Some(bot) = &bot {
        // Takes the commands off the boss's menu until the bot runs again.
        client.heartbeat_session(&bot.id, Some("completed"), None).await?;
    }
    Ok(())
}

/// A signed command goes to its own program; anything else goes to `--handler`, if there is one.
async fn answer(args: &BotArgs, bot: Option<&BotSession>, client: &HiBossClient, message: &Message) {
    match (signed_command(message), &args.handler) {
        (Some(command), handler) => bot_commands::answer(args, bot.map(|bot| bot.id.as_str()), handler.as_deref(), client, message, &command).await,
        (None, Some(handler)) => handle_message(handler, client, message).await,
        (None, None) => {}
    }
}

pub(super) async fn handle_message(handler: &str, client: &HiBossClient, message: &Message) {
    let id = &message.id;
    let agent = message.agent_name.as_deref().unwrap_or("hiboss");
    let body = message.body.as_deref().unwrap_or("");
    eprintln!("[recv] {}: {}", agent, body);

    match run_handler(handler, body).await {
        Ok(Some(reply)) => {
            if let Err(err) = client.reply_to(id, &reply).await {
                eprintln!("Failed to reply to {}: {}", short_id(id), err);
            } else {
                eprintln!("[reply] {}", truncate(&reply, 80));
            }
        }
        Ok(None) => {
            eprintln!("Handler produced no reply for {}", short_id(id));
        }
        Err(err) => {
            eprintln!("Handler failed for {}: {}", short_id(id), err);
        }
    }

    if let Err(err) = client.update_status(id, "read").await {
        eprintln!("Failed to mark {} as read: {}", short_id(id), err);
    }
}

pub(super) async fn run_handler(handler: &str, input: &str) -> Result<Option<String>, Box<dyn Error>> {
    let mut child = TokioCommand::new("sh")
        .arg("-c")
        .arg(handler)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;

    if let Some(mut stdin) = child.stdin.take() {
        if !input.is_empty() {
            stdin.write_all(input.as_bytes()).await?;
        }
    }

    let output = child.wait_with_output().await?;
    if !output.status.success() {
        return Ok(None);
    }

    let reply = String::from_utf8_lossy(&output.stdout).to_string();
    let trimmed = reply.trim_end();
    if trimmed.is_empty() {
        return Ok(None);
    }

    Ok(Some(trimmed.to_string()))
}
