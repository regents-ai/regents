use crate::client::{DeadEnd, Decision, DecisionOption, FlightClient, RadarCounts, RadarSnapshot, WorkUnit};
use std::io::{self, Read, Write};
use std::process::Command;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

const MODES: [&str; 6] = ["all", "probe", "spec", "build", "verify", "ops"];

struct RawTerminalGuard;

impl RawTerminalGuard {
    fn enter() -> Option<Self> {
        let ok = Command::new("stty")
            .args(["raw", "-echo", "min", "0", "time", "1"])
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if ok { Some(Self) } else { None }
    }
}

impl Drop for RawTerminalGuard {
    fn drop(&mut self) {
        let _ = Command::new("stty").arg("sane").status();
        let _ = writeln!(io::stdout(), "\x1b[?25h\x1b[0m");
        let _ = io::stdout().flush();
    }
}

#[derive(Default)]
pub struct TuiState {
    pub mode_idx: usize,
    pub hide_ephemeral: bool,
    pub selected_decision: usize,
    pub notice: Option<String>,
}

pub fn render_snapshot_string(snap: &RadarSnapshot, state: &TuiState) -> String {
    let mode_filter = MODES[state.mode_idx];
    let mut out = String::new();

    out.push_str("\x1b[1mKEYFLEET FLIGHT CONTROL\x1b[0m  ");
    out.push_str(&format!(
        "fleet={}  waiting={}  live_leases={}  units={}  stuck={}  dead_ends={}\r\n",
        snap.fleet_id,
        snap.counts.open_decisions,
        snap.counts.active_leases,
        snap.counts.total,
        snap.counts.stuck_loops,
        snap.counts.dead_ends
    ));
    out.push_str(&format!(
        "filter: mode=[{}]  ephemeral=[{}]  keys: [1-4] answer  [j/k] select  [m] mode  [e] quick-runs  [r] refresh  [q] quit\r\n",
        mode_filter,
        if state.hide_ephemeral { "hidden" } else { "shown" }
    ));
    out.push_str(&"-".repeat(104));
    out.push_str("\r\n");

    if let Some(ref note) = state.notice {
        out.push_str(&format!("\x1b[33m> {}\x1b[0m\r\n", note));
    }

    // 1. Decision Queue
    out.push_str(&format!("\x1b[1mDECISION QUEUE ({} open)\x1b[0m\r\n", snap.decisions.len()));
    if snap.decisions.is_empty() {
        out.push_str("  No open gates or tripwires. Autonomous branches running cleanly.\r\n");
    } else {
        for (i, d) in snap.decisions.iter().enumerate() {
            let marker = if i == state.selected_decision { ">" } else { " " };
            out.push_str(&format!(
                " {} [{}] {}  (by {})\r\n",
                marker,
                d.kind,
                d.question,
                d.requested_by_name.as_deref().unwrap_or("agent")
            ));
            let opts: Vec<String> = d
                .options
                .iter()
                .enumerate()
                .map(|(oi, o)| {
                    let star = if o.recommended { "*" } else { "" };
                    format!("[{}]{} {}", oi + 1, star, o.label)
                })
                .collect();
            out.push_str(&format!("     {}\r\n", opts.join("   ")));
        }
    }

    out.push_str(&"-".repeat(104));
    out.push_str("\r\n");

    // 2. Fleet Radar Table
    let filtered: Vec<&WorkUnit> = snap
        .work_units
        .iter()
        .filter(|u| {
            let mode_ok = mode_filter == "all" || u.mode == mode_filter;
            let scale_ok = !state.hide_ephemeral || u.scale == "durable";
            mode_ok && scale_ok
        })
        .collect();

    out.push_str(&format!(
        "\x1b[1mFLEET RADAR ({}/{})\x1b[0m\r\n",
        filtered.len(),
        snap.work_units.len()
    ));
    out.push_str(&format!(
        "{:<8} {:<10} {:<10} {:<16} {:>7} {:>8}  {}\r\n",
        "MODE", "STAGE", "SCALE", "LEASE", "RETRY", "COST", "WORK UNIT / STEP"
    ));

    for u in filtered {
        let holder = u.lease_holder_name.as_deref().unwrap_or("unclaimed");
        let retry_str = if u.retry_count >= 3 && (u.stage == "plan" || u.stage == "execute") {
            format!("!{}x", u.retry_count)
        } else {
            format!("{}x", u.retry_count)
        };
        let cost = format!("${:.2}", (u.estimated_cost_micro_usdc as f64) / 1_000_000.0);
        let step_part = match u.current_step.as_deref() {
            Some(s) if !s.trim().is_empty() => format!("{} — {}", u.title, s),
            _ => u.title.clone(),
        };
        out.push_str(&format!(
            "{:<8} {:<10} {:<10} {:<16} {:>7} {:>8}  {}\r\n",
            truncate(&u.mode, 8),
            truncate(&u.stage, 10),
            truncate(&u.scale, 10),
            truncate(holder, 16),
            retry_str,
            cost,
            truncate(&step_part, 46)
        ));
    }

    if !snap.dead_ends.is_empty() {
        out.push_str(&"-".repeat(104));
        out.push_str("\r\n");
        out.push_str(&format!("\x1b[1mDEAD-END MEMORY ({})\x1b[0m\r\n", snap.dead_ends.len()));
        for de in snap.dead_ends.iter().take(4) {
            out.push_str(&format!(
                "  x {} — {}\r\n",
                truncate(&de.title, 36),
                truncate(de.dead_end_reason.as_deref().unwrap_or(""), 60)
            ));
        }
    }

    out
}

