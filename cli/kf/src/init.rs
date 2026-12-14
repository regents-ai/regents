use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HookDestination {
    pub path: PathBuf,
    pub fleet_id: String,
    pub status: &'static str,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InitReport {
    pub fleet_id: String,
    pub claude_hook: Option<HookDestination>,
    pub git_hook: Option<HookDestination>,
}

/// Preflights and idempotently installs zero-latency Keyfleet Flight Control async hooks
/// into `.claude/settings.local.json` and/or `.git/hooks/post-commit`.
///
/// Guarantees:
/// - Both target files are inspected before either file is modified.
/// - Malformed `.claude/settings.local.json` fails closed and is preserved untouched.
/// - Fleet changes or pre-existing Claude/git hook disagreements are refused unless
///   `replace` is true AND every conflicting target is being updated consistently.
/// - Reports the effective fleet destination of each active hook.
pub fn install_hooks(
    dir: &Path,
    fleet_id: &str,
    claude_code: bool,
    git_hook: bool,
    replace: bool,
) -> Result<InitReport, String> {
    validate_fleet_id(fleet_id)?;
    if !claude_code && !git_hook {
        return Err("Nothing to install: enable --claude-code and/or --git-hook.".to_string());
    }

    let claude_dir = dir.join(".claude");
    let settings_path = claude_dir.join("settings.local.json");
    let git_dir = dir.join(".git");
    let hooks_dir = git_dir.join("hooks");
    let hook_path = hooks_dir.join("post-commit");

    // Preflight 1: verify git hook path is writable (e.g., reject `.git` worktree pointer file before writing Claude settings).
    if git_hook && git_dir.is_file() {
        return Err(format!(
            "Cannot install git hook at {}: {} is a git worktree pointer file, not a .git directory.",
            hook_path.display(),
            git_dir.display()
        ));
    }

    // Preflight 2: strictly read & validate existing `.claude/settings.local.json` if present (never silently overwrite invalid JSON).
    let existing_claude_raw: Option<String> = if settings_path.exists() {
        Some(
            fs::read_to_string(&settings_path)
                .map_err(|e| format!("Failed to read {}: {}", settings_path.display(), e))?,
        )
    } else {
        None
    };

    let existing_claude_val: Option<Value> = match existing_claude_raw.as_deref() {
        Some(raw) => {
            let parsed = serde_json::from_str::<Value>(raw).map_err(|e| {
                format!(
                    "Refusing to overwrite malformed JSON in {} ({}). Fix the file before running `kf init`.",
                    settings_path.display(),
                    e
                )
            })?;
            if !parsed.is_object() {
                return Err(format!(
                    "Refusing to overwrite malformed Claude settings in {}: top-level JSON value must be an object.",
                    settings_path.display()
                ));
            }
            validate_claude_hooks_structure(&parsed, &settings_path)?;
            Some(parsed)
        }
        None => None,
    };

    // Preflight 3: read existing `.git/hooks/post-commit` if present.
    let existing_git_raw: Option<String> = if hook_path.exists() {
        Some(
            fs::read_to_string(&hook_path)
                .map_err(|e| format!("Failed to read {}: {}", hook_path.display(), e))?,
        )
    } else {
        None
    };

    // Preflight 4: detect existing Keyfleet fleet targets across BOTH files.
    let claude_fleets = existing_claude_val
        .as_ref()
        .map(detect_claude_fleets)
        .unwrap_or_default();
    let git_fleets = existing_git_raw
        .as_deref()
        .map(detect_git_hook_fleets)
        .unwrap_or_default();

    let claude_conflicts = has_fleet_conflict(&claude_fleets, fleet_id);
    let git_conflicts = has_fleet_conflict(&git_fleets, fleet_id);
    let cross_target_mismatch =
        !claude_fleets.is_empty() && !git_fleets.is_empty() && claude_fleets != git_fleets;

    if claude_conflicts || git_conflicts || cross_target_mismatch {
        if !replace {
            return Err(format_conflict_error(
                fleet_id,
                &settings_path,
                &claude_fleets,
                &hook_path,
                &git_fleets,
            ));
        }
        // Even with `--replace`, refuse partial replacement if an excluded target still points at a different fleet.
        if claude_conflicts && !claude_code {
            return Err(format!(
                "Refusing partial replacement: {} targets fleet(s) [{}] while --claude-code is disabled. Re-run with --claude-code --git-hook --replace to update both targets to '{}'.",
                settings_path.display(),
                claude_fleets.join(", "),
                fleet_id
            ));
        }
        if git_conflicts && !git_hook {
            return Err(format!(
                "Refusing partial replacement: {} targets fleet(s) [{}] while --git-hook is disabled. Re-run with --claude-code --git-hook --replace to update both targets to '{}'.",
                hook_path.display(),
                git_fleets.join(", "),
                fleet_id
            ));
        }
    }

    // Prepare both output payloads in memory before touching disk.
    let prepared_claude: Option<(String, &'static str)> = if claude_code {
        let base = existing_claude_val.unwrap_or_else(|| json!({}));
        let merged = merge_claude_hooks_with_replace(base.clone(), fleet_id, replace);
        let formatted = serde_json::to_string_pretty(&merged)
            .map_err(|e| format!("Failed to serialize settings JSON: {}", e))?;
        let status = if claude_conflicts {
            "replaced"
        } else if merged == base && !claude_fleets.is_empty() {
            "unchanged"
        } else {
            "installed"
        };
        Some((format!("{}\n", formatted), status))
    } else {
        None
    };

    let prepared_git: Option<(String, &'static str)> = if git_hook {
        let base = existing_git_raw
            .clone()
            .unwrap_or_else(|| "#!/bin/sh\n".to_string());
        let updated = merge_git_hook(&base, fleet_id, replace);
        let status = if git_conflicts {
            "replaced"
        } else if existing_git_raw.as_deref() == Some(updated.as_str()) && !git_fleets.is_empty() {
            "unchanged"
        } else {
            "installed"
        };
        Some((updated, status))
    } else {
        None
    };

    // Commit writes only after all preflight checks and payload formatting succeed.
    let claude_report = if let Some((content, status)) = prepared_claude {
        fs::create_dir_all(&claude_dir)
            .map_err(|e| format!("Failed to create .claude directory: {}", e))?;
        fs::write(&settings_path, content)
            .map_err(|e| format!("Failed to write {}: {}", settings_path.display(), e))?;
        Some(HookDestination {
            path: settings_path,
            fleet_id: fleet_id.to_string(),
            status,
        })
    } else if claude_fleets.len() == 1 {
        Some(HookDestination {
            path: settings_path,
            fleet_id: claude_fleets[0].clone(),
            status: "existing",
        })
    } else {
        None
    };

    let git_report = if let Some((content, status)) = prepared_git {
        fs::create_dir_all(&hooks_dir)
            .map_err(|e| format!("Failed to create .git/hooks directory: {}", e))?;
        fs::write(&hook_path, content)
            .map_err(|e| format!("Failed to write {}: {}", hook_path.display(), e))?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&hook_path, fs::Permissions::from_mode(0o755));
        }
        Some(HookDestination {
            path: hook_path,
            fleet_id: fleet_id.to_string(),
            status,
        })
    } else if git_fleets.len() == 1 {
        Some(HookDestination {
            path: hook_path,
            fleet_id: git_fleets[0].clone(),
            status: "existing",
        })
    } else {
        None
    };

    Ok(InitReport {
        fleet_id: fleet_id.to_string(),
        claude_hook: claude_report,
        git_hook: git_report,
    })
}

