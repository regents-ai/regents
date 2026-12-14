use crate::client::FlightClient;
use serde_json::{json, Value};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const SESSION_CACHE_FILE: &str = "sessions.json";
const MAX_CACHED_SESSIONS: usize = 256;

/// Returns the default owner-only directory for persisting hook session -> work_unit_id mappings.
pub fn default_session_cache_dir() -> PathBuf {
    if let Ok(dir) = std::env::var("KF_HOOK_CACHE_DIR") {
        let trimmed = dir.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed);
        }
    }
    if let Ok(xdg) = std::env::var("XDG_CACHE_HOME") {
        let trimmed = xdg.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed).join("kf").join("hook-sessions");
        }
    }
    if let Ok(home) = std::env::var("HOME") {
        let trimmed = home.trim();
        if !trimmed.is_empty() {
            return PathBuf::from(trimmed)
                .join(".cache")
                .join("kf")
                .join("hook-sessions");
        }
    }
    std::env::temp_dir().join("kf-hook-sessions")
}

/// Extracts a stable session key from hook stdin JSON when continuity should be
/// tracked across hook invocations (Claude Code / Codex / Goose / OpenCode).
pub fn extract_session_key(harness: &str, stdin_raw: &str) -> Option<String> {
    let parsed: Value = serde_json::from_str(stdin_raw.trim()).ok()?;
    let candidate = if harness == "git" {
        parsed.get("session_id").and_then(|v| v.as_str())
    } else {
        parsed
            .get("session_id")
            .or_else(|| parsed.get("external_ref"))
            .and_then(|v| v.as_str())
    };
    candidate
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

fn session_cache_key(fleet_id: &str, session_id: &str) -> String {
    format!("{}::{}", fleet_id, session_id)
}

/// Loads a cached `work_unit_id` for `(fleet_id, session_id)` if present.
pub fn load_cached_work_unit_id(
    cache_dir: &Path,
    fleet_id: &str,
    session_id: &str,
) -> Option<String> {
    let path = cache_dir.join(SESSION_CACHE_FILE);
    let raw = fs::read_to_string(path).ok()?;
    let map = serde_json::from_str::<Value>(&raw).ok()?;
    let key = session_cache_key(fleet_id, session_id);
    let entry = map.get(&key)?;
    entry
        .as_str()
        .or_else(|| entry.get("work_unit_id").and_then(|v| v.as_str()))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

/// Atomically persists `(fleet_id, session_id) -> work_unit_id` into an
/// owner-only cache directory (`0700`) and file (`0600`).
pub fn save_cached_work_unit_id(
    cache_dir: &Path,
    fleet_id: &str,
    session_id: &str,
    work_unit_id: &str,
) -> Result<(), String> {
    let uid = work_unit_id.trim();
    if uid.is_empty() || session_id.trim().is_empty() {
        return Ok(());
    }

    fs::create_dir_all(cache_dir)
        .map_err(|e| format!("Failed to create hook cache dir {}: {}", cache_dir.display(), e))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(cache_dir, fs::Permissions::from_mode(0o700)).map_err(|e| {
            format!(
                "Failed to secure hook cache dir {}: {}",
                cache_dir.display(),
                e
            )
        })?;
    }

    let path = cache_dir.join(SESSION_CACHE_FILE);
    let mut entries = fs::read_to_string(&path)
        .ok()
        .and_then(|raw| serde_json::from_str::<Value>(&raw).ok())
        .and_then(|v| v.as_object().cloned())
        .unwrap_or_default();

    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);

    entries.insert(
        session_cache_key(fleet_id, session_id),
        json!({ "work_unit_id": uid, "updated_at_ms": now_ms }),
    );

    if entries.len() > MAX_CACHED_SESSIONS {
        let mut by_age: Vec<(String, u64)> = entries
            .iter()
            .map(|(k, v)| {
                let ts = v
                    .get("updated_at_ms")
                    .and_then(|n| n.as_u64())
                    .unwrap_or(0);
                (k.clone(), ts)
            })
            .collect();
        by_age.sort_by_key(|(_, ts)| *ts);
        let to_drop = entries.len().saturating_sub(MAX_CACHED_SESSIONS);
        for (old_key, _) in by_age.into_iter().take(to_drop) {
            entries.remove(&old_key);
        }
    }

    let serialized = serde_json::to_string_pretty(&Value::Object(entries))
        .map_err(|e| format!("Failed to serialize hook session cache: {}", e))?;

    let tmp_name = format!(
        ".{}.tmp.{}.{}",
        SESSION_CACHE_FILE,
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    );
    let tmp_path = cache_dir.join(tmp_name);

    let mut opts = OpenOptions::new();
    opts.create(true).write(true).truncate(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        opts.mode(0o600);
    }

    let mut file = opts
        .open(&tmp_path)
        .map_err(|e| format!("Failed to open temp hook cache {}: {}", tmp_path.display(), e))?;
    file.write_all(serialized.as_bytes())
        .and_then(|_| file.write_all(b"\n"))
        .and_then(|_| file.flush())
        .map_err(|e| format!("Failed to write hook cache {}: {}", tmp_path.display(), e))?;
    drop(file);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&tmp_path, fs::Permissions::from_mode(0o600)).map_err(|e| {
            format!(
                "Failed to secure hook cache file {}: {}",
                tmp_path.display(),
                e
            )
        })?;
    }

    fs::rename(&tmp_path, &path).map_err(|e| {
        let _ = fs::remove_file(&tmp_path);
        format!("Failed to persist hook cache {}: {}", path.display(), e)
    })?;

    Ok(())
}

