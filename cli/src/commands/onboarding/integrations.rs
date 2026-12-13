// Interactive opt-in and skip handling for runtime hooks and global agent instructions.
// Exports planned_files, confirm_install, and print_skipped_notice for onboarding.
// Dependencies: claude_profiles, setup_args, selection, and std::io.

use super::{SetupArgs, selection};
use std::{
    env,
    error::Error,
    io::{self, IsTerminal, Write},
    path::PathBuf,
};

pub(super) fn planned_files(plan: &selection::Plan) -> Vec<PathBuf> {
    let mut files = Vec::new();
    let mut has_panel_runtime = false;

    for entry in &plan.profiles {
        match entry.profile.as_str() {
            "claude" => {
                has_panel_runtime = true;
                if let Ok(dirs) = super::super::claude_profiles::discover() {
                    for dir in dirs {
                        files.push(dir.join("settings.json"));
                        files.push(dir.join("CLAUDE.md"));
                    }
                }
            }
            "codex" => {
                has_panel_runtime = true;
                if let Some(dir) = codex_home() {
                    files.push(dir.join("hooks.json"));
                    files.push(dir.join("AGENTS.md"));
                }
            }
            "gemini" => {
                if let Some(home) = dirs::home_dir() {
                    files.push(home.join(".gemini").join("GEMINI.md"));
                }
            }
            _ => {}
        }
    }

    if has_panel_runtime {
        if let Some(home) = dirs::home_dir() {
            files.push(
                home.join(".config")
                    .join("hiboss")
                    .join("panel-agent-guide.md"),
            );
        }
    }
    files
}

fn codex_home() -> Option<PathBuf> {
    env::var_os("CODEX_HOME")
        .filter(|value| !value.is_empty())
        .map(PathBuf::from)
        .or_else(|| dirs::home_dir().map(|home| home.join(".codex")))
}

pub(super) fn confirm_install(
    args: &SetupArgs,
    plan: &selection::Plan,
) -> Result<bool, Box<dyn Error>> {
    let files = planned_files(plan);
    decide_install(args, &files, io::stdin().is_terminal(), || {
        eprint!("Install hooks and agent instructions? [Y/n] ");
        io::stderr().flush()?;
        let mut answer = String::new();
        io::stdin().read_line(&mut answer)?;
        Ok(answer)
    })
}

fn decide_install(
    args: &SetupArgs,
    files: &[PathBuf],
    interactive: bool,
    read_answer: impl FnOnce() -> Result<String, Box<dyn Error>>,
) -> Result<bool, Box<dyn Error>> {
    if files.is_empty() || args.no_hooks {
        return Ok(false);
    }
    if args.yes || !interactive {
        return Ok(true);
    }
    eprintln!("\nHiBoss can install runtime hooks and agent instructions into:");
    for path in files {
        eprintln!("  {}", path.display());
    }
    eprintln!("Skipping keeps your config unchanged. Agents may not use HiBoss automatically.");
    let answer = read_answer()?;
    Ok(parse_install_answer(&answer))
}

fn parse_install_answer(raw: &str) -> bool {
    matches!(raw.trim().to_ascii_lowercase().as_str(), "" | "y" | "yes")
}

pub(super) fn print_skipped_notice(plan: &selection::Plan) {
    let has_claude = plan.profiles.iter().any(|p| p.profile == "claude");
    let has_codex = plan.profiles.iter().any(|p| p.profile == "codex");
    let has_gemini = plan.profiles.iter().any(|p| p.profile == "gemini");
    if !has_claude && !has_codex && !has_gemini {
        return;
    }
    println!("\nSkipped installing runtime hooks and agent instructions.");
    println!(
        "Note: Without hooks and instructions, your agents may not consistently use HiBoss automatically."
    );
    println!("You can install them anytime later:");
    if has_claude {
        println!("  hiboss setup hooks --global  # all Claude profiles");
    }
    if has_codex {
        println!("  hiboss setup hooks --runtime codex --global     # Codex hooks and AGENTS.md");
    }
    println!("  hiboss setup agents  # global agent instructions and panel guide");
}

#[cfg(test)]
mod tests {
    use super::{decide_install, parse_install_answer};
    use crate::commands::setup::SetupArgs;
    use std::path::PathBuf;

    fn base_args() -> SetupArgs {
        SetupArgs {
            command: None,
            server: None,
            invite: None,
            profile: vec![],
            label: None,
            bootstrap_secret: None,
            boss_name: None,
            yes: false,
            no_hooks: false,
            check: false,
            abandon: false,
            wait: 1800,
        }
    }

    #[test]
    fn no_hooks_skips_even_when_yes_is_set() {
        let mut args = base_args();
        args.yes = true;
        args.no_hooks = true;
        let files = vec![PathBuf::from("/tmp/.claude/settings.json")];
        let install = decide_install(&args, &files, true, || panic!("should not prompt")).unwrap();
        assert!(!install);
    }

    #[test]
    fn interactive_prompt_allows_skipping_and_defaults_to_yes() {
        let args = base_args();
        let files = vec![PathBuf::from("/tmp/.claude/settings.json")];
        assert!(!decide_install(&args, &files, true, || Ok("n\n".into())).unwrap());
        assert!(!decide_install(&args, &files, true, || Ok("no\n".into())).unwrap());
        assert!(decide_install(&args, &files, true, || Ok("\n".into())).unwrap());
        assert!(decide_install(&args, &files, true, || Ok("y\n".into())).unwrap());
        assert!(parse_install_answer("YES"));
        assert!(!parse_install_answer("skip"));
    }

    #[test]
    fn skips_prompt_when_no_integration_files_exist() {
        let args = base_args();
        let install = decide_install(&args, &[], true, || panic!("should not prompt")).unwrap();
        assert!(!install);
    }
}
