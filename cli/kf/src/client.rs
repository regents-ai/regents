use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::io::{BufRead, BufReader};
use std::path::PathBuf;
use std::time::Duration;

#[derive(Debug, Clone)]
pub struct FlightClient {
    pub base_url: String,
    pub bearer_token: Option<String>,
    pub siwa_receipt: Option<String>,
    pub timeout: Duration,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct RadarSnapshot {
    pub fleet_id: String,
    #[serde(default)]
    pub counts: RadarCounts,
    #[serde(default)]
    pub work_units: Vec<WorkUnit>,
    #[serde(default)]
    pub decisions: Vec<Decision>,
    #[serde(default)]
    pub dead_ends: Vec<DeadEnd>,
    #[serde(default)]
    pub relay_events: Vec<Value>,
}

#[derive(Debug, Clone, Default, Deserialize, Serialize)]
pub struct RadarCounts {
    #[serde(default)]
    pub total: usize,
    #[serde(default)]
    pub active_leases: usize,
    #[serde(default)]
    pub open_decisions: usize,
    #[serde(default)]
    pub in_review: usize,
    #[serde(default)]
    pub needs_approval: usize,
    #[serde(default)]
    pub stuck_loops: usize,
    #[serde(default)]
    pub shipped: usize,
    #[serde(default)]
    pub dead_ends: usize,
    #[serde(default)]
    pub ephemeral: usize,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct WorkUnit {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub summary: Option<String>,
    #[serde(default = "default_mode")]
    pub mode: String,
    #[serde(default = "default_scale")]
    pub scale: String,
    #[serde(default = "default_stage")]
    pub stage: String,
    #[serde(default)]
    pub project: Option<String>,
    #[serde(default)]
    pub lease_holder_name: Option<String>,
    #[serde(default)]
    pub lease_expires_at: Option<String>,
    #[serde(default)]
    pub current_step: Option<String>,
    #[serde(default)]
    pub retry_count: u64,
    #[serde(default)]
    pub estimated_cost_micro_usdc: u64,
    #[serde(default)]
    pub depends_on_ids: Vec<String>,
    #[serde(default)]
    pub reviewer_name: Option<String>,
    #[serde(default)]
    pub verdict: Option<String>,
}

fn default_mode() -> String {
    "build".to_string()
}

fn default_scale() -> String {
    "durable".to_string()
}

fn default_stage() -> String {
    "plan".to_string()
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct Decision {
    pub id: String,
    #[serde(default)]
    pub work_unit_id: Option<String>,
    #[serde(default)]
    pub kind: String,
    pub question: String,
    #[serde(default)]
    pub requested_by_name: Option<String>,
    #[serde(default)]
    pub options: Vec<DecisionOption>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct DecisionOption {
    pub id: String,
    pub label: String,
    #[serde(default)]
    pub summary: Option<String>,
    #[serde(default)]
    pub recommended: bool,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct DeadEnd {
    pub id: String,
    pub title: String,
    #[serde(default)]
    pub dead_end_reason: Option<String>,
}

impl FlightClient {
    pub fn new(
        base_url: String,
        bearer_token: Option<String>,
        siwa_receipt: Option<String>,
        timeout_ms: u64,
    ) -> Self {
        let resolved_receipt = siwa_receipt.or_else(load_siwa_receipt_from_env);
        Self {
            base_url: base_url.trim_end_matches('/').to_string(),
            bearer_token,
            siwa_receipt: resolved_receipt,
            timeout: Duration::from_millis(timeout_ms),
        }
    }

    fn agent(&self) -> ureq::Agent {
        let config = ureq::Agent::config_builder()
            .timeout_global(Some(self.timeout))
            .http_status_as_error(false)
            .build();
        ureq::Agent::new_with_config(config)
    }

    fn apply_headers<B>(&self, mut req: ureq::RequestBuilder<B>) -> ureq::RequestBuilder<B> {
        req = req.header("Accept", "application/json");
        if let Some(ref token) = self.bearer_token {
            req = req.header("Authorization", format!("Bearer {}", token));
        }
        if let Some(ref receipt) = self.siwa_receipt {
            req = req.header("X-SIWA-Receipt", receipt);
        }
        req
    }

    pub fn get_json(&self, path: &str) -> Result<Value, String> {
        let url = format!("{}{}", self.base_url, path);
        let agent = self.agent();
        let req = self.apply_headers(agent.get(&url));
        let mut resp = req.call().map_err(|e| format!("HTTP error: {}", e))?;
        parse_response(&mut resp)
    }

    pub fn post_json(&self, path: &str, body: &Value) -> Result<Value, String> {
        let url = format!("{}{}", self.base_url, path);
        let agent = self.agent();
        let req = self.apply_headers(agent.post(&url));
        let mut resp = req
            .send_json(body)
            .map_err(|e| format!("HTTP error: {}", e))?;
        parse_response(&mut resp)
    }

    pub fn radar(&self, fleet_id: &str, _include_ephemeral: bool) -> Result<RadarSnapshot, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/flight/radar", fleet_id);
        let val = self.get_json(&path)?;
        serde_json::from_value(val).map_err(|e| format!("Failed to parse radar payload: {}", e))
    }

    pub fn spawn_unit(&self, fleet_id: &str, body: &Value, via_board: bool) -> Result<Value, String> {
        let path = if via_board {
            format!("/api/v1/keyfleet/agent/fleets/{}/bridges/board/threads", fleet_id)
        } else {
            format!("/api/v1/keyfleet/agent/fleets/{}/flight/units", fleet_id)
        };
        self.post_json(&path, body)
    }

    pub fn claim_unit(&self, fleet_id: &str, unit_id: &str, ttl_seconds: u64, step: Option<&str>) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/claim",
            fleet_id, unit_id
        );
        let mut body = json!({ "ttl_seconds": ttl_seconds });
        if let Some(s) = step {
            body["current_step"] = json!(s);
        }
        self.post_json(&path, &body)
    }

    pub fn heartbeat(
        &self,
        fleet_id: &str,
        unit_id: &str,
        ttl_seconds: Option<u64>,
        step: Option<&str>,
        retry_delta: u64,
        cost_delta: u64,
    ) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/heartbeat",
            fleet_id, unit_id
        );
        let mut body = json!({
            "retry_delta": retry_delta,
            "cost_delta_micro_usdc": cost_delta
        });
        if let Some(ttl) = ttl_seconds {
            body["ttl_seconds"] = json!(ttl);
        }
        if let Some(s) = step {
            body["current_step"] = json!(s);
        }
        self.post_json(&path, &body)
    }