/// Resolves the effective `work_unit_id` for a hook call:
/// 1. Explicit `--unit` / `--work-unit-id` / `KF_WORK_UNIT_ID` (when non-empty),
/// 2. `work_unit_id` embedded in stdin JSON,
/// 3. Locally cached `work_unit_id` for `(fleet_id, session_id)`.
pub fn resolve_hook_unit_id(
    explicit_unit: Option<&str>,
    harness: &str,
    stdin_raw: &str,
    fleet_id: &str,
    cache_dir: &Path,
) -> Option<String> {
    if let Some(uid) = explicit_unit.map(str::trim).filter(|s| !s.is_empty()) {
        return Some(uid.to_string());
    }

    if let Ok(parsed) = serde_json::from_str::<Value>(stdin_raw.trim()) {
        if let Some(uid) = parsed
            .get("work_unit_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            return Some(uid.to_string());
        }
    }

    let session_key = extract_session_key(harness, stdin_raw)?;
    load_cached_work_unit_id(cache_dir, fleet_id, &session_key)
}

/// Resolves work-unit continuity, sends the async hook payload to Flight Control,
/// and updates the owner-only local session cache when no explicit override was given.
pub fn execute_hook(
    client: &FlightClient,
    fleet_id: &str,
    harness: &str,
    stdin_raw: &str,
    explicit_unit: Option<&str>,
    project: Option<&str>,
    cache_dir: &Path,
) -> Result<Value, String> {
    let explicit = explicit_unit.map(str::trim).filter(|s| !s.is_empty());
    let resolved_unit = resolve_hook_unit_id(explicit, harness, stdin_raw, fleet_id, cache_dir);
    let payload = build_hook_payload(harness, stdin_raw, resolved_unit.as_deref(), project);
    let resp = client.ingest_hook(fleet_id, &payload)?;

    if explicit.is_none() {
        if let Some(session_key) = extract_session_key(harness, stdin_raw) {
            let returned_uid = resp
                .get("work_unit_id")
                .or_else(|| resp.get("work_unit").and_then(|u| u.get("id")))
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty());
            if let Some(uid) = returned_uid {
                let _ = save_cached_work_unit_id(cache_dir, fleet_id, &session_key, uid);
            }
        }
    }

    Ok(resp)
}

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
    use std::io::Read;
    use std::net::TcpListener;
    use std::sync::{Arc, Mutex};

    fn make_temp_cache(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("kf-hook-cache-{}-{}", name, nanos))
    }

    fn spawn_hook_mock_server(
        expected_requests: usize,
    ) -> (String, Arc<Mutex<Vec<Value>>>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind ephemeral port");
        let addr = listener.local_addr().unwrap();
        let captured: Arc<Mutex<Vec<Value>>> = Arc::new(Mutex::new(Vec::new()));
        let captured_bg = Arc::clone(&captured);

        std::thread::spawn(move || {
            for stream in listener.incoming().take(expected_requests) {
                let mut stream = stream.expect("accept");
                let mut buf = Vec::new();
                let mut chunk = [0u8; 4096];
                let mut header_end = None;
                let mut content_length = 0usize;

                loop {
                    let n = stream.read(&mut chunk).expect("read");
                    if n == 0 {
                        break;
                    }
                    buf.extend_from_slice(&chunk[..n]);
                    if header_end.is_none() {
                        if let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                            header_end = Some(pos + 4);
                            let headers = String::from_utf8_lossy(&buf[..pos]);
                            for line in headers.lines() {
                                if let Some((k, v)) = line.split_once(':') {
                                    if k.eq_ignore_ascii_case("content-length") {
                                        content_length = v.trim().parse().unwrap_or(0);
                                    }
                                }
                            }
                        }
                    }
                    if let Some(start) = header_end {
                        if buf.len() >= start + content_length {
                            break;
                        }
                    }
                }

                let start = header_end.unwrap_or(buf.len());
                let body_bytes = &buf[start..start.saturating_add(content_length).min(buf.len())];
                let body_val: Value =
                    serde_json::from_slice(body_bytes).unwrap_or_else(|_| json!({}));

                let resp_unit_id = body_val
                    .get("work_unit_id")
                    .and_then(|v| v.as_str())
                    .unwrap_or("wu-session-auto-1")
                    .to_string();

                captured_bg.lock().unwrap().push(body_val);

                let resp_body = json!({
                    "fleet_id": "pf_hook_test",
                    "work_unit_id": resp_unit_id,
                    "work_unit": { "id": resp_unit_id },
                    "steer_notes": []
                })
                .to_string();

                let wire = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    resp_body.len(),
                    resp_body
                );
                let _ = stream.write_all(wire.as_bytes());
                let _ = stream.flush();
            }
        });

        (format!("http://{}", addr), captured)
    }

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

    #[test]
    fn maintains_work_unit_continuity_via_owner_only_session_cache_and_honors_explicit_unit() {
        let cache_dir = make_temp_cache("continuity");
        let (base_url, captured) = spawn_hook_mock_server(4);
        let client = FlightClient::new(base_url, None, None, 2000);

        let ev1 = r#"{"hook_event_name":"PostToolUse","session_id":"claude-sess-99","tool_name":"Read"}"#;
        let ev2 = r#"{"hook_event_name":"PostToolUse","session_id":"claude-sess-99","tool_name":"Edit"}"#;
        let ev3 = r#"{"hook_event_name":"PostToolUse","session_id":"claude-sess-99","tool_name":"Bash"}"#;
        let ev4 = r#"{"hook_event_name":"Stop","session_id":"claude-sess-99"}"#;

        // 1. First event has no work_unit_id; server assigns wu-session-auto-1 and CLI caches it.
        let r1 = execute_hook(
            &client,
            "pf_hook_test",
            "claude-code",
            ev1,
            None,
            Some("general"),
            &cache_dir,
        )
        .unwrap();
        assert_eq!(r1["work_unit_id"], "wu-session-auto-1");

        // Verify owner-only permissions on cache directory (0700) and cache file (0600).
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let dir_mode = fs::metadata(&cache_dir).unwrap().permissions().mode() & 0o777;
            assert_eq!(dir_mode, 0o700, "cache dir must be owner-only 0700");
            let file_mode = fs::metadata(cache_dir.join(SESSION_CACHE_FILE))
                .unwrap()
                .permissions()
                .mode()
                & 0o777;
            assert_eq!(file_mode, 0o600, "cache file must be owner-only 0600");
        }

        // 2. Second consecutive event in the same session reuses cached work_unit_id automatically.
        let r2 = execute_hook(
            &client,
            "pf_hook_test",
            "claude-code",
            ev2,
            None,
            Some("general"),
            &cache_dir,
        )
        .unwrap();
        assert_eq!(r2["work_unit_id"], "wu-session-auto-1");

        // 3. Explicit KF_WORK_UNIT_ID / --unit override is honored and does NOT overwrite session cache.
        let r3 = execute_hook(
            &client,
            "pf_hook_test",
            "claude-code",
            ev3,
            Some("wu-explicit-override"),
            Some("general"),
            &cache_dir,
        )
        .unwrap();
        assert_eq!(r3["work_unit_id"], "wu-explicit-override");

        // 4. Subsequent call without explicit unit (or blank string) still resolves cached wu-session-auto-1.
        let r4 = execute_hook(
            &client,
            "pf_hook_test",
            "claude-code",
            ev4,
            Some("   "),
            Some("general"),
            &cache_dir,
        )
        .unwrap();
        assert_eq!(r4["work_unit_id"], "wu-session-auto-1");

        let sent = captured.lock().unwrap();
        assert_eq!(sent.len(), 4);
        assert!(sent[0].get("work_unit_id").is_none());
        assert_eq!(sent[0]["external_ref"], "claude-sess-99");
        assert_eq!(sent[1]["work_unit_id"], "wu-session-auto-1");
        assert_eq!(sent[1]["external_ref"], "claude-sess-99");
        assert_eq!(sent[2]["work_unit_id"], "wu-explicit-override");
        assert_eq!(sent[3]["work_unit_id"], "wu-session-auto-1");

        let _ = fs::remove_dir_all(&cache_dir);
    }
}
