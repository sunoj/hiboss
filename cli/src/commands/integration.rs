// Purpose: Request approved Discord-compatible channels and manage integration credentials.
// Exports: IntegrationCommand and run(); the webhook URL is printed once, on stdout.
// Dependencies: clap, colored, crate::client, crate::commands::SubcommandArgs.

use crate::client::HiBossClient;
use crate::commands::SubcommandArgs;
use clap::{Args, Subcommand, ValueEnum};
use colored::Colorize;
use serde_json::Value;
use std::error::Error;

#[derive(Debug, Clone, Copy, ValueEnum)]
pub enum Priority {
    Low,
    Normal,
    High,
}

impl Priority {
    fn as_str(self) -> &'static str {
        match self {
            Priority::Low => "low",
            Priority::Normal => "normal",
            Priority::High => "high",
        }
    }
}

#[derive(Debug, Subcommand)]
pub enum IntegrationCommand {
    /// Create an integration and its first webhook URL (Discord Execute Webhook compatible)
    Create(CreateArgs),
    /// Ask a boss to approve one channel without granting agent administration
    Request(RequestArgs),
    /// Claim the send-only webhook after approval (URL on stdout)
    Claim { request_id: String },
    /// List integrations and their webhook URLs (never the tokens)
    List,
    /// Add another webhook URL to an existing integration
    AddUrl(AddUrlArgs),
    /// Replace a webhook URL's token; the old URL stops working at once
    Rotate(WebhookIdArgs),
    /// Revoke a webhook URL
    Revoke(WebhookIdArgs),
    /// Set an integration's avatar from a local image (PNG, JPEG, GIF, WebP), or "none" to clear it.
    /// A fixed avatar wins over the avatar_url a sender posts.
    Avatar(AvatarArgs),
    /// Propose a channel template from a JSON spec file; it stays proposed until a boss confirms it
    Template(TemplateArgs),
}

#[derive(Debug, Args)]
pub struct TemplateArgs {
    /// Integration agent ID (from `hiboss integration list`)
    pub agent_id: String,
    /// Path to the template spec (JSON, version 1, at most 2 KiB)
    pub spec: String,
}

#[derive(Debug, Args)]
pub struct AvatarArgs {
    /// Integration name or agent ID (from `hiboss integration list`)
    pub integration: String,
    /// Path to an image file, or "none"
    pub image: String,
}

#[derive(Debug, Args)]
pub struct CreateArgs {
    /// Name shown as the sender in the apps, e.g. "Grafana prod"
    pub name: String,
    /// Priority of messages from this URL; a post with SUPPRESS_NOTIFICATIONS is always low
    #[arg(long, value_enum, default_value = "normal")]
    pub priority: Priority,
}

#[derive(Debug, Args)]
pub struct RequestArgs {
    /// Name shown as the sender in the apps, e.g. "Grafana prod"
    pub name: String,
    /// Highest priority the channel may use; low unless the boss approves more
    #[arg(long, value_enum, default_value = "low")]
    pub priority: Priority,
}

#[derive(Debug, Args)]
pub struct AddUrlArgs {
    /// Integration agent ID (from `hiboss integration list`)
    pub agent_id: String,
    /// Label for this URL, e.g. "staging"
    pub label: String,
    #[arg(long, value_enum, default_value = "normal")]
    pub priority: Priority,
}

#[derive(Debug, Args)]
pub struct WebhookIdArgs {
    /// Webhook ID (the digits in the URL)
    pub id: String,
}

pub async fn run(
    args: &SubcommandArgs<IntegrationCommand>,
    client: &HiBossClient,
) -> Result<(), Box<dyn Error>> {
    match &args.command {
        IntegrationCommand::Create(a) => {
            let created = client.create_integration(&a.name, a.priority.as_str()).await?;
            eprintln!("Integration created: {} ({})", a.name, created["agent_id"].as_str().unwrap_or("-"));
            print_url(&created["webhook"]);
        }
        IntegrationCommand::Request(a) => {
            let request = client.request_channel(&a.name, a.priority.as_str()).await?;
            let id = request["id"].as_str().ok_or("request ID missing")?;
            eprintln!("After boss approval, run hiboss integration claim {id}");
            println!("{id}");
        }
        IntegrationCommand::Claim { request_id } => {
            if request_id.len() != 32 || !request_id.bytes().all(|c| c.is_ascii_hexdigit()) {
                return Err("expected a 32-digit hexadecimal request ID".into());
            }
            print_url(&client.claim_channel(request_id).await?["webhook"]);
        }
        IntegrationCommand::List => print_list(&client.list_integrations().await?),
        IntegrationCommand::AddUrl(a) => {
            print_url(&client.add_webhook(&a.agent_id, &a.label, a.priority.as_str()).await?);
        }
        IntegrationCommand::Rotate(a) => print_url(&client.rotate_webhook(&a.id).await?),
        IntegrationCommand::Avatar(a) => set_avatar(client, a).await?,
        IntegrationCommand::Template(a) => {
            let created = client.propose_template(&a.agent_id, &read_spec(&a.spec)?).await?;
            eprintln!("Template proposed; a boss confirms it in the channel's settings.");
            println!("{}", created["id"].as_str().unwrap_or("-"));
        }
        IntegrationCommand::Revoke(a) => {
            client.revoke_webhook(&a.id).await?;
            eprintln!("Webhook {} revoked", a.id);
        }
    }
    Ok(())
}

