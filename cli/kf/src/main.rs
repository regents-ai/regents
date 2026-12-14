mod client;
mod hooks;
mod init;
mod tui;
mod watch;

use clap::{Parser, Subcommand};
use client::FlightClient;
use serde_json::json;
use std::io::Read;
use std::path::PathBuf;
use std::process;

#[derive(Parser, Debug)]
#[command(
    name = "kf",
    version,
    about = "Keyfleet Flight Control CLI, zero-latency async harness hooks, and kf top terminal radar"
)]
struct Cli {
    /// Base URL of the Regents / Keyfleet server
    #[arg(long, env = "KF_BASE_URL", default_value = "https://regents.sh")]
    base_url: String,

    /// Optional Bearer auth token for authenticated agent/API calls
    #[arg(long, env = "KF_BEARER_TOKEN")]
    bearer_token: Option<String>,

    /// Optional SIWA receipt header value
    #[arg(long, env = "KF_SIWA_RECEIPT")]
    siwa_receipt: Option<String>,

    /// HTTP timeout in milliseconds
    #[arg(long, env = "KF_TIMEOUT_MS", default_value_t = 5000)]
    timeout_ms: u64,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand, Debug)]
enum Commands {
    /// Live htop-style terminal Flight Control radar & Decision Queue triage
    Top {
        #[arg(long, env = "KF_FLEET_ID", default_value = "pf_demo_lab")]
        fleet: String,
        /// Render one snapshot and exit (ideal for scripts/CI)
        #[arg(long)]
        once: bool,
        /// Emit raw JSON instead of formatted terminal output (with --once)
        #[arg(long)]
        json: bool,
        /// Use built-in offline demo fleet data (no network needed)
        #[arg(long)]
        demo: bool,
        /// Hide ephemeral quick-run units by default
        #[arg(long)]
        hide_ephemeral: bool,
        /// Poll refresh interval in milliseconds
        #[arg(long, default_value_t = 2000)]
        interval_ms: u64,
    },

    /// Spawn a new Flight Control work unit (or Vercel Board thread)
    Post {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        /// Short title for the work unit
        title: String,
        #[arg(long, default_value = "build")]
        mode: String,
        #[arg(long, default_value = "durable")]
        scale: String,
        #[arg(long)]
        summary: Option<String>,
        #[arg(long, default_value = "general")]
        project: String,
        /// Post via the Vercel Board-compatible bridge endpoint
        #[arg(long)]
        via_board: bool,
    },