pub fn run_live_tui(
    client: Option<&FlightClient>,
    fleet_id: &str,
    interval_ms: u64,
    hide_ephemeral: bool,
    demo: bool,
) -> Result<(), String> {
    let mut state = TuiState {
        hide_ephemeral,
        ..Default::default()
    };

    let mut snap = fetch_or_demo(client, fleet_id, demo)?;
    let _guard = RawTerminalGuard::enter();
    let _ = write!(io::stdout(), "\x1b[?25l");

    // Live BEAM PubSub SSE push listener: sets dirty flag immediately on any
    // flight_changed/relay_event frame so `kf top` updates in milliseconds.
    let sse_dirty = Arc::new(AtomicBool::new(false));
    let sse_stop = Arc::new(AtomicBool::new(false));
    if !demo {
        if let Some(c) = client {
            let sse_client = c.clone();
            let sse_fleet = fleet_id.to_string();
            let dirty_ref = Arc::clone(&sse_dirty);
            let stop_ref = Arc::clone(&sse_stop);
            std::thread::spawn(move || {
                while !stop_ref.load(Ordering::Relaxed) {
                    let _ = sse_client.stream_sse(&sse_fleet, None, |event, _| {
                        if event != "snapshot" {
                            dirty_ref.store(true, Ordering::Relaxed);
                        }
                        !stop_ref.load(Ordering::Relaxed)
                    });
                    if stop_ref.load(Ordering::Relaxed) {
                        break;
                    }
                    std::thread::sleep(Duration::from_secs(3));
                }
            });
        }
    }

    let mut last_refresh = Instant::now();
    let refresh_every = Duration::from_millis(interval_ms.max(400));
    let mut stdin = io::stdin();
    let mut buf = [0u8; 1];

    loop {
        if state.selected_decision >= snap.decisions.len() && !snap.decisions.is_empty() {
            state.selected_decision = snap.decisions.len() - 1;
        }

        let frame = render_snapshot_string(&snap, &state);
        let _ = write!(io::stdout(), "\x1b[2J\x1b[H{}", frame);
        let _ = io::stdout().flush();

        if let Ok(1) = stdin.read(&mut buf) {
            match buf[0] {
                b'q' | 3 => break,
                b'j' => {
                    if !snap.decisions.is_empty() {
                        state.selected_decision = (state.selected_decision + 1) % snap.decisions.len();
                    }
                }
                b'k' => {
                    if !snap.decisions.is_empty() {
                        state.selected_decision = if state.selected_decision == 0 {
                            snap.decisions.len() - 1
                        } else {
                            state.selected_decision - 1
                        };
                    }
                }
                b'm' => {
                    state.mode_idx = (state.mode_idx + 1) % MODES.len();
                }
                b'e' => {
                    state.hide_ephemeral = !state.hide_ephemeral;
                }
                b'r' => match fetch_or_demo(client, fleet_id, demo) {
                    Ok(fresh) => {
                        snap = fresh;
                        state.notice = Some("Refreshed.".to_string());
                        last_refresh = Instant::now();
                    }
                    Err(err) => state.notice = Some(err),
                },
                b'1'..=b'4' => {
                    let opt_idx = (buf[0] - b'1') as usize;
                    if let Some(dec) = snap.decisions.get(state.selected_decision).cloned() {
                        if let Some(opt) = dec.options.get(opt_idx) {
                            if demo {
                                snap.decisions.remove(state.selected_decision);
                                snap.counts.open_decisions = snap.decisions.len();
                                state.notice = Some(format!(
                                    "[demo] Answered '{}' -> {}",
                                    truncate(&dec.question, 32),
                                    opt.label
                                ));
                            } else if let Some(c) = client {
                                match c.answer_decision(fleet_id, &dec.id, &opt.id, None) {
                                    Ok(_) => {
                                        state.notice = Some(format!("Dispatched: {}", opt.label));
                                        if let Ok(fresh) = fetch_or_demo(client, fleet_id, false) {
                                            snap = fresh;
                                            last_refresh = Instant::now();
                                        }
                                    }
                                    Err(err) => state.notice = Some(err),
                                }
                            }
                        }
                    }
                }
                _ => {}
            }
        }

        let pushed = sse_dirty.swap(false, Ordering::Relaxed);
        if !demo && (pushed || last_refresh.elapsed() >= refresh_every) {
            if let Ok(fresh) = fetch_or_demo(client, fleet_id, false) {
                snap = fresh;
            }
            last_refresh = Instant::now();
        }
    }

    sse_stop.store(true, Ordering::Relaxed);
    Ok(())
}