    pub fn open_decision(&self, fleet_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/flight/decisions", fleet_id);
        self.post_json(&path, body)
    }

    pub fn answer_decision(
        &self,
        fleet_id: &str,
        decision_id: &str,
        chosen_option_id: &str,
        steer_note: Option<&str>,
    ) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/decisions/{}/answer",
            fleet_id, decision_id
        );
        let mut body = json!({ "chosen_option_id": chosen_option_id });
        if let Some(note) = steer_note {
            if !note.trim().is_empty() {
                body["steer_note"] = json!(note.trim());
            }
        }
        self.post_json(&path, &body)
    }

    pub fn submit_unit(&self, fleet_id: &str, unit_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/submit",
            fleet_id, unit_id
        );
        self.post_json(&path, body)
    }

    pub fn review_unit(&self, fleet_id: &str, unit_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/review",
            fleet_id, unit_id
        );
        self.post_json(&path, body)
    }

    pub fn mark_dead_end(&self, fleet_id: &str, unit_id: &str, reason: &str) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/dead_end",
            fleet_id, unit_id
        );
        self.post_json(&path, &json!({ "reason": reason }))
    }

    pub fn wait(&self, fleet_id: &str, topic: Option<&str>, timeout_ms: u64) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/flight/wait", fleet_id);
        let mut body = json!({ "timeout_ms": timeout_ms });
        if let Some(t) = topic {
            body["topic"] = json!(t);
        }
        self.post_json(&path, &body)
    }

    pub fn ingest_hook(&self, fleet_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/flight/hooks", fleet_id);
        self.post_json(&path, body)
    }

    pub fn pr_bundle(&self, fleet_id: &str, unit_id: &str) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/pr_bundle",
            fleet_id, unit_id
        );
        self.get_json(&path)
    }

    pub fn board_threads(&self, fleet_id: &str) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/bridges/board/threads", fleet_id);
        self.get_json(&path)
    }

    pub fn board_channels(&self, fleet_id: &str) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/bridges/board/channels", fleet_id);
        self.get_json(&path)
    }

    pub fn buzz_events(&self, fleet_id: &str) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/bridges/buzz/events", fleet_id);
        self.get_json(&path)
    }

    pub fn fanout(&self, fleet_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!("/api/v1/keyfleet/agent/fleets/{}/flight/fanout", fleet_id);
        self.post_json(&path, body)
    }

    pub fn set_gate_policy(&self, fleet_id: &str, unit_id: &str, body: &Value) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/gate_policy",
            fleet_id, unit_id
        );
        self.post_json(&path, body)
    }

    pub fn sync_graph(&self, fleet_id: &str, unit_id: &str) -> Result<Value, String> {
        let path = format!(
            "/api/v1/keyfleet/agent/fleets/{}/flight/units/{}/sync_graph",
            fleet_id, unit_id
        );
        self.post_json(&path, &json!({}))
    }

    /// Streams live Server-Sent Events (SSE) from `/flight/stream` and invokes
    /// `on_event(event_name, data_json)` on every pushed frame.
    pub fn stream_sse<F>(&self, fleet_id: &str, max_events: Option<usize>, mut on_event: F) -> Result<(), String>
    where
        F: FnMut(&str, &str) -> bool,
    {
        let mut url = format!(
            "{}/api/v1/keyfleet/agent/fleets/{}/flight/stream",
            self.base_url, fleet_id
        );
        if let Some(max) = max_events {
            url.push_str(&format!("?max_events={}", max));
        }

        let config = ureq::Agent::config_builder()
            .http_status_as_error(false)
            .build();
        let agent = ureq::Agent::new_with_config(config);
        let mut req = agent.get(&url).header("Accept", "text/event-stream");
        if let Some(ref token) = self.bearer_token {
            req = req.header("Authorization", format!("Bearer {}", token));
        }
        if let Some(ref receipt) = self.siwa_receipt {
            req = req.header("X-SIWA-Receipt", receipt);
        }

        let mut resp = req.call().map_err(|e| format!("SSE connect error: {}", e))?;
        let status = resp.status().as_u16();
        if !(200..300).contains(&status) {
            return Err(format!("SSE HTTP {}", status));
        }

        let reader = BufReader::new(resp.body_mut().as_reader());
        let mut current_event = "message".to_string();
        let mut data_lines: Vec<String> = Vec::new();
        let mut seen = 0usize;

        for line_res in reader.lines() {
            let line = match line_res {
                Ok(l) => l,
                Err(_) => break,
            };
            if line.starts_with(':') {
                continue;
            }
            if let Some(ev) = line.strip_prefix("event:") {
                current_event = ev.trim().to_string();
            } else if let Some(d) = line.strip_prefix("data:") {
                data_lines.push(d.trim().to_string());
            } else if line.is_empty() && !data_lines.is_empty() {
                let payload = data_lines.join("\n");
                data_lines.clear();
                seen += 1;
                if !on_event(&current_event, &payload) {
                    break;
                }
                if let Some(limit) = max_events {
                    if seen >= limit {
                        break;
                    }
                }
                current_event = "message".to_string();
            }
        }

        Ok(())
    }
}

