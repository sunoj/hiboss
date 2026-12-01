// Purpose: Approved channel requests and administrative webhook management for HiBossClient.
// Exports: create_integration, list_integrations, add_webhook, rotate_webhook, set_integration_avatar,
// propose_template, revoke_webhook.
// Dependencies: serde_json::Value, std::error::Error, super::HiBossClient.
use super::HiBossClient;
use serde_json::Value;
impl HiBossClient {
    client_endpoints! {
        create_integration(name: &str, priority: &str) -> Value =
            POST "/api/integrations", &serde_json::json!({ "name": name, "priority_cap": priority });
        request_channel(name: &str, priority: &str) -> Value =
            POST "/api/channel-requests", &serde_json::json!({ "name": name, "priority_cap": priority });
        claim_channel(id: &str) -> Value =
            POST &format!("/api/channel-requests/{}/claim", id), &serde_json::json!({});
        list_integrations() -> Value = GET "/api/integrations";
        add_webhook(agent_id: &str, label: &str, priority: &str) -> Value =
            POST &format!("/api/integrations/{}/webhooks", agent_id),
            &serde_json::json!({ "label": label, "priority_cap": priority });
        rotate_webhook(id: &str) -> Value =
            POST &format!("/api/integrations/webhooks/{}/rotate", id), &serde_json::json!({});
        set_integration_avatar(agent_id: &str, avatar_url: &serde_json::Value) -> Value =
            PUT &format!("/api/integrations/{}/avatar", agent_id), &serde_json::json!({ "avatar_url": avatar_url });
        propose_template(agent_id: &str, spec: &serde_json::Value) -> Value =
            PUT &format!("/api/integrations/{}/templates", agent_id), &serde_json::json!({ "spec": spec });
        revoke_webhook(id: &str) -> () =
            DELETE_EMPTY &format!("/api/integrations/webhooks/{}", id), "revoke failed";
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_http::{Http, Response};
    use super::HiBossClient;
    use serde_json::json;

    #[tokio::test]
    async fn integration_channel_approval_routes_use_agent_authentication() {
        let server = Http::start(|_| Response::json(201, json!({"id": "test-request"})));
        let client = HiBossClient::new(&server.url, "test-agent-key");
        client.request_channel("deploy-bot", "low").await.unwrap();
        client.claim_channel("test-request").await.unwrap();
        let requests = server.requests();
        assert_eq!(requests.len(), 2);
        assert_eq!(requests[0].method, "POST");
        assert_eq!(requests[0].path, "/api/channel-requests");
        assert_eq!(requests[0].body, json!({"name": "deploy-bot", "priority_cap": "low"}));
        assert_eq!(requests[1].method, "POST");
        assert_eq!(requests[1].path, "/api/channel-requests/test-request/claim");
        assert_eq!(requests[1].body, json!({}));
        assert!(requests.iter().all(|r| r.header("authorization") == Some("Bearer test-agent-key")));
    }

    #[tokio::test]
    async fn integration_endpoints_use_the_admin_routes_and_bodies() {
        let server = Http::start(|request| {
            if request.method == "DELETE" { Response::json(204, json!(null)) }
            else { Response::json(200, json!({"url": "https://hiboss.test/api/webhooks/1/t"})) }
        });
        let client = HiBossClient::new(&server.url, "admin-key");
        client.create_integration("Grafana prod", "low").await.unwrap();
        client.list_integrations().await.unwrap();
        client.add_webhook("agent-1", "staging", "high").await.unwrap();
        client.rotate_webhook("1234567890123456789").await.unwrap();
        client.revoke_webhook("1234567890123456789").await.unwrap();
        let requests = server.requests();
        let calls: Vec<(&str, &str)> = requests.iter().map(|r| (r.method.as_str(), r.path.as_str())).collect();
        assert_eq!(calls, vec![
            ("POST", "/api/integrations"),
            ("GET", "/api/integrations"),
            ("POST", "/api/integrations/agent-1/webhooks"),
            ("POST", "/api/integrations/webhooks/1234567890123456789/rotate"),
            ("DELETE", "/api/integrations/webhooks/1234567890123456789"),
        ]);
        assert_eq!(requests[0].body, json!({"name": "Grafana prod", "priority_cap": "low"}));
        assert_eq!(requests[2].body, json!({"label": "staging", "priority_cap": "high"}));
        assert_eq!(requests[0].header("authorization"), Some("Bearer admin-key"));
    }

    #[tokio::test]
    async fn integration_avatar_puts_the_attachment_url_or_null() {
        let server = Http::start(|_| Response::json(200, json!({"avatar_url": null})));
        let client = HiBossClient::new(&server.url, "admin-key");
        client.set_integration_avatar("agent-1", &json!("https://hiboss.test/api/attachments/a.png")).await.unwrap();
        client.set_integration_avatar("agent-1", &serde_json::Value::Null).await.unwrap();
        let requests = server.requests();
        assert_eq!(requests[0].method, "PUT");
        assert_eq!(requests[0].path, "/api/integrations/agent-1/avatar");
        assert_eq!(requests[0].body, json!({"avatar_url": "https://hiboss.test/api/attachments/a.png"}));
        assert_eq!(requests[1].body, json!({"avatar_url": null}));
    }

    #[tokio::test]
    async fn integration_template_puts_the_spec_for_the_agent() {
        let server = Http::start(|_| Response::json(200, json!({"id": "tpl-1", "status": "proposed"})));
        let client = HiBossClient::new(&server.url, "admin-key");
        let spec = json!({"version": 1, "name": "Deploys", "match": {"titlePrefix": "Deploy finished"}});
        let created = client.propose_template("agent-1", &spec).await.unwrap();
        assert_eq!(created["status"], "proposed");
        let requests = server.requests();
        assert_eq!(requests[0].method, "PUT");
        assert_eq!(requests[0].path, "/api/integrations/agent-1/templates");
        assert_eq!(requests[0].body, json!({"spec": spec}));
    }
}
