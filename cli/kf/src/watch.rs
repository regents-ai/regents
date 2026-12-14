use crate::client::{FlightClient, WorkUnit};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::process::Command;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const DEFAULT_CHILD_POLL_INTERVAL: Duration = Duration::from_millis(200);

/// Computes the periodic heartbeat renewal interval for a claimed work unit:
/// `max(ttl / 3, 5s)`, bounded strictly below `ttl_seconds` when `ttl_seconds > 1`.
pub fn default_heartbeat_interval(ttl_seconds: u64) -> Duration {
    let secs = (ttl_seconds / 3).max(5);
    if ttl_seconds > 1 {
        Duration::from_secs(secs.min(ttl_seconds - 1))
    } else {
        Duration::from_secs(1)
    }
}

/// Returns all claimable work-unit candidates in snapshot order.
///
/// Canonical recoverable eligibility:
/// - Stage is `"plan"` or `"execute"` (excluding `"review"`, `"approve"`,
///   `"shipped"`, `"dead_end"`, and `"canceled"`).
/// - Lease is unleased or expired.
/// - Mode matches optional filter.
/// - No dependency present in the snapshot is known to be unshipped.
pub fn eligible_candidates<'a>(
    units: &'a [WorkUnit],
    mode: Option<&str>,
    now: SystemTime,
) -> Vec<&'a WorkUnit> {
    let non_shipped_ids: HashSet<&str> = units
        .iter()
        .filter(|u| u.stage != "shipped")
        .map(|u| u.id.as_str())
        .collect();

    units
        .iter()
        .filter(|u| {
            matches!(u.stage.as_str(), "plan" | "execute")
                && mode.map(|m| u.mode == m).unwrap_or(true)
                && is_lease_available(u, now)
                && !u
                    .depends_on_ids
                    .iter()
                    .any(|dep| non_shipped_ids.contains(dep.as_str()))
        })
        .collect()
}

fn is_lease_available(u: &WorkUnit, now: SystemTime) -> bool {
    let has_holder = u
        .lease_holder_name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .is_some()
        || u.lease_holder_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .is_some();

    if !has_holder {
        return true;
    }

    if let Some(remaining) = u.lease_remaining_seconds {
        if remaining > 0 {
            return false;
        }
        return u.lease_expires_at.is_some();
    }

    if let Some(ref expires_at) = u.lease_expires_at {
        if let Some(exp_time) = parse_rfc3339_utc(expires_at) {
            return exp_time <= now;
        }
    }

    false
}

fn is_lease_lost_error(err: &str) -> bool {
    err.contains("HTTP 403")
        || err.contains("HTTP 404")
        || err.contains("HTTP 409")
        || err.contains("lease_mismatch")
        || err.contains("task_claimed")
        || err.contains("work_unit_not_found")
}

/// Runtime configuration for the local `kf watch` worker loop.
#[derive(Debug, Clone)]
pub struct WatchConfig<'a> {
    pub fleet_id: &'a str,
    pub mode: Option<&'a str>,
    pub exec_cmd: &'a str,
    pub ttl_seconds: u64,
    pub once: bool,
    pub poll_ms: u64,
    pub heartbeat_interval: Duration,
    pub child_poll_interval: Duration,
}

/// Local worker loop: finds a claimable `plan` or abandoned `execute` WorkUnit
/// matching `mode`, tries candidates in order until an atomic claim succeeds,
/// supervises `exec_cmd` while periodically renewing its lease via heartbeat,
/// and submits a deterministic verification receipt on completion.
pub fn run_watch(
    client: &FlightClient,
    fleet_id: &str,
    mode: Option<&str>,
    exec_cmd: &str,
    ttl_seconds: u64,
    once: bool,
    poll_ms: u64,
) -> Result<(), String> {
    let config = WatchConfig {
        fleet_id,
        mode,
        exec_cmd,
        ttl_seconds,
        once,
        poll_ms,
        heartbeat_interval: default_heartbeat_interval(ttl_seconds),
        child_poll_interval: DEFAULT_CHILD_POLL_INTERVAL,
    };
    run_watch_with_config(client, &config)
}