fn validate_fleet_id(fleet_id: &str) -> Result<(), String> {
    if fleet_id.is_empty()
        || !fleet_id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.'))
    {
        return Err(format!(
            "Invalid fleet id '{}': expected non-empty ASCII letters, digits, '_', '-', or '.'.",
            fleet_id
        ));
    }
    Ok(())
}

fn validate_claude_hooks_structure(root: &Value, path: &Path) -> Result<(), String> {
    if let Some(hooks) = root.get("hooks") {
        let hooks_obj = hooks.as_object().ok_or_else(|| {
            format!(
                "Refusing to overwrite malformed Claude settings in {}: `hooks` must be a JSON object.",
                path.display()
            )
        })?;
        for event_name in ["PostToolUse", "Stop"] {
            if let Some(list) = hooks_obj.get(event_name) {
                if !list.is_array() {
                    return Err(format!(
                        "Refusing to overwrite malformed Claude settings in {}: `hooks.{}` must be a JSON array.",
                        path.display(),
                        event_name
                    ));
                }
            }
        }
    }
    Ok(())
}

fn has_fleet_conflict(existing_fleets: &[String], requested: &str) -> bool {
    existing_fleets.len() > 1 || existing_fleets.iter().any(|f| f != requested)
}

fn format_conflict_error(
    requested: &str,
    claude_path: &Path,
    claude_fleets: &[String],
    git_path: &Path,
    git_fleets: &[String],
) -> String {
    let claude_desc = if claude_fleets.is_empty() {
        "none".to_string()
    } else {
        claude_fleets.join(", ")
    };
    let git_desc = if git_fleets.is_empty() {
        "none".to_string()
    } else {
        git_fleets.join(", ")
    };
    let replace_hint = if !git_fleets.is_empty() {
        format!(
            "kf init --fleet {} --claude-code --git-hook --replace",
            requested
        )
    } else {
        format!("kf init --fleet {} --replace", requested)
    };
    format!(
        "Refusing to change or split Keyfleet hook targets for fleet '{}': {} -> [{}], {} -> [{}]. Re-run `{}` to replace all configured targets consistently.",
        requested,
        claude_path.display(),
        claude_desc,
        git_path.display(),
        git_desc,
        replace_hint
    )
}