fn load_siwa_receipt_from_env() -> Option<String> {
    let base = std::env::var("SIWA_AGENT_HOME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            std::env::var("HOME")
                .ok()
                .map(|h| PathBuf::from(h).join(".siwa-agent"))
        })?;
    let receipt_path = base.join("receipt.json");
    let raw = std::fs::read_to_string(receipt_path).ok()?;
    let val: Value = serde_json::from_str(&raw).ok()?;
    val.get("receipt")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string())
        .or_else(|| {
            let trimmed = raw.trim();
            if trimmed.starts_with('{') { None } else { Some(trimmed.to_string()) }
        })
}

fn parse_response(resp: &mut ureq::http::Response<ureq::Body>) -> Result<Value, String> {
    let status = resp.status().as_u16();
    let text = resp
        .body_mut()
        .read_to_string()
        .unwrap_or_else(|_| "{}".to_string());
    let parsed: Value = serde_json::from_str(&text).unwrap_or_else(|_| json!({ "raw": text }));

    if (200..300).contains(&status) {
        Ok(parsed)
    } else {
        let code = parsed
            .get("error")
            .and_then(|v| v.get("code").and_then(|c| c.as_str()).or_else(|| v.as_str()))
            .unwrap_or("request_failed");
        let message = parsed
            .get("error")
            .and_then(|v| v.get("message").and_then(|m| m.as_str()))
            .or_else(|| parsed.get("message").and_then(|v| v.as_str()))
            .unwrap_or(&text);
        Err(format!("HTTP {} ({}): {}", status, code, message))
    }
}
