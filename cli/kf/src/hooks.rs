use serde_json::{json, Value};

/// Builds a normalized Flight Control async hook payload from local harness
/// stdin JSON (Claude Code PostToolUse/Stop, Codex, Goose, or git post-commit).
///
/// Designed for zero-latency out-of-band telemetry: never intercepts LLM calls
/// and never fails a local developer workflow if stdin is partial or empty.
pub fn build_hook_payload(
    harness: &str,
    stdin_raw: &str,
    unit_id: Option<&str>,
    project: Option<&str>,
) -> Value {
    let parsed: Value = serde_json::from_str(stdin_raw.trim()).unwrap_or_else(|_| json!({}));

    let tool_name = parsed
        .get("tool_name")
        .or_else(|| parsed.get("tool"))
        .and_then(|v| v.as_str())
        .unwrap_or("");
    let hook_event = parsed
        .get("hook_event_name")
        .or_else(|| parsed.get("event"))
        .and_then(|v| v.as_str())
        .unwrap_or("heartbeat");

    let step = if !tool_name.is_empty() {
        format!("{}: {}", hook_event, tool_name)
    } else if let Some(s) = parsed.get("step").and_then(|v| v.as_str()) {
        s.to_string()
    } else if let Some(msg) = parsed.get("commit_message").and_then(|v| v.as_str()) {
        format!("commit: {}", msg)
    } else {
        hook_event.to_string()
    };

    let title = parsed
        .get("title")
        .or_else(|| parsed.get("session_title"))
        .and_then(|v| v.as_str())
        .map(|s| s.to_string())
        .unwrap_or_else(|| {
            if let Some(sid) = parsed.get("session_id").and_then(|v| v.as_str()) {
                let short = if sid.len() > 8 { &sid[..8] } else { sid };
                format!("{} session {}", harness, short)
            } else {
                format!("{}: {}", harness, step)
            }
        });

    let retry_delta = parsed
        .get("retry_delta")
        .and_then(|v| v.as_u64())
        .unwrap_or_else(|| {
            let is_err = parsed
                .get("tool_response")
                .and_then(|r| r.get("is_error"))
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            if is_err { 1 } else { 0 }
        });

    let cost_delta = parsed
        .get("cost_delta_micro_usdc")
        .and_then(|v| v.as_u64())
        .unwrap_or(0);

    let mut payload = json!({
        "harness": harness,
        "event": hook_event,
        "step": truncate(&step, 240),
        "title": truncate(&title, 180),
        "retry_delta": retry_delta,
        "cost_delta_micro_usdc": cost_delta,
        "project": project.unwrap_or("general")
    });

    if let Some(uid) = unit_id.or_else(|| parsed.get("work_unit_id").and_then(|v| v.as_str())) {
        if !uid.trim().is_empty() {
            payload["work_unit_id"] = json!(uid.trim());
        }
    }

    if let Some(ext) = parsed
        .get("external_ref")
        .or_else(|| parsed.get("session_id"))
        .or_else(|| parsed.get("commit_sha"))
        .and_then(|v| v.as_str())
    {
        payload["external_ref"] = json!(ext);
    }

    payload
}

/// Formats pending human `steer_notes` returned by the Flight Control hook API
/// so Claude Code / Codex hooks can inject them directly into the next turn.
pub fn format_steer_notes(response: &Value) -> Option<String> {
    let notes = response.get("steer_notes")?.as_array()?;
    if notes.is_empty() {
        return None;
    }

    let mut lines = vec!["[Keyfleet Flight Control — Live Steer Notes]".to_string()];
    for item in notes {
        let note = item
            .get("note")
            .and_then(|v| v.as_str())
            .unwrap_or_default()
            .trim();
        if !note.is_empty() {
            let by = item.get("by").and_then(|v| v.as_str()).unwrap_or("owner");
            lines.push(format!("- ({}) {}", by, note));
        }
    }

    if lines.len() == 1 {
        None
    } else {
        Some(lines.join("\n"))
    }
}

fn truncate(s: &str, max: usize) -> String {
    s.chars().take(max).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_claude_code_post_tool_use_with_error_retry() {
        let raw = r#"{"hook_event_name":"PostToolUse","session_id":"abc123456789","tool_name":"Bash","tool_response":{"is_error":true}}"#;
        let payload = build_hook_payload("claude-code", raw, None, Some("general"));
        assert_eq!(payload["harness"], "claude-code");
        assert_eq!(payload["step"], "PostToolUse: Bash");
        assert_eq!(payload["title"], "claude-code session abc12345");
        assert_eq!(payload["retry_delta"], 1);
        assert_eq!(payload["external_ref"], "abc123456789");
    }

    #[test]
    fn formats_steer_notes_for_stdout_injection() {
        let resp = json!({
            "steer_notes": [
                {"by": "human:1", "note": "Keep provider latency at 0ms — no inline proxy."}
            ]
        });
        let out = format_steer_notes(&resp).expect("should emit steer notes");
        assert!(out.contains("Keyfleet Flight Control"));
        assert!(out.contains("0ms"));
    }

    #[test]
    fn handles_empty_stdin_gracefully() {
        let payload = build_hook_payload("codex", "", Some("wu-123"), None);
        assert_eq!(payload["work_unit_id"], "wu-123");
        assert_eq!(payload["step"], "heartbeat");
        assert_eq!(payload["retry_delta"], 0);
    }
}