pub fn detect_claude_fleets(root: &Value) -> Vec<String> {
    let mut found = Vec::new();
    let Some(hooks_obj) = root.get("hooks").and_then(|v| v.as_object()) else {
        return found;
    };
    for list in hooks_obj.values() {
        let Some(arr) = list.as_array() else {
            continue;
        };
        for item in arr {
            let Some(inner) = item.get("hooks").and_then(|h| h.as_array()) else {
                continue;
            };
            for cmd in inner {
                if let Some(cmd_str) = cmd.get("command").and_then(|c| c.as_str()) {
                    if let Some(fleet) = extract_fleet_from_command(cmd_str, "claude-code") {
                        if !found.contains(&fleet) {
                            found.push(fleet);
                        }
                    }
                }
            }
        }
    }
    found
}

pub fn detect_git_hook_fleets(script: &str) -> Vec<String> {
    let mut found = Vec::new();
    for line in script.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('#') {
            continue;
        }
        if let Some(fleet) = extract_fleet_from_command(trimmed, "git") {
            if !found.contains(&fleet) {
                found.push(fleet);
            }
        }
    }
    found
}

fn extract_fleet_from_command(command: &str, harness: &str) -> Option<String> {
    let tokens: Vec<&str> = command.split_whitespace().collect();
    for i in 0..tokens.len() {
        let is_kf = tokens[i] == "kf" || tokens[i].ends_with("/kf");
        if is_kf && tokens.get(i + 1) == Some(&"hook") && tokens.get(i + 2) == Some(&harness) {
            let mut j = i + 3;
            while j < tokens.len() {
                if tokens[j] == "--fleet" {
                    if let Some(raw) = tokens.get(j + 1) {
                        let cleaned = raw.trim_matches(|c| c == '"' || c == '\'' || c == ';');
                        if !cleaned.is_empty() {
                            return Some(cleaned.to_string());
                        }
                    }
                } else if let Some(rest) = tokens[j].strip_prefix("--fleet=") {
                    let cleaned = rest.trim_matches(|c| c == '"' || c == '\'' || c == ';');
                    if !cleaned.is_empty() {
                        return Some(cleaned.to_string());
                    }
                }
                j += 1;
            }
        }
    }
    None
}