    /// Atomically claim a Board-style expiring lease on a work unit
    Claim {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long, default_value_t = 300)]
        ttl: u64,
        #[arg(long)]
        step: Option<String>,
    },

    /// Renew lease and send an async heartbeat (retry/cost telemetry)
    Renew {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long)]
        ttl: Option<u64>,
        #[arg(long)]
        step: Option<String>,
        #[arg(long, default_value_t = 0)]
        retry_delta: u64,
        #[arg(long, default_value_t = 0)]
        cost_delta: u64,
    },

    /// Open a structured Decision Queue card (2-4 options)
    Decide {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        #[arg(long)]
        question: String,
        /// Repeat 2-4 times in "id:Label" format (prefix label with * for recommended)
        #[arg(long = "option", required = true)]
        options: Vec<String>,
        #[arg(long)]
        unit: Option<String>,
        #[arg(long, default_value = "fork")]
        kind: String,
    },

    /// Answer an open Decision Queue card
    Answer {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        decision_id: String,
        option_id: String,
        #[arg(long)]
        note: Option<String>,
    },

    /// Submit a work unit for independent peer verification or ship approval
    Submit {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long)]
        summary: Option<String>,
        #[arg(long)]
        tests_passed: bool,
    },

    /// Submit an independent peer review (403 self_review enforced by server)
    Review {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long)]
        verdict: String,
        #[arg(long)]
        note: Option<String>,
    },

    /// Record a failed path in anti-basin dead-end memory
    DeadEnd {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long)]
        reason: String,
    },

    /// Wait without polling on OTP WaitBroker for a fleet or unit event
    Wait {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        #[arg(long)]
        topic: Option<String>,
        #[arg(long, default_value_t = 15000)]
        wait_timeout_ms: u64,
    },

    /// Zero-latency async harness hook (reads stdin JSON, emits pending steer notes)
    Hook {
        /// Harness name: claude-code, codex, goose, opencode, git
        harness: String,
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        #[arg(long, alias = "work-unit-id", env = "KF_WORK_UNIT_ID")]
        unit: Option<String>,
        #[arg(long, default_value = "general")]
        project: String,
        /// Print full JSON response instead of formatted steer notes
        #[arg(long)]
        json: bool,
        /// Fail with non-zero exit code on HTTP error (default: best-effort exit 0)
        #[arg(long)]
        strict: bool,
    },

    /// Compile a GitHub PR proof bundle Markdown for a work unit
    PrBundle {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
    },

    /// Inspect Vercel Board channels/threads or Block Buzz signed Nostr event streams
    Bridge {
        /// Bridge kind: board, channels, or buzz
        kind: String,
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
    },

    /// Idempotently install zero-latency Claude Code & git hooks into this repo
    Init {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        /// Target repository directory (defaults to current directory)
        #[arg(long, default_value = ".")]
        dir: PathBuf,
        /// Install Claude Code PostToolUse & Stop hooks into .claude/settings.local.json
        #[arg(
            long,
            default_value_t = true,
            default_missing_value = "true",
            num_args = 0..=1,
            action = clap::ArgAction::Set
        )]
        claude_code: bool,
        /// Also install non-blocking .git/hooks/post-commit async hook
        #[arg(long)]
        git_hook: bool,
        /// Explicitly replace existing Keyfleet hook fleet targets across all configured hooks
        #[arg(long)]
        replace: bool,
    },

    /// Spawn a coordinated swarm fan-out (parent + parallel branches + verifier barrier)
    Fanout {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        /// Built-in template: anti_basin_4lens, probe_spec_build, pr_hardening
        #[arg(long, default_value = "anti_basin_4lens")]
        template: String,
        #[arg(long)]
        title: String,
        #[arg(long, default_value = "general")]
        project: String,
    },

    /// Update live per-stage autonomy gates (plan/execute/review/ship) on a work unit
    Gate {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
        #[arg(long)]
        plan: Option<String>,
        #[arg(long)]
        execute: Option<String>,
        #[arg(long)]
        review: Option<String>,
        #[arg(long)]
        ship: Option<String>,
    },

    /// Mirror a durable or dead-end work unit into the fleet's ActiveGraph ledger
    SyncGraph {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        unit_id: String,
    },

    /// Stream real-time BEAM PubSub Server-Sent Events (SSE) from Flight Control
    Stream {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        /// Stop cleanly after receiving N SSE events
        #[arg(long)]
        max_events: Option<usize>,
    },

    /// Local worker loop: claim matching open units, run --exec, and submit receipt
    Watch {
        #[arg(long, env = "KF_FLEET_ID")]
        fleet: String,
        /// Shell command or coding agent invocation to run for each claimed unit
        #[arg(long)]
        exec: String,
        #[arg(long)]
        mode: Option<String>,
        #[arg(long, default_value_t = 300)]
        ttl: u64,
        /// Run at most one claim cycle and exit
        #[arg(long)]
        once: bool,
        #[arg(long, default_value_t = 3000)]
        poll_ms: u64,
    },
}