pub fn run_watch_with_config(client: &FlightClient, config: &WatchConfig<'_>) -> Result<(), String> {
    loop {
        let snap = client.radar(config.fleet_id, true)?;
        let candidates = eligible_candidates(&snap.work_units, config.mode, SystemTime::now());
        let mut claimed_any = false;

        for unit in candidates {
            match client.claim_unit(
                config.fleet_id,
                &unit.id,
                config.ttl_seconds,
                Some("starting local worker"),
            ) {
                Ok(claim_resp) => {
                    claimed_any = true;
                    execute_and_submit(client, config, unit, &claim_resp)?;
                    break;
                }
                Err(err) => {
                    eprintln!("[kf watch] claim skipped ({}): {}", unit.id, err);
                }
            }
        }

        if !claimed_any && config.once {
            eprintln!("[kf watch] no claimable work units available.");
            return Ok(());
        }

        if config.once {
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(config.poll_ms.max(500)));
    }
}

fn execute_and_submit(
    client: &FlightClient,
    config: &WatchConfig<'_>,
    unit: &WorkUnit,
    claim_resp: &Value,
) -> Result<(), String> {
    let dead_ends_json = serde_json::to_string(claim_resp.get("dead_ends").unwrap_or(&json!([])))
        .unwrap_or_else(|_| "[]".to_string());
    let steer_json = serde_json::to_string(claim_resp.get("steer_notes").unwrap_or(&json!([])))
        .unwrap_or_else(|_| "[]".to_string());

    eprintln!("[kf watch] claimed {} ({})", unit.id, unit.title);
    let started = Instant::now();
    let mut child = Command::new("sh")
        .args(["-c", config.exec_cmd])
        .env("KF_FLEET_ID", config.fleet_id)
        .env("KF_WORK_UNIT_ID", &unit.id)
        .env("KF_WORK_UNIT_TITLE", &unit.title)
        .env("KF_DEAD_ENDS_JSON", &dead_ends_json)
        .env("KF_STEER_NOTES_JSON", &steer_json)
        .spawn()
        .map_err(|e| format!("Failed to spawn exec command: {}", e))?;

    let mut last_heartbeat_attempt = started;
    let mut last_heartbeat_ok = started;
    let mut heartbeat_failures: u32 = 0;
    let lease_ttl = Duration::from_secs(config.ttl_seconds.max(1));

    let status = loop {
        match child.try_wait() {
            Ok(Some(exit_status)) => break exit_status,
            Ok(None) => {
                if last_heartbeat_attempt.elapsed() >= config.heartbeat_interval {
                    match client.heartbeat(
                        config.fleet_id,
                        &unit.id,
                        Some(config.ttl_seconds),
                        Some("running local worker"),
                        0,
                        0,
                    ) {
                        Ok(_) => {
                            let now = Instant::now();
                            last_heartbeat_ok = now;
                            last_heartbeat_attempt = now;
                            heartbeat_failures = 0;
                        }
                        Err(err) => {
                            heartbeat_failures += 1;
                            last_heartbeat_attempt = Instant::now();
                            eprintln!(
                                "[kf watch] heartbeat failed for {} (attempt {}): {}",
                                unit.id, heartbeat_failures, err
                            );
                            if is_lease_lost_error(&err) || last_heartbeat_ok.elapsed() >= lease_ttl
                            {
                                let _ = child.kill();
                                let _ = child.wait();
                                return Err(format!(
                                    "Lease lost for work unit {} while executing local worker: {}",
                                    unit.id, err
                                ));
                            }
                        }
                    }
                }

                let until_next_hb =
                    config.heartbeat_interval.saturating_sub(last_heartbeat_attempt.elapsed());
                let sleep_for = config
                    .child_poll_interval
                    .min(until_next_hb)
                    .max(Duration::from_millis(5));
                std::thread::sleep(sleep_for);
            }
            Err(e) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(format!("Failed waiting on exec command: {}", e));
            }
        }
    };

    let elapsed_ms = started.elapsed().as_millis() as u64;
    let code = status.code().unwrap_or(-1);
    let receipt = json!({
        "command": config.exec_cmd,
        "exit_code": code,
        "duration_ms": elapsed_ms,
        "tests_passed": status.success()
    });

    let submit_body = json!({
        "summary": format!("Local worker exited with code {} in {}ms", code, elapsed_ms),
        "verification_receipt": receipt
    });
    let submitted = client.submit_unit(config.fleet_id, &unit.id, &submit_body)?;
    println!(
        "{}",
        serde_json::to_string_pretty(&submitted).unwrap_or_default()
    );
    Ok(())
}