fn is_kf_claude_command(cmd: &Value) -> bool {
    cmd.get("command")
        .and_then(|c| c.as_str())
        .and_then(|s| extract_fleet_from_command(s, "claude-code"))
        .is_some()
}

/// Removes only Keyfleet commands from a Claude hook group's `hooks` array,
/// preserving sibling user commands and group settings (e.g., `matcher`).
/// Returns `false` (dropping the outer group) only when Keyfleet command(s)
/// were removed and the group's `hooks` array became empty.
fn retain_non_kf_claude_commands(item: &mut Value) -> bool {
    let Some(inner) = item.get_mut("hooks").and_then(|h| h.as_array_mut()) else {
        return true;
    };
    let before = inner.len();
    inner.retain(|cmd| !is_kf_claude_command(cmd));
    let removed_any = inner.len() < before;
    !(removed_any && inner.is_empty())
}

#[cfg(test)]
pub fn merge_claude_hooks(root: Value, fleet_id: &str) -> Value {
    merge_claude_hooks_with_replace(root, fleet_id, false)
}

pub fn merge_claude_hooks_with_replace(mut root: Value, fleet_id: &str, replace: bool) -> Value {
    if !root.is_object() {
        root = json!({});
    }
    let command = format!("kf hook claude-code --fleet {}", fleet_id);
    let entry = json!({
        "hooks": [
            { "type": "command", "command": command }
        ]
    });

    let obj = root.as_object_mut().unwrap();
    let hooks = obj.entry("hooks").or_insert_with(|| json!({}));
    if !hooks.is_object() {
        *hooks = json!({});
    }

    let hooks_obj = hooks.as_object_mut().unwrap();
    if replace {
        for list in hooks_obj.values_mut() {
            if let Some(arr) = list.as_array_mut() {
                arr.retain_mut(retain_non_kf_claude_commands);
            }
        }
    }
    for event_name in ["PostToolUse", "Stop"] {
        let list = hooks_obj.entry(event_name).or_insert_with(|| json!([]));
        if !list.is_array() {
            *list = json!([]);
        }
        let arr = list.as_array_mut().unwrap();
        let already = arr.iter().any(|item| {
            item.get("hooks")
                .and_then(|h| h.as_array())
                .map(|inner| {
                    inner.iter().any(|cmd| {
                        cmd.get("command")
                            .and_then(|c| c.as_str())
                            .map(|s| s == command)
                            .unwrap_or(false)
                    })
                })
                .unwrap_or(false)
        });
        if !already {
            arr.push(entry.clone());
        }
    }

    root
}

fn git_hook_snippet(fleet_id: &str) -> String {
    format!(
        "printf '{{\"event\":\"post-commit\",\"commit_sha\":\"%s\",\"commit_message\":\"%s\"}}\\n' \"$(git rev-parse --short HEAD 2>/dev/null || true)\" \"$(git log -1 --pretty=%s 2>/dev/null | tr '\\011\\015' '  ' | sed 's/\\\\/\\\\\\\\/g; s/\"/\\\\\"/g' || true)\" | kf hook git --fleet {} >/dev/null 2>&1 || true",
        fleet_id
    )
}