pub fn fetch_or_demo(client: Option<&FlightClient>, fleet_id: &str, demo: bool) -> Result<RadarSnapshot, String> {
    if demo {
        Ok(demo_snapshot(fleet_id))
    } else {
        client
            .ok_or_else(|| "Missing FlightClient".to_string())?
            .radar(fleet_id, true)
    }
}

pub fn demo_snapshot(fleet_id: &str) -> RadarSnapshot {
    RadarSnapshot {
        fleet_id: fleet_id.to_string(),
        counts: RadarCounts {
            total: 5,
            active_leases: 3,
            open_decisions: 2,
            in_review: 1,
            needs_approval: 1,
            stuck_loops: 1,
            shipped: 1,
            dead_ends: 1,
            ephemeral: 1,
        },
        decisions: vec![
            Decision {
                id: "dec-tripwire-1".to_string(),
                work_unit_id: Some("wu-1".to_string()),
                kind: "tripwire".to_string(),
                question: "Retry limit hit (3x) on webhook race test — how should Agent-B proceed?".to_string(),
                requested_by_name: Some("codex-builder".to_string()),
                options: vec![
                    DecisionOption {
                        id: "keep_going".to_string(),
                        label: "Switch to PostgreSQL advisory lock".to_string(),
                        summary: Some("Avoids Ecto sandbox race".to_string()),
                        recommended: true,
                    },
                    DecisionOption {
                        id: "kill".to_string(),
                        label: "Kill & log dead end".to_string(),
                        summary: Some("Record basin so siblings skip it".to_string()),
                        recommended: false,
                    },
                ],
            },
            Decision {
                id: "dec-ship-2".to_string(),
                work_unit_id: Some("wu-2".to_string()),
                kind: "ship_approval".to_string(),
                question: "Peer-verified Metal KV cache stride patch (+14% tok/s). Ship to main?".to_string(),
                requested_by_name: Some("claude-verifier".to_string()),
                options: vec![
                    DecisionOption {
                        id: "approve".to_string(),
                        label: "Approve & ship".to_string(),
                        summary: Some("42/42 tests green, peer signed".to_string()),
                        recommended: true,
                    },
                    DecisionOption {
                        id: "changes".to_string(),
                        label: "Request changes".to_string(),
                        summary: Some("Keep in review".to_string()),
                        recommended: false,
                    },
                ],
            },
        ],
        work_units: vec![
            WorkUnit {
                id: "wu-1".to_string(),
                title: "Fix Stripe webhook retry race".to_string(),
                summary: None,
                mode: "build".to_string(),
                scale: "durable".to_string(),
                stage: "execute".to_string(),
                project: Some("general".to_string()),
                lease_holder_id: Some("agent:codex-builder".to_string()),
                lease_holder_name: Some("codex-builder".to_string()),
                lease_expires_at: None,
                lease_remaining_seconds: None,
                current_step: Some("re-running integration test #3".to_string()),
                retry_count: 3,
                estimated_cost_micro_usdc: 420_000,
                depends_on_ids: vec![],
                reviewer_name: None,
                verdict: None,
            },
            WorkUnit {
                id: "wu-2".to_string(),
                title: "Metal KV cache stride alignment".to_string(),
                summary: None,
                mode: "build".to_string(),
                scale: "durable".to_string(),
                stage: "approve".to_string(),
                project: Some("general".to_string()),
                lease_holder_id: Some("agent:claude-metal".to_string()),
                lease_holder_name: Some("claude-metal".to_string()),
                lease_expires_at: None,
                lease_remaining_seconds: None,
                current_step: Some("awaiting human ship gate".to_string()),
                retry_count: 0,
                estimated_cost_micro_usdc: 890_000,
                depends_on_ids: vec![],
                reviewer_name: Some("claude-verifier".to_string()),
                verdict: Some("approved".to_string()),
            },
            WorkUnit {
                id: "wu-3".to_string(),
                title: "Profile draft head memory bandwidth".to_string(),
                summary: None,
                mode: "probe".to_string(),
                scale: "durable".to_string(),
                stage: "execute".to_string(),
                project: Some("general".to_string()),
                lease_holder_id: Some("agent:goose-profiler".to_string()),
                lease_holder_name: Some("goose-profiler".to_string()),
                lease_expires_at: None,
                lease_remaining_seconds: None,
                current_step: Some("capturing Metal counters".to_string()),
                retry_count: 0,
                estimated_cost_micro_usdc: 180_000,
                depends_on_ids: vec![],
                reviewer_name: None,
                verdict: None,
            },
            WorkUnit {
                id: "wu-4".to_string(),
                title: "claude-code: PostToolUse grep".to_string(),
                summary: None,
                mode: "probe".to_string(),
                scale: "ephemeral".to_string(),
                stage: "execute".to_string(),
                project: Some("general".to_string()),
                lease_holder_id: Some("agent:claude-local".to_string()),
                lease_holder_name: Some("claude-local".to_string()),
                lease_expires_at: None,
                lease_remaining_seconds: None,
                current_step: Some("PostToolUse: Grep".to_string()),
                retry_count: 0,
                estimated_cost_micro_usdc: 30_000,
                depends_on_ids: vec![],
                reviewer_name: None,
                verdict: None,
            },
            WorkUnit {
                id: "wu-5".to_string(),
                title: "SIWA replay nonce window test".to_string(),
                summary: None,
                mode: "verify".to_string(),
                scale: "durable".to_string(),
                stage: "shipped".to_string(),
                project: Some("general".to_string()),
                lease_holder_id: None,
                lease_holder_name: None,
                lease_expires_at: None,
                lease_remaining_seconds: None,
                current_step: Some("shipped".to_string()),
                retry_count: 0,
                estimated_cost_micro_usdc: 110_000,
                depends_on_ids: vec![],
                reviewer_name: Some("codex-sec".to_string()),
                verdict: Some("approved".to_string()),
            },
        ],
        dead_ends: vec![DeadEnd {
            id: "de-1".to_string(),
            title: "Naive RMSNorm+RoPE kernel fusion".to_string(),
            dead_end_reason: Some("Regressed decode latency -3.2% due to register spilling on M3 Max.".to_string()),
        }],
        relay_events: vec![],
    }
}

fn truncate(s: &str, max: usize) -> String {
    let chars: Vec<char> = s.chars().collect();
    if chars.len() <= max {
        s.to_string()
    } else if max > 1 {
        let mut out: String = chars[..max - 1].iter().collect();
        out.push('…');
        out
    } else {
        chars[..max].iter().collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_demo_snapshot_with_decision_queue_and_stuck_marker() {
        let snap = demo_snapshot("pf_demo_lab");
        let state = TuiState::default();
        let rendered = render_snapshot_string(&snap, &state);
        assert!(rendered.contains("KEYFLEET FLIGHT CONTROL"));
        assert!(rendered.contains("DECISION QUEUE (2 open)"));
        assert!(rendered.contains("!3x"));
        assert!(rendered.contains("DEAD-END MEMORY (1)"));
    }

    #[test]
    fn hides_ephemeral_units_when_toggled() {
        let snap = demo_snapshot("pf_demo_lab");
        let state = TuiState {
            hide_ephemeral: true,
            ..Default::default()
        };
        let rendered = render_snapshot_string(&snap, &state);
        assert!(!rendered.contains("PostToolUse: Grep"));
        assert!(rendered.contains("FLEET RADAR (4/5)"));
    }
}