/// Parses an RFC 3339 / ISO 8601 timestamp (e.g. `2026-12-13T19:48:33.123456Z`
/// or `2026-12-13T19:48:33+00:00`) into a `SystemTime`.
fn parse_rfc3339_utc(ts: &str) -> Option<SystemTime> {
    let s = ts.trim();
    let sep = s.find(['T', 't', ' '])?;
    let date_part = &s[..sep];
    let rest = &s[sep + 1..];

    let mut date_it = date_part.split('-');
    let year: i64 = date_it.next()?.parse().ok()?;
    let month: u32 = date_it.next()?.parse().ok()?;
    let day: u32 = date_it.next()?.parse().ok()?;
    if date_it.next().is_some() || !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return None;
    }

    let (time_and_frac, offset_secs): (&str, i64) = if let Some(stripped) =
        rest.strip_suffix('Z').or_else(|| rest.strip_suffix('z'))
    {
        (stripped, 0)
    } else {
        let tz_pos = rest.rfind(['+', '-'])?;
        let sign = if &rest[tz_pos..tz_pos + 1] == "+" {
            1
        } else {
            -1
        };
        let tz = &rest[tz_pos + 1..];
        let (hh, mm) = tz.split_once(':')?;
        let tz_h: i64 = hh.parse().ok()?;
        let tz_m: i64 = mm.parse().ok()?;
        if !(0..=23).contains(&tz_h) || !(0..=59).contains(&tz_m) {
            return None;
        }
        (&rest[..tz_pos], sign * (tz_h * 3600 + tz_m * 60))
    };

    let (hms, frac_nanos): (&str, u32) = match time_and_frac.split_once('.') {
        Some((t, frac)) => {
            let digits: String = frac.chars().take(9).collect();
            if digits.is_empty() || !digits.chars().all(|c| c.is_ascii_digit()) {
                return None;
            }
            let padded = format!("{:0<9}", digits);
            (t, padded.parse().ok()?)
        }
        None => (time_and_frac, 0),
    };

    let mut time_it = hms.split(':');
    let hour: i64 = time_it.next()?.parse().ok()?;
    let minute: i64 = time_it.next()?.parse().ok()?;
    let second: i64 = time_it.next()?.parse().ok()?;
    if time_it.next().is_some()
        || !(0..=23).contains(&hour)
        || !(0..=59).contains(&minute)
        || !(0..=60).contains(&second)
    {
        return None;
    }

    let days = days_from_civil(year, month, day);
    let unix_secs = days * 86_400 + hour * 3600 + minute * 60 + second - offset_secs;
    if unix_secs >= 0 {
        Some(UNIX_EPOCH + Duration::new(unix_secs as u64, frac_nanos))
    } else {
        UNIX_EPOCH.checked_sub(Duration::new(unix_secs.unsigned_abs(), 0))
    }
}

