use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub struct InitReport {
    pub claude_settings_path: Option<PathBuf>,
    pub git_hook_path: Option<PathBuf>,
}

/// Idempotently installs zero-latency Keyfleet Flight Control async hooks into
/// `.claude/settings.local.json` and/or `.git/hooks/post-commit`, preserving
/// all existing settings and user hooks.
pub fn install_hooks(
    dir: &Path,
    fleet_id: &str,
    claude_code: bool,
    git_hook: bool,
) -> Result<InitReport, String> {
    let mut report = InitReport {
        claude_settings_path: None,
        git_hook_path: None,
    };

    if claude_code {
        let claude_dir = dir.join(".claude");
        fs::create_dir_all(&claude_dir)
            .map_err(|e| format!("Failed to create .claude directory: {}", e))?;
        let settings_path = claude_dir.join("settings.local.json");
        let existing = if settings_path.exists() {
            let raw = fs::read_to_string(&settings_path)
                .map_err(|e| format!("Failed to read {}: {}", settings_path.display(), e))?;
            serde_json::from_str::<Value>(&raw).unwrap_or_else(|_| json!({}))
        } else {
            json!({})
        };

        let merged = merge_claude_hooks(existing, fleet_id);
        let formatted = serde_json::to_string_pretty(&merged)
            .map_err(|e| format!("Failed to serialize settings JSON: {}", e))?;
        fs::write(&settings_path, format!("{}\n", formatted))
            .map_err(|e| format!("Failed to write {}: {}", settings_path.display(), e))?;
        report.claude_settings_path = Some(settings_path);
    }

    if git_hook {
        let hooks_dir = dir.join(".git").join("hooks");
        fs::create_dir_all(&hooks_dir)
            .map_err(|e| format!("Failed to create .git/hooks directory: {}", e))?;
        let hook_path = hooks_dir.join("post-commit");
        let existing = if hook_path.exists() {
            fs::read_to_string(&hook_path)
                .map_err(|e| format!("Failed to read {}: {}", hook_path.display(), e))?
        } else {
            "#!/bin/sh\n".to_string()
        };
        let snippet = format!(
            "kf hook git --fleet {} <<< \"{{\\\"event\\\":\\\"post-commit\\\",\\\"commit_sha\\\":\\\"$(git rev-parse --short HEAD)\\\",\\\"commit_message\\\":\\\"$(git log -1 --pretty=%s)\\\"}}\" >/dev/null 2>&1 || true",
            fleet_id
        );
        let updated = if existing.contains("kf hook git --fleet") {
            existing
        } else {
            format!("{}\n# Keyfleet Flight Control async post-commit hook\n{}\n", existing.trim_end(), snippet)
        };
        fs::write(&hook_path, updated)
            .map_err(|e| format!("Failed to write {}: {}", hook_path.display(), e))?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = fs::set_permissions(&hook_path, fs::Permissions::from_mode(0o755));
        }
        report.git_hook_path = Some(hook_path);
    }

    Ok(report)
}

pub fn merge_claude_hooks(mut root: Value, fleet_id: &str) -> Value {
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
    let hooks = obj
        .entry("hooks")
        .or_insert_with(|| json!({}));
    if !hooks.is_object() {
        *hooks = json!({});
    }

    let hooks_obj = hooks.as_object_mut().unwrap();
    for event_name in ["PostToolUse", "Stop"] {
        let list = hooks_obj
            .entry(event_name)
            .or_insert_with(|| json!([]));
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

#[cfg(test)]
mod tests {
    use super::*;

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
}
