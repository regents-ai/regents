use crate::client::FlightClient;
use serde_json::json;
use std::process::Command;
use std::time::{Duration, Instant};

/// Local worker loop: finds an unclaimed `plan` WorkUnit matching `mode`,
/// atomically claims its expiring lease, runs `exec_cmd` with dead-ends and
/// steer notes injected into the environment, and submits a deterministic
/// verification receipt on completion.
pub fn run_watch(
    client: &FlightClient,
    fleet_id: &str,
    mode: Option<&str>,
    exec_cmd: &str,
    ttl_seconds: u64,
    once: bool,
    poll_ms: u64,
) -> Result<(), String> {
    loop {
        let snap = client.radar(fleet_id, true)?;
        let candidate = snap.work_units.iter().find(|u| {
            u.stage == "plan"
                && u.lease_holder_name.is_none()
                && mode.map(|m| u.mode == m).unwrap_or(true)
        });

        if let Some(unit) = candidate {
            match client.claim_unit(fleet_id, &unit.id, ttl_seconds, Some("starting local worker")) {
                Ok(claim_resp) => {
                    let dead_ends_json = serde_json::to_string(
                        claim_resp.get("dead_ends").unwrap_or(&json!([])),
                    )
                    .unwrap_or_else(|_| "[]".to_string());
                    let steer_json = serde_json::to_string(
                        claim_resp.get("steer_notes").unwrap_or(&json!([])),
                    )
                    .unwrap_or_else(|_| "[]".to_string());

                    eprintln!("[kf watch] claimed {} ({})", unit.id, unit.title);
                    let started = Instant::now();
                    let status = Command::new("sh")
                        .args(["-c", exec_cmd])
                        .env("KF_FLEET_ID", fleet_id)
                        .env("KF_WORK_UNIT_ID", &unit.id)
                        .env("KF_WORK_UNIT_TITLE", &unit.title)
                        .env("KF_DEAD_ENDS_JSON", &dead_ends_json)
                        .env("KF_STEER_NOTES_JSON", &steer_json)
                        .status()
                        .map_err(|e| format!("Failed to spawn exec command: {}", e))?;

                    let elapsed_ms = started.elapsed().as_millis() as u64;
                    let code = status.code().unwrap_or(-1);
                    let receipt = json!({
                        "command": exec_cmd,
                        "exit_code": code,
                        "duration_ms": elapsed_ms,
                        "tests_passed": status.success()
                    });

                    let submit_body = json!({
                        "summary": format!("Local worker exited with code {} in {}ms", code, elapsed_ms),
                        "verification_receipt": receipt
                    });
                    let submitted = client.submit_unit(fleet_id, &unit.id, &submit_body)?;
                    println!("{}", serde_json::to_string_pretty(&submitted).unwrap_or_default());
                }
                Err(err) => {
                    eprintln!("[kf watch] claim skipped ({}): {}", unit.id, err);
                }
            }
        } else if once {
            eprintln!("[kf watch] no unclaimed work units available.");
            return Ok(());
        }

        if once {
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(poll_ms.max(500)));
    }
}
