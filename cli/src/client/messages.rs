// Purpose: Implement message-focused HiBossClient HTTP methods.
// Exports: extension impl for sending (signed when enrolled), listing, reading, editing, and replying.
// Dependencies: super::HiBossClient, crate::types, reqwest, serde_json.

use super::HiBossClient;
use reqwest::Method;
use crate::message_security;
use crate::types::{Message, MessagesResponse, PollResponse, SendRequest, SendResponse, StatusUpdate};
use reqwest::StatusCode;
use serde::Deserialize;
use std::error::Error;
use std::time::{Duration, Instant};

#[derive(Debug, Deserialize)]
struct TargetCandidate {
    label: Option<String>,
    id: String,
    idle_minutes: Option<u32>,
}

#[derive(Debug, Deserialize)]
struct TargetError {
    error: String,
    target: String,
    #[serde(default)]
    candidates: Vec<TargetCandidate>,
}

fn format_target_error(status: StatusCode, body: &str) -> Option<String> {
    if status != StatusCode::NOT_FOUND && status != StatusCode::CONFLICT {
        return None;
    }
    let error = serde_json::from_str::<TargetError>(body).ok()?;
    let candidates = error
        .candidates
        .iter()
        .map(|candidate| {
            let target = candidate.label.as_deref().unwrap_or(candidate.id.as_str());
            let idle = candidate
                .idle_minutes
                .map(|minutes| format!(", idle {minutes}m"))
                .unwrap_or_default();
            format!("{target} ({}{idle})", crate::helpers::short_id(&candidate.id))
        })
        .collect::<Vec<_>>();
    let message = match error.error.as_str() {
        "target_not_found" => match candidates.is_empty() {
            true => format!("target '{}' was not found; no active targets are available", error.target),
            false => format!("target '{}' was not found; valid targets: {}", error.target, candidates.join(", ")),
        },
        "ambiguous_target" => format!("target '{}' is ambiguous; choose one of: {}", error.target, candidates.join(", ")),
        _ => return None,
    };
    Some(message)
}

pub(crate) async fn parse_send_response(
    resp: reqwest::Response,
) -> Result<SendResponse, Box<dyn Error>> {
    if resp.status().is_success() {
        return Ok(resp.json::<SendResponse>().await?);
    }
    let mut error = super::response_error(resp, "request failed").await;
    error.body = format_target_error(error.status, &error.body).unwrap_or(error.body);
    Err(error.into())
}

impl HiBossClient {
    pub async fn wait_for_delivery(
        &self,
        id: &str,
        timeout: Duration,
    ) -> Result<String, Box<dyn Error>> {
        let deadline = Instant::now() + timeout;
        loop {
            let message = self.get_message(id).await?;
            if message.status.as_deref() != Some("sent") {
                return Ok(message.status.unwrap_or_else(|| "unknown".to_owned()));
            }
            if Instant::now() >= deadline {
                return Err(format!("timed out waiting for message {id} to leave sent").into());
            }
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
    }

    pub async fn list_messages(
        &self,
        unread: bool,
        all: bool,
        limit: u32,
        priority: Option<&str>,
        msg_type: Option<&str>,
        session: Option<&str>,
        from: Option<&str>,
        direction: Option<&str>,
        target_session: Option<&str>,
        search: Option<&str>,
        status: Option<&str>,
    ) -> Result<MessagesResponse, Box<dyn Error>> {
        let mut request = self.request(Method::GET, "/api/messages")
            .query(&[("limit", limit.to_string())]);
        if unread {
            request = request.query(&[("unread", "true")]);
        }
        if all {
            request = request.query(&[("offset", "0")]);
        }
        for (key, value) in [
            ("priority", priority), ("type", msg_type), ("session", session), ("from", from),
            ("direction", direction), ("target_session", target_session), ("search", search),
            ("status", status),
        ] {
            if let Some(value) = value {
                request = request.query(&[(key, value)]);
            }
        }
        let response: MessagesResponse = Self::send_json(request).await?;
        message_security::verify_messages(&response.messages)?;
        Ok(response)
    }

    /// Boss messages of `session` that nobody marked read, oldest first. `delivered` only means the
    /// server wrote a row to a stream. The rows are NOT verified: one bad row must not hide the
    /// others, so the caller checks each.
    pub async fn unverified_waiting_messages(&self, session: &str) -> Result<Vec<Message>, Box<dyn Error>> {
        let mut waiting = Vec::new();
        for status in ["delivered", "sent"] {
            let query = [("limit", "100"), ("direction", "boss_to_agent"), ("session", session), ("status", status)];
            let page: MessagesResponse = Self::send_json(self.request(Method::GET, "/api/messages").query(&query)).await?;
            waiting.extend(page.messages.into_iter().rev());
        }
        waiting.sort_by(|a, b| a.created_at.cmp(&b.created_at));
        Ok(waiting)
    }

    pub async fn get_message(&self, id: &str) -> Result<Message, Box<dyn Error>> {
        verified_message(Self::send_json(self.request(Method::GET, &format!("/api/messages/{}", id))).await?)
    }

    /// The status read: the message, its replies and each boss device's push outcome.
    pub async fn get_message_status(&self, id: &str) -> Result<Message, Box<dyn Error>> {
        verified_message(Self::send_json(
            self.request(Method::GET, &format!("/api/messages/{}", id)).query(&[("push", "1")])
        ).await?)
    }

    /// The ask reconcile read: the message with only the replies that can answer it.
    pub async fn get_decisions(&self, id: &str) -> Result<Message, Box<dyn Error>> {
        verified_message(Self::send_json(
            self.request(Method::GET, &format!("/api/messages/{}", id))
                .query(&[("replies", "decisions")])
        ).await?)
    }

    pub async fn send_message(&self, req: &SendRequest) -> Result<SendResponse, Box<dyn Error>> {
        let body = self.signed_send_body(req).await?;
        let resp = self.request(Method::POST, "/api/messages")
            .json(&body)
            .send()
            .await?;
        parse_send_response(resp).await
    }
    pub async fn reply_to(&self, id: &str, body: &str) -> Result<Message, Box<dyn Error>> {
        let (id, req) = self.signed_reply(id, body).await?;
        verified_message(Self::send_json(
            self.request(Method::POST, &format!("/api/messages/{}/reply", id)).json(&req)
        ).await?)
    }

    pub async fn update_status(&self, id: &str, status: &str) -> Result<Message, Box<dyn Error>> {
        let req = StatusUpdate {
            status: status.to_owned(),
        };
        verified_message(Self::send_json(
            self.request(Method::PATCH, &format!("/api/messages/{}", id)).json(&req)
        ).await?)
    }

    pub async fn edit_message_body(&self, id: &str, body: &str) -> Result<Message, Box<dyn Error>> {
        Self::send_json(
            self.request(Method::PATCH, &format!("/api/messages/{}", id))
                .json(&serde_json::json!({ "body": body }))
        ).await
    }

    pub async fn poll_reply(&self, id: &str, timeout: u32) -> Result<PollResponse, Box<dyn Error>> {
        let poll_timeout = u64::from(timeout).saturating_add(30).max(120);
        let resp = self
            .request(Method::POST, &format!("/api/messages/{id}/poll"))
            .query(&[("timeout", timeout.to_string())])
            .timeout(Duration::from_secs(poll_timeout))
            .send()
            .await?;
        verified_message(Self::parse_response(resp).await?)
    }
}

fn verified_message(message: Message) -> Result<Message, Box<dyn Error>> {
    message_security::verify_message(&message)?;
    Ok(message)
}

#[cfg(test)]
#[path = "messages_tests.rs"]
mod tests;