fn days_from_civil(year: i64, month: u32, day: u32) -> i64 {
    let y = year - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = (y - era * 400) as u64;
    let m = month as u64;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + (day as u64) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + (doe as i64) - 719_468
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::{Arc, Mutex};

    fn unit(
        id: &str,
        stage: &str,
        mode: &str,
        lease_holder: Option<&str>,
        lease_expires_at: Option<&str>,
        lease_remaining_seconds: Option<u64>,
        depends_on: Vec<&str>,
    ) -> WorkUnit {
        WorkUnit {
            id: id.to_string(),
            title: format!("Unit {}", id),
            summary: None,
            mode: mode.to_string(),
            scale: "durable".to_string(),
            stage: stage.to_string(),
            project: Some("general".to_string()),
            lease_holder_id: lease_holder.map(|h| format!("agent:{}", h)),
            lease_holder_name: lease_holder.map(str::to_string),
            lease_expires_at: lease_expires_at.map(str::to_string),
            lease_remaining_seconds,
            current_step: None,
            retry_count: 0,
            estimated_cost_micro_usdc: 0,
            depends_on_ids: depends_on.into_iter().map(str::to_string).collect(),
            reviewer_name: None,
            verdict: None,
        }
    }

    fn spawn_mock_flight_server<F>(handler: F) -> String
    where
        F: Fn(&str, &Value) -> (u16, Value) + Send + 'static,
    {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind ephemeral port");
        let addr = listener.local_addr().unwrap();

        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let mut stream = stream;
                let mut buf = Vec::new();
                let mut chunk = [0u8; 4096];
                let mut header_end = None;
                let mut content_length = 0usize;

                loop {
                    match stream.read(&mut chunk) {
                        Ok(0) | Err(_) => break,
                        Ok(n) => {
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
                    }
                }

                let start = header_end.unwrap_or(buf.len());
                let head = String::from_utf8_lossy(&buf[..start]);
                let request_line = head.lines().next().unwrap_or_default();
                let path = request_line.split_whitespace().nth(1).unwrap_or_default();
                let body_bytes = &buf[start..start.saturating_add(content_length).min(buf.len())];
                let body_val: Value =
                    serde_json::from_slice(body_bytes).unwrap_or_else(|_| json!({}));

                let (status, resp_val) = handler(path, &body_val);
                let resp_text = resp_val.to_string();
                let reason = match status {
                    200 => "OK",
                    403 => "Forbidden",
                    404 => "Not Found",
                    409 => "Conflict",
                    _ => "Error",
                };
                let wire = format!(
                    "HTTP/1.1 {} {}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    status,
                    reason,
                    resp_text.len(),
                    resp_text
                );
                let _ = stream.write_all(wire.as_bytes());
                let _ = stream.flush();
            }
        });

        format!("http://{}", addr)
    }

    #[test]
    fn eligible_candidates_recovers_abandoned_execute_and_excludes_terminal_or_verification_stages() {
        let now = parse_rfc3339_utc("2026-12-13T20:00:00Z").unwrap();
        let units = vec![
            // Blocked newest-first verifier (depends on branch-1 which is not shipped)
            unit("verifier-1", "plan", "verify", None, None, None, vec!["branch-1"]),
            // Runnable plan branch
            unit("branch-1", "plan", "build", None, None, None, vec![]),
            // Released/reaped execute unit (unleased) -> MUST be recovered!
            unit("exec-released", "execute", "build", None, None, None, vec![]),
            // Expired execute unit (server reports lease_remaining_seconds = 0) -> MUST be recovered!
            unit(
                "exec-expired-rem",
                "execute",
                "build",
                Some("crashed-worker"),
                Some("2026-12-13T19:50:00Z"),
                Some(0),
                vec![],
            ),
            // Expired execute unit (only timestamp present, no lease_remaining_seconds) -> MUST be recovered!
            unit(
                "exec-expired-ts",
                "execute",
                "build",
                Some("stale-worker"),
                Some("2026-12-13T19:55:00Z"),
                None,
                vec![],
            ),
            // Active execute unit -> MUST NOT be picked!
            unit(
                "exec-active",
                "execute",
                "build",
                Some("live-worker"),
                Some("2026-12-13T20:05:00Z"),
                Some(300),
                vec![],
            ),
            // Verification & terminal stages -> MUST NEVER be picked!
            unit("in-review", "review", "build", None, None, None, vec![]),
            unit("in-approve", "approve", "build", None, None, None, vec![]),
            unit("shipped-1", "shipped", "build", None, None, None, vec![]),
            unit("dead-1", "dead_end", "build", None, None, None, vec![]),
            unit("canceled-1", "canceled", "build", None, None, None, vec![]),
        ];

        let ids: Vec<&str> = eligible_candidates(&units, None, now)
            .into_iter()
            .map(|u| u.id.as_str())
            .collect();

        assert_eq!(
            ids,
            vec!["branch-1", "exec-released", "exec-expired-rem", "exec-expired-ts"]
        );
    }

    #[test]
    fn blocked_first_candidate_does_not_starve_runnable_branch_on_claim_rejection() {
        let log: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
        let log_bg = Arc::clone(&log);

        // Both candidates look eligible locally (verifier's dependency isn't in radar window),
        // and the server rejects verifier with 409 dependencies_unmet.
        let radar_payload = json!({
            "fleet_id": "pf_r11",
            "work_units": [
                {
                    "id": "verifier-blocked",
                    "title": "Barrier verifier",
                    "mode": "build",
                    "scale": "durable",
                    "stage": "plan",
                    "depends_on_ids": ["external-unshipped-dep"]
                },
                {
                    "id": "branch-runnable",
                    "title": "Runnable branch",
                    "mode": "build",
                    "scale": "durable",
                    "stage": "plan",
                    "depends_on_ids": []
                }
            ]
        });

        let base_url = spawn_mock_flight_server(move |path, _body| {
            log_bg.lock().unwrap().push(path.to_string());
            if path.ends_with("/flight/radar") {
                (200, radar_payload.clone())
            } else if path.ends_with("/units/verifier-blocked/claim") {
                (
                    409,
                    json!({
                        "error": {
                            "code": "dependencies_unmet",
                            "message": "Dependencies not shipped yet"
                        }
                    }),
                )
            } else if path.ends_with("/units/branch-runnable/claim") {
                (
                    200,
                    json!({
                        "work_unit": { "id": "branch-runnable", "stage": "execute" },
                        "dead_ends": [],
                        "steer_notes": []
                    }),
                )
            } else if path.ends_with("/units/branch-runnable/submit") {
                (200, json!({ "work_unit": { "id": "branch-runnable", "stage": "review" } }))
            } else {
                (404, json!({ "error": { "code": "not_found" } }))
            }
        });

        let client = FlightClient::new(base_url, None, None, 2000);
        let config = WatchConfig {
            fleet_id: "pf_r11",
            mode: None,
            exec_cmd: "true",
            ttl_seconds: 60,
            once: true,
            poll_ms: 500,
            heartbeat_interval: Duration::from_secs(10),
            child_poll_interval: Duration::from_millis(10),
        };
        run_watch_with_config(&client, &config)
            .expect("should skip blocked verifier and claim runnable branch in same cycle");

        let calls = log.lock().unwrap().clone();
        assert!(calls.iter().any(|p| p.ends_with("/units/verifier-blocked/claim")));
        assert!(calls.iter().any(|p| p.ends_with("/units/branch-runnable/claim")));
        assert!(calls.iter().any(|p| p.ends_with("/units/branch-runnable/submit")));
    }

    #[test]
    fn renews_lease_via_periodic_heartbeats_while_child_runs() {
        let heartbeats: Arc<Mutex<Vec<Value>>> = Arc::new(Mutex::new(Vec::new()));
        let hb_bg = Arc::clone(&heartbeats);
        let submitted: Arc<Mutex<Option<Value>>> = Arc::new(Mutex::new(None));
        let sub_bg = Arc::clone(&submitted);

        let radar_payload = json!({
            "fleet_id": "pf_r13",
            "work_units": [
                {
                    "id": "wu-long-1",
                    "title": "Long running build",
                    "mode": "build",
                    "scale": "durable",
                    "stage": "execute",
                    "lease_holder_id": null,
                    "lease_holder_name": null
                }
            ]
        });

        let base_url = spawn_mock_flight_server(move |path, body| {
            if path.ends_with("/flight/radar") {
                (200, radar_payload.clone())
            } else if path.ends_with("/units/wu-long-1/claim") {
                (
                    200,
                    json!({
                        "work_unit": { "id": "wu-long-1", "stage": "execute" },
                        "dead_ends": [],
                        "steer_notes": []
                    }),
                )
            } else if path.ends_with("/units/wu-long-1/heartbeat") {
                hb_bg.lock().unwrap().push(body.clone());
                (200, json!({ "work_unit": { "id": "wu-long-1" }, "steer_notes": [] }))
            } else if path.ends_with("/units/wu-long-1/submit") {
                *sub_bg.lock().unwrap() = Some(body.clone());
                (200, json!({ "work_unit": { "id": "wu-long-1", "stage": "review" } }))
            } else {
                (404, json!({ "error": { "code": "not_found" } }))
            }
        });

        let client = FlightClient::new(base_url, None, None, 2000);
        let config = WatchConfig {
            fleet_id: "pf_r13",
            mode: None,
            exec_cmd: "sleep 0.22",
            ttl_seconds: 90,
            once: true,
            poll_ms: 500,
            heartbeat_interval: Duration::from_millis(55),
            child_poll_interval: Duration::from_millis(10),
        };
        run_watch_with_config(&client, &config)
            .expect("long-running worker should renew lease and submit cleanly");

        let hb_calls = heartbeats.lock().unwrap();
        assert!(
            hb_calls.len() >= 2,
            "expected at least 2 heartbeats while child ran, got {}",
            hb_calls.len()
        );
        assert_eq!(hb_calls[0]["ttl_seconds"], 90);
        let sub = submitted
            .lock()
            .unwrap()
            .clone()
            .expect("submit should have been called after child finished");
        assert_eq!(sub["verification_receipt"]["tests_passed"], true);
    }

    #[test]
    fn surfaces_lease_lost_error_and_stops_child_when_heartbeat_rejected() {
        let submitted: Arc<Mutex<bool>> = Arc::new(Mutex::new(false));
        let sub_bg = Arc::clone(&submitted);

        let radar_payload = json!({
            "fleet_id": "pf_r13_lost",
            "work_units": [
                {
                    "id": "wu-lost-1",
                    "title": "Lease lost task",
                    "mode": "build",
                    "scale": "durable",
                    "stage": "plan"
                }
            ]
        });

        let base_url = spawn_mock_flight_server(move |path, _body| {
            if path.ends_with("/flight/radar") {
                (200, radar_payload.clone())
            } else if path.ends_with("/units/wu-lost-1/claim") {
                (
                    200,
                    json!({
                        "work_unit": { "id": "wu-lost-1", "stage": "execute" },
                        "dead_ends": [],
                        "steer_notes": []
                    }),
                )
            } else if path.ends_with("/units/wu-lost-1/heartbeat") {
                (
                    403,
                    json!({
                        "error": {
                            "code": "lease_mismatch",
                            "message": "Work unit lease is held by another worker."
                        }
                    }),
                )
            } else if path.ends_with("/units/wu-lost-1/submit") {
                *sub_bg.lock().unwrap() = true;
                (200, json!({}))
            } else {
                (404, json!({ "error": { "code": "not_found" } }))
            }
        });

        let client = FlightClient::new(base_url, None, None, 2000);
        let config = WatchConfig {
            fleet_id: "pf_r13_lost",
            mode: None,
            exec_cmd: "sleep 5",
            ttl_seconds: 90,
            once: true,
            poll_ms: 500,
            heartbeat_interval: Duration::from_millis(50),
            child_poll_interval: Duration::from_millis(10),
        };
        let started = Instant::now();
        let err = run_watch_with_config(&client, &config).unwrap_err();

        assert!(
            started.elapsed() < Duration::from_secs(2),
            "should abort promptly on lease loss rather than waiting 5s"
        );
        assert!(err.contains("Lease lost"), "unexpected error: {err}");
        assert!(err.contains("lease_mismatch"), "unexpected error: {err}");
        assert!(
            !*submitted.lock().unwrap(),
            "must not submit work after losing lease ownership"
        );
    }

    #[test]
    fn default_heartbeat_interval_respects_ttl_bounds() {
        assert_eq!(default_heartbeat_interval(300), Duration::from_secs(100));
        assert_eq!(default_heartbeat_interval(30), Duration::from_secs(10));
        assert_eq!(default_heartbeat_interval(12), Duration::from_secs(5));
        assert_eq!(default_heartbeat_interval(4), Duration::from_secs(3));
    }
}