fn main() {
    let cli = Cli::parse();
    let client = FlightClient::new(
        cli.base_url,
        cli.bearer_token,
        cli.siwa_receipt,
        cli.timeout_ms,
    );

    let result = match cli.command {
        Commands::Top {
            fleet,
            once,
            json: as_json,
            demo,
            hide_ephemeral,
            interval_ms,
        } => {
            if once {
                tui::fetch_or_demo(Some(&client), &fleet, demo).map(|snap| {
                    if as_json {
                        println!("{}", serde_json::to_string_pretty(&snap).unwrap_or_default());
                    } else {
                        let state = tui::TuiState {
                            hide_ephemeral,
                            ..Default::default()
                        };
                        print!("{}", tui::render_snapshot_string(&snap, &state));
                    }
                })
            } else {
                tui::run_live_tui(Some(&client), &fleet, interval_ms, hide_ephemeral, demo)
            }
        }
        Commands::Post {
            fleet,
            title,
            mode,
            scale,
            summary,
            project,
            via_board,
        } => {
            let mut body = json!({
                "title": title,
                "mode": mode,
                "scale": scale,
                "project": project
            });
            if let Some(s) = summary {
                body["summary"] = json!(s);
            }
            print_json(client.spawn_unit(&fleet, &body, via_board))
        }
        Commands::Claim {
            fleet,
            unit_id,
            ttl,
            step,
        } => print_json(client.claim_unit(&fleet, &unit_id, ttl, step.as_deref())),
        Commands::Renew {
            fleet,
            unit_id,
            ttl,
            step,
            retry_delta,
            cost_delta,
        } => print_json(client.heartbeat(
            &fleet,
            &unit_id,
            ttl,
            step.as_deref(),
            retry_delta,
            cost_delta,
        )),
        Commands::Decide {
            fleet,
            question,
            options,
            unit,
            kind,
        } => {
            let parsed_opts: Vec<serde_json::Value> = options
                .iter()
                .enumerate()
                .map(|(i, raw)| {
                    let fallback = format!("opt_{}", i + 1);
                    let (id, label_raw) = raw
                        .split_once(':')
                        .unwrap_or((fallback.as_str(), raw.as_str()));
                    let (recommended, label) = if let Some(stripped) = label_raw.strip_prefix('*') {
                        (true, stripped.trim())
                    } else {
                        (false, label_raw.trim())
                    };
                    json!({ "id": id.trim(), "label": label, "recommended": recommended })
                })
                .collect();
            let mut body = json!({
                "question": question,
                "kind": kind,
                "options": parsed_opts
            });
            if let Some(u) = unit {
                body["work_unit_id"] = json!(u);
            }
            print_json(client.open_decision(&fleet, &body))
        }
        Commands::Answer {
            fleet,
            decision_id,
            option_id,
            note,
        } => print_json(client.answer_decision(&fleet, &decision_id, &option_id, note.as_deref())),
        Commands::Submit {
            fleet,
            unit_id,
            summary,
            tests_passed,
        } => {
            let mut body = json!({});
            if let Some(s) = summary {
                body["summary"] = json!(s);
            }
            if tests_passed {
                body["verification_receipt"] = json!({ "tests_passed": true });
            }
            print_json(client.submit_unit(&fleet, &unit_id, &body))
        }
        Commands::Review {
            fleet,
            unit_id,
            verdict,
            note,
        } => {
            let mut body = json!({ "verdict": verdict });
            if let Some(n) = note {
                body["note"] = json!(n);
            }
            print_json(client.review_unit(&fleet, &unit_id, &body))
        }
        Commands::DeadEnd {
            fleet,
            unit_id,
            reason,
        } => print_json(client.mark_dead_end(&fleet, &unit_id, &reason)),
        Commands::Wait {
            fleet,
            topic,
            wait_timeout_ms,
        } => {
            let wait_client = FlightClient::new(
                client.base_url,
                client.bearer_token,
                client.siwa_receipt,
                wait_timeout_ms + 3000,
            );
            print_json(wait_client.wait(&fleet, topic.as_deref(), wait_timeout_ms))
        }
        Commands::Hook {
            harness,
            fleet,
            unit,
            project,
            json: as_json,
            strict,
        } => {
            let mut stdin_raw = String::new();
            let _ = std::io::stdin().read_to_string(&mut stdin_raw);
            let hook_client = FlightClient::new(
                client.base_url,
                client.bearer_token,
                client.siwa_receipt,
                client.timeout.as_millis().min(1500) as u64,
            );
            let cache_dir = hooks::default_session_cache_dir();
            match hooks::execute_hook(
                &hook_client,
                &fleet,
                &harness,
                &stdin_raw,
                unit.as_deref(),
                Some(&project),
                &cache_dir,
            ) {
                Ok(resp) => {
                    if as_json {
                        println!("{}", serde_json::to_string_pretty(&resp).unwrap_or_default());
                    } else if let Some(notes) = hooks::format_steer_notes(&resp) {
                        println!("{}", notes);
                    }
                    Ok(())
                }
                Err(err) if strict => Err(err),
                Err(_) => Ok(()),
            }
        }
        Commands::PrBundle { fleet, unit_id } => match client.pr_bundle(&fleet, &unit_id) {
            Ok(resp) => {
                if let Some(md) = resp.get("markdown").and_then(|v| v.as_str()) {
                    println!("{}", md);
                } else {
                    println!("{}", serde_json::to_string_pretty(&resp).unwrap_or_default());
                }
                Ok(())
            }
            Err(err) => Err(err),
        },
        Commands::Bridge { kind, fleet } => match kind.as_str() {
            "board" => print_json(client.board_threads(&fleet)),
            "channels" => print_json(client.board_channels(&fleet)),
            "buzz" => print_json(client.buzz_events(&fleet)),
            other => Err(format!(
                "Unknown bridge '{}'. Expected 'board', 'channels', or 'buzz'.",
                other
            )),
        },
        Commands::Init {
            fleet,
            dir,
            claude_code,
            git_hook,
            replace,
        } => match init::install_hooks(&dir, &fleet, claude_code, git_hook, replace) {
            Ok(report) => {
                if let Some(h) = report.claude_hook {
                    println!(
                        "Claude Code hook [{}] -> {} (fleet: {})",
                        h.status,
                        h.path.display(),
                        h.fleet_id
                    );
                }
                if let Some(h) = report.git_hook {
                    println!(
                        "Git post-commit  [{}] -> {} (fleet: {})",
                        h.status,
                        h.path.display(),
                        h.fleet_id
                    );
                }
                Ok(())
            }
            Err(err) => Err(err),
        },
        Commands::Fanout {
            fleet,
            template,
            title,
            project,
        } => print_json(client.fanout(
            &fleet,
            &json!({
                "template": template,
                "title": title,
                "project": project
            }),
        )),
        Commands::Gate {
            fleet,
            unit_id,
            plan,
            execute,
            review,
            ship,
        } => {
            let mut policy = serde_json::Map::new();
            if let Some(v) = plan {
                policy.insert("plan".to_string(), json!(v));
            }
            if let Some(v) = execute {
                policy.insert("execute".to_string(), json!(v));
            }
            if let Some(v) = review {
                policy.insert("review".to_string(), json!(v));
            }
            if let Some(v) = ship {
                policy.insert("ship".to_string(), json!(v));
            }
            print_json(client.set_gate_policy(
                &fleet,
                &unit_id,
                &json!({ "gate_policy": policy }),
            ))
        }
        Commands::SyncGraph { fleet, unit_id } => print_json(client.sync_graph(&fleet, &unit_id)),
        Commands::Stream { fleet, max_events } => client.stream_sse(&fleet, max_events, |ev, data| {
            println!("{}", json!({ "event": ev, "data": serde_json::from_str::<serde_json::Value>(data).unwrap_or_else(|_| json!(data)) }));
            true
        }),
        Commands::Watch {
            fleet,
            exec,
            mode,
            ttl,
            once,
            poll_ms,
        } => watch::run_watch(&client, &fleet, mode.as_deref(), &exec, ttl, once, poll_ms),
    };

    if let Err(err) = result {
        eprintln!("kf error: {}", err);
        process::exit(1);
    }
}