fn merge_git_hook(existing: &str, fleet_id: &str, replace: bool) -> String {
    let snippet = git_hook_snippet(fleet_id);
    let existing_fleets = detect_git_hook_fleets(existing);
    if existing_fleets.is_empty() {
        return format!(
            "{}\n# Keyfleet Flight Control async post-commit hook\n{}\n",
            existing.trim_end(),
            snippet
        );
    }
    if !replace && existing_fleets.len() == 1 && existing_fleets[0] == fleet_id {
        return existing.to_string();
    }
    let mut replaced_once = false;
    let mut lines: Vec<String> = Vec::new();
    for line in existing.lines() {
        let trimmed = line.trim();
        if !trimmed.starts_with('#') && extract_fleet_from_command(trimmed, "git").is_some() {
            if !replaced_once {
                lines.push(snippet.clone());
                replaced_once = true;
            }
        } else {
            lines.push(line.to_string());
        }
    }
    if !replaced_once {
        lines.push("# Keyfleet Flight Control async post-commit hook".to_string());
        lines.push(snippet);
    }
    format!("{}\n", lines.join("\n"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn make_temp_repo(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("kf-init-{}-{}", name, nanos));
        fs::create_dir_all(dir.join(".git/hooks")).unwrap();
        dir
    }

    #[test]
    fn merges_claude_hooks_idempotently_and_preserves_existing_settings() {
        let existing = json!({
            "permissions": { "allow": ["Bash(mix test)"] },
            "hooks": {
                "PostToolUse": [
                    { "hooks": [{ "type": "command", "command": "echo existing" }] }
                ]
            }
        });

        let once = merge_claude_hooks(existing, "pf_demo_1");
        let twice = merge_claude_hooks(once.clone(), "pf_demo_1");
        assert_eq!(once, twice);
        assert_eq!(twice["permissions"]["allow"][0], "Bash(mix test)");
        assert_eq!(twice["hooks"]["PostToolUse"].as_array().unwrap().len(), 2);
        assert_eq!(twice["hooks"]["Stop"].as_array().unwrap().len(), 1);
    }

    #[test]
    fn preserves_malformed_claude_settings_and_refuses_to_write_git_hook() {
        let dir = make_temp_repo("malformed");
        let claude_dir = dir.join(".claude");
        fs::create_dir_all(&claude_dir).unwrap();
        let settings_path = claude_dir.join("settings.local.json");
        let broken_json = "{ \"permissions\": [unterminated";
        fs::write(&settings_path, broken_json).unwrap();

        let err = install_hooks(&dir, "fleet_alpha", true, true, false).unwrap_err();
        assert!(err.contains("malformed JSON"), "unexpected err: {err}");
        // Both files must remain untouched.
        assert_eq!(fs::read_to_string(&settings_path).unwrap(), broken_json);
        assert!(!dir.join(".git/hooks/post-commit").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn refuses_fleet_change_and_split_hooks_without_explicit_replace() {
        let dir = make_temp_repo("conflict");

        let first = install_hooks(&dir, "fleet_alpha", true, true, false).unwrap();
        assert_eq!(first.claude_hook.as_ref().unwrap().fleet_id, "fleet_alpha");
        assert_eq!(first.git_hook.as_ref().unwrap().fleet_id, "fleet_alpha");

        // Attempting to point at fleet_beta without --replace MUST fail and leave both files on fleet_alpha.
        let err = install_hooks(&dir, "fleet_beta", true, true, false).unwrap_err();
        assert!(err.contains("fleet_alpha"), "unexpected err: {err}");
        assert!(err.contains("--replace"), "unexpected err: {err}");

        let claude_after: Value =
            serde_json::from_str(&fs::read_to_string(dir.join(".claude/settings.local.json")).unwrap())
                .unwrap();
        assert_eq!(detect_claude_fleets(&claude_after), vec!["fleet_alpha"]);
        let git_after = fs::read_to_string(dir.join(".git/hooks/post-commit")).unwrap();
        assert_eq!(detect_git_hook_fleets(&git_after), vec!["fleet_alpha"]);

        // Partial replacement (--replace without --git-hook while git hook targets fleet_alpha) MUST also be refused!
        let partial_err = install_hooks(&dir, "fleet_beta", true, false, true).unwrap_err();
        assert!(
            partial_err.contains("Refusing partial replacement"),
            "unexpected err: {partial_err}"
        );
        let claude_still: Value =
            serde_json::from_str(&fs::read_to_string(dir.join(".claude/settings.local.json")).unwrap())
                .unwrap();
        assert_eq!(detect_claude_fleets(&claude_still), vec!["fleet_alpha"]);

        // Explicit --replace across BOTH targets cleanly rewrites both to fleet_beta and reports effective destinations.
        let replaced = install_hooks(&dir, "fleet_beta", true, true, true).unwrap();
        assert_eq!(replaced.claude_hook.as_ref().unwrap().fleet_id, "fleet_beta");
        assert_eq!(replaced.claude_hook.as_ref().unwrap().status, "replaced");
        assert_eq!(replaced.git_hook.as_ref().unwrap().fleet_id, "fleet_beta");
        assert_eq!(replaced.git_hook.as_ref().unwrap().status, "replaced");

        let claude_final: Value =
            serde_json::from_str(&fs::read_to_string(dir.join(".claude/settings.local.json")).unwrap())
                .unwrap();
        assert_eq!(detect_claude_fleets(&claude_final), vec!["fleet_beta"]);
        let git_final = fs::read_to_string(dir.join(".git/hooks/post-commit")).unwrap();
        assert_eq!(detect_git_hook_fleets(&git_final), vec!["fleet_beta"]);
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn refuses_preexisting_split_between_claude_and_git_hooks() {
        let dir = make_temp_repo("preexisting-split");
        install_hooks(&dir, "fleet_alpha", true, false, false).unwrap();
        fs::write(
            dir.join(".git/hooks/post-commit"),
            format!("#!/bin/sh\n{}\n", git_hook_snippet("fleet_gamma")),
        )
        .unwrap();

        // Even re-running for fleet_alpha fails because git hook targets fleet_gamma!
        let err = install_hooks(&dir, "fleet_alpha", true, false, false).unwrap_err();
        assert!(err.contains("fleet_alpha") && err.contains("fleet_gamma"));

        // Replacing both brings them back into agreement.
        let unified = install_hooks(&dir, "fleet_alpha", true, true, true).unwrap();
        assert_eq!(unified.claude_hook.as_ref().unwrap().fleet_id, "fleet_alpha");
        assert_eq!(unified.git_hook.as_ref().unwrap().fleet_id, "fleet_alpha");
        assert_eq!(unified.git_hook.as_ref().unwrap().status, "replaced");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn generated_git_hook_is_valid_posix_sh_and_escapes_commit_json() {
        let dir = make_temp_repo("posix-sh");
        install_hooks(&dir, "fleet_posix_1", false, true, false).unwrap();

        let hook_path = dir.join(".git/hooks/post-commit");
        let content = fs::read_to_string(&hook_path).unwrap();
        assert!(content.starts_with("#!/bin/sh\n"));
        assert!(!content.contains("<<<"), "hook must not contain bash here-string: {content}");
        assert_eq!(detect_git_hook_fleets(&content), vec!["fleet_posix_1"]);

        // Syntax-check the generated hook directly with POSIX /bin/sh -n.
        let sh_check = std::process::Command::new("/bin/sh")
            .arg("-n")
            .arg(&hook_path)
            .output()
            .expect("failed to invoke /bin/sh -n");
        assert!(
            sh_check.status.success(),
            "/bin/sh -n rejected generated hook (stderr: {}):\n{}",
            String::from_utf8_lossy(&sh_check.stderr),
            content
        );

        // Also execute the JSON printf pipeline in /bin/sh against a tricky commit message
        // (quotes, backslash, percent specifier, tab) to prove valid JSON reaches `kf hook git`.
        let json_producer = content
            .lines()
            .find(|line| line.contains("kf hook git"))
            .expect("missing kf hook git line")
            .split(" | kf hook git")
            .next()
            .expect("missing pipe to kf hook git");

        let stub_bin = dir.join("stub-bin");
        fs::create_dir_all(&stub_bin).unwrap();
        let fake_git = stub_bin.join("git");
        fs::write(
            &fake_git,
            "#!/bin/sh\nif [ \"$1\" = \"rev-parse\" ]; then printf 'abc1234\\n'; else printf 'fix \"quotes\" \\\\ path %%s\\tnow\\n'; fi\n",
        )
        .unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&fake_git, fs::Permissions::from_mode(0o755)).unwrap();
        }
        let path_env = format!(
            "{}:{}",
            stub_bin.display(),
            std::env::var("PATH").unwrap_or_default()
        );
        let run = std::process::Command::new("/bin/sh")
            .args(["-c", json_producer])
            .env("PATH", path_env)
            .output()
            .expect("failed to execute json producer under /bin/sh");
        assert!(
            run.status.success(),
            "json producer failed: {}",
            String::from_utf8_lossy(&run.stderr)
        );
        let parsed: Value = serde_json::from_slice(&run.stdout).expect("producer must emit valid JSON");
        assert_eq!(parsed["event"], "post-commit");
        assert_eq!(parsed["commit_sha"], "abc1234");
        assert_eq!(parsed["commit_message"], "fix \"quotes\" \\ path %s now");

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn replace_preserves_user_commands_and_matcher_in_mixed_claude_hook_group() {
        let dir = make_temp_repo("mixed-group");
        let claude_dir = dir.join(".claude");
        fs::create_dir_all(&claude_dir).unwrap();
        let settings_path = claude_dir.join("settings.local.json");

        let mixed = json!({
            "hooks": {
                "PostToolUse": [
                    {
                        "matcher": "Bash",
                        "hooks": [
                            { "type": "command", "command": "echo user-audit" },
                            { "type": "command", "command": "kf hook claude-code --fleet fleet_alpha" }
                        ]
                    }
                ],
                "Stop": [
                    {
                        "hooks": [
                            { "type": "command", "command": "kf hook claude-code --fleet fleet_alpha" }
                        ]
                    }
                ]
            }
        });
        fs::write(&settings_path, serde_json::to_string_pretty(&mixed).unwrap()).unwrap();

        let report = install_hooks(&dir, "fleet_beta", true, false, true).unwrap();
        assert_eq!(report.claude_hook.as_ref().unwrap().status, "replaced");
        assert_eq!(report.claude_hook.as_ref().unwrap().fleet_id, "fleet_beta");

        let after: Value =
            serde_json::from_str(&fs::read_to_string(&settings_path).unwrap()).unwrap();
        assert_eq!(detect_claude_fleets(&after), vec!["fleet_beta"]);

        // Mixed PostToolUse group must preserve its matcher and unrelated user command.
        let post_tool = after["hooks"]["PostToolUse"].as_array().unwrap();
        assert_eq!(post_tool.len(), 2);
        assert_eq!(post_tool[0]["matcher"], "Bash");
        let preserved_cmds = post_tool[0]["hooks"].as_array().unwrap();
        assert_eq!(preserved_cmds.len(), 1);
        assert_eq!(preserved_cmds[0]["command"], "echo user-audit");
        assert_eq!(
            post_tool[1]["hooks"][0]["command"],
            "kf hook claude-code --fleet fleet_beta"
        );

        // Pure Keyfleet Stop group was removed when emptied and replaced with the new fleet group.
        let stop = after["hooks"]["Stop"].as_array().unwrap();
        assert_eq!(stop.len(), 1);
        assert_eq!(
            stop[0]["hooks"][0]["command"],
            "kf hook claude-code --fleet fleet_beta"
        );

        let _ = fs::remove_dir_all(&dir);
    }
}