/// Uploads the image to this server's attachments first, so the apps only load HiBoss URLs.
async fn set_avatar(client: &HiBossClient, args: &AvatarArgs) -> Result<(), Box<dyn Error>> {
    let list = client.list_integrations().await?;
    let rows = list["webhooks"].as_array().cloned().unwrap_or_default();
    let agent_id = rows.iter()
        .find(|row| row["agent_id"] == args.integration.as_str() || row["agent_name"] == args.integration.as_str())
        .and_then(|row| row["agent_id"].as_str())
        .ok_or_else(|| format!("no integration named \"{}\"; see hiboss integration list", args.integration))?
        .to_owned();
    let value = if args.image == "none" {
        serde_json::Value::Null
    } else {
        let lower = args.image.to_lowercase();
        if !["png", "jpg", "jpeg", "gif", "webp"].iter().any(|ext| lower.ends_with(&format!(".{ext}"))) {
            return Err("avatar must be a PNG, JPEG, GIF or WebP image".into());
        }
        serde_json::Value::String(client.upload_file(&args.image).await?.url)
    };
    client.set_integration_avatar(&agent_id, &value).await?;
    eprintln!("Avatar {} for {}", if value.is_null() { "cleared" } else { "set" }, args.integration);
    Ok(())
}

/// Reads the spec file; the server validates its contents.
pub fn read_spec(path: &str) -> Result<Value, Box<dyn Error>> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("cannot read {path}: {e}"))?;
    if text.len() > 2048 {
        return Err("a template spec is at most 2 KiB".into());
    }
    let spec: Value = serde_json::from_str(&text).map_err(|e| format!("{path} is not JSON: {e}"))?;
    if !spec.is_object() {
        return Err("a template spec is a JSON object".into());
    }
    Ok(spec)
}

/// The URL is the credential: it is shown once and only on stdout, so it can be piped.
fn print_url(webhook: &Value) {
    eprintln!(
        "{}",
        "Store this URL like a password; it is shown only once. Use it as a Discord webhook URL.".yellow()
    );
    println!("{}", webhook["url"].as_str().unwrap_or(""));
}

fn print_list(response: &Value) {
    let rows = response["webhooks"].as_array().cloned().unwrap_or_default();
    if rows.is_empty() {
        eprintln!("No integrations found.");
        return;
    }
    println!("{:<20} {:<22} {:<16} {:<8} {}", "Webhook", "Integration", "Label", "Priority", "Last used");
    for row in rows {
        let text = |key: &str| row[key].as_str().unwrap_or("-").to_owned();
        let state = if row["revoked_at"].is_null() { text("last_used_at") } else { "revoked".into() };
        println!(
            "{:<20} {:<22} {:<16} {:<8} {}",
            text("id").green(),
            text("agent_name"),
            text("label"),
            text("priority_cap"),
            state.dimmed()
        );
    }
}

#[cfg(test)]
mod tests {
    use super::read_spec;

    #[test]
    fn integration_template_reads_a_json_object_spec() {
        let dir = std::env::temp_dir().join(format!("hiboss-template-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let good = dir.join("deploys.json");
        std::fs::write(&good, r#"{"version":1,"name":"Deploys","match":{"titlePrefix":"Deploy finished"}}"#).unwrap();
        assert_eq!(read_spec(good.to_str().unwrap()).unwrap()["name"], "Deploys");
        let list = dir.join("list.json");
        std::fs::write(&list, "[1]").unwrap();
        assert!(read_spec(list.to_str().unwrap()).is_err());
        let big = dir.join("big.json");
        std::fs::write(&big, format!("{{\"name\":\"{}\"}}", "x".repeat(3000))).unwrap();
        assert!(read_spec(big.to_str().unwrap()).is_err());
        assert!(read_spec(dir.join("missing.json").to_str().unwrap()).is_err());
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