fn print_json(res: Result<serde_json::Value, String>) -> Result<(), String> {
    let val = res?;
    println!("{}", serde_json::to_string_pretty(&val).unwrap_or_default());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_init_claude_code_flag_variants() {
        // Bare --claude-code followed by --git-hook (documented in README & repair hints)
        let bare = Cli::try_parse_from([
            "kf",
            "init",
            "--fleet",
            "pf_1",
            "--claude-code",
            "--git-hook",
        ])
        .expect("bare --claude-code --git-hook should parse");
        match bare.command {
            Commands::Init {
                fleet,
                claude_code,
                git_hook,
                replace,
                ..
            } => {
                assert_eq!(fleet, "pf_1");
                assert!(claude_code);
                assert!(git_hook);
                assert!(!replace);
            }
            other => panic!("unexpected command: {other:?}"),
        }

        // Explicit space-separated false value
        let explicit_false =
            Cli::try_parse_from(["kf", "init", "--fleet", "pf_1", "--claude-code", "false"])
                .expect("--claude-code false should parse");
        match explicit_false.command {
            Commands::Init {
                claude_code,
                git_hook,
                ..
            } => {
                assert!(!claude_code);
                assert!(!git_hook);
            }
            other => panic!("unexpected command: {other:?}"),
        }

        // Explicit equals false value with --git-hook
        let eq_false = Cli::try_parse_from([
            "kf",
            "init",
            "--fleet",
            "pf_1",
            "--claude-code=false",
            "--git-hook",
        ])
        .expect("--claude-code=false --git-hook should parse");
        match eq_false.command {
            Commands::Init {
                claude_code,
                git_hook,
                ..
            } => {
                assert!(!claude_code);
                assert!(git_hook);
            }
            other => panic!("unexpected command: {other:?}"),
        }

        // Default (omitted --claude-code) remains enabled
        let default_init = Cli::try_parse_from(["kf", "init", "--fleet", "pf_1"])
            .expect("default kf init should parse");
        match default_init.command {
            Commands::Init {
                claude_code,
                git_hook,
                ..
            } => {
                assert!(claude_code);
                assert!(!git_hook);
            }
            other => panic!("unexpected command: {other:?}"),
        }
    }

    #[test]
    fn parses_hook_work_unit_id_alias() {
        let cli = Cli::try_parse_from([
            "kf",
            "hook",
            "claude-code",
            "--fleet",
            "pf_1",
            "--work-unit-id",
            "wu-42",
        ])
        .expect("--work-unit-id alias should parse");
        match cli.command {
            Commands::Hook {
                harness,
                fleet,
                unit,
                ..
            } => {
                assert_eq!(harness, "claude-code");
                assert_eq!(fleet, "pf_1");
                assert_eq!(unit.as_deref(), Some("wu-42"));
            }
            other => panic!("unexpected command: {other:?}"),
        }
    }
}
