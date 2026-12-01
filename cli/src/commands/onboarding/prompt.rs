// Interactive TTY prompts for `hiboss setup` when required flags are omitted.
// Exports WizardOverrides and gather(); non-TTY invocations return empty overrides without prompting.
// Dependencies: std::io, libc (on Unix for no-echo secret input), and onboarding selection helpers.

use super::{SetupArgs, selection};
use crate::config::Config;
use std::{
    error::Error,
    io::{self, IsTerminal, Write},
};

#[derive(Default)]
pub(super) struct WizardOverrides {
    pub server: Option<String>,
    pub invite: Option<String>,
    pub bootstrap_secret: Option<String>,
    pub profiles: Vec<String>,
}

pub(super) fn gather(args: &SetupArgs, config: &Config) -> Result<WizardOverrides, Box<dyn Error>> {
    if !io::stdin().is_terminal() {
        return Ok(WizardOverrides::default());
    }
    let mut out = WizardOverrides::default();
    let server = resolve_server(args, config, &mut out)?;
    let has_proof = selection::device_proof(config, &server).is_some();
    if !has_proof && !has_auth_credential(args) {
        prompt_auth_method(&mut out)?;
    }
    if args.profile.is_empty()
        && config.profiles.is_empty()
        && selection::detected_runtimes().is_empty()
    {
        prompt_fallback_profile(&mut out)?;
    }
    Ok(out)
}

fn has_auth_credential(args: &SetupArgs) -> bool {
    args.invite.is_some()
        || args.bootstrap_secret.is_some()
        || std::env::var_os("HIBOSS_BOOTSTRAP_SECRET").is_some_and(|v| !v.is_empty())
}

fn resolve_server(
    args: &SetupArgs,
    config: &Config,
    out: &mut WizardOverrides,
) -> Result<String, Box<dyn Error>> {
    if let Some(existing) = args.server.as_deref().or(config.server.as_deref()) {
        return selection::normalize_server(existing);
    }
    eprintln!("Welcome to HiBoss setup.");
    eprintln!("Need a server first? See https://hiboss.org/docs/self-host/");
    let raw = read_line("HiBoss server URL (e.g. https://hiboss-server.<subdomain>.workers.dev): ")?;
    let normalized = normalize_server_input(&raw)?;
    out.server = Some(normalized.clone());
    Ok(normalized)
}

fn prompt_auth_method(out: &mut WizardOverrides) -> Result<(), Box<dyn Error>> {
    eprintln!("\nHow are you connecting this machine?");
    eprintln!("  1. First-time setup on a new server (using BOOTSTRAP_SECRET)");
    eprintln!("  2. Joining an existing server (using an invite from `hiboss device invite`)");
    let choice = read_line("Choose [1/2] (default 1): ")?;
    match choice.as_str() {
        "" | "1" => {
            let secret = read_secret("Bootstrap secret (input hidden): ")?;
            if secret.is_empty() {
                return Err(
                    "Bootstrap secret is required for first-time setup; set BOOTSTRAP_SECRET on your server first"
                        .into(),
                );
            }
            out.bootstrap_secret = Some(secret);
        }
        "2" => {
            let invite = read_line("Device invite code (hb_inv_…): ")?;
            if invite.is_empty() {
                return Err("An invite code is required; mint one on an existing machine with `hiboss device invite`".into());
            }
            out.invite = Some(invite);
        }
        _ => return Err("Invalid choice; enter 1 or 2".into()),
    }
    Ok(())
}

fn prompt_fallback_profile(out: &mut WizardOverrides) -> Result<(), Box<dyn Error>> {
    eprintln!("\nNo supported agent CLI (claude, codex, gemini, aid) was found on PATH.");
    let raw = read_line("Create a profile anyway? Enter a name [default] (or 'skip'): ")?;
    if raw.eq_ignore_ascii_case("skip") {
        return Ok(());
    }
    let profile = if raw.is_empty() {
        "default".to_owned()
    } else {
        raw.to_ascii_lowercase()
    };
    out.profiles.push(profile);
    Ok(())
}

pub(crate) fn normalize_server_input(raw: &str) -> Result<String, Box<dyn Error>> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Server URL is required; pass --server <url> or deploy one at https://hiboss.org/docs/self-host/".into());
    }
    let candidate = if trimmed.contains("://") {
        trimmed.to_owned()
    } else {
        format!("https://{trimmed}")
    };
    selection::normalize_server(&candidate)
}

fn read_line(prompt: &str) -> Result<String, Box<dyn Error>> {
    eprint!("{prompt}");
    io::stderr().flush()?;
    let mut line = String::new();
    io::stdin().read_line(&mut line)?;
    Ok(line.trim().to_owned())
}

fn read_secret(prompt: &str) -> Result<String, Box<dyn Error>> {
    eprint!("{prompt}");
    io::stderr().flush()?;
    let _guard = EchoGuard::disable();
    let mut line = String::new();
    io::stdin().read_line(&mut line)?;
    eprintln!();
    Ok(line.trim().to_owned())
}

struct EchoGuard {
    #[cfg(unix)]
    original: Option<libc::termios>,
}

impl EchoGuard {
    fn disable() -> Self {
        #[cfg(unix)]
        {
            use std::os::fd::AsRawFd;
            let fd = io::stdin().as_raw_fd();
            let mut term = std::mem::MaybeUninit::<libc::termios>::uninit();
            // SAFETY: tcgetattr initializes `term` when it returns 0 on a valid tty fd.
            if unsafe { libc::tcgetattr(fd, term.as_mut_ptr()) } == 0 {
                let original = unsafe { term.assume_init() };
                let mut muted = original;
                muted.c_lflag &= !libc::ECHO;
                // SAFETY: `muted` is a valid termios copy from `tcgetattr`.
                if unsafe { libc::tcsetattr(fd, libc::TCSANOW, &muted) } == 0 {
                    return Self { original: Some(original) };
                }
            }
            Self { original: None }
        }
        #[cfg(not(unix))]
        {
            Self {}
        }
    }
}

impl Drop for EchoGuard {
    fn drop(&mut self) {
        #[cfg(unix)]
        if let Some(original) = self.original.take() {
            use std::os::fd::AsRawFd;
            let fd = io::stdin().as_raw_fd();
            // SAFETY: restores the saved termios captured by `tcgetattr`.
            unsafe {
                libc::tcsetattr(fd, libc::TCSANOW, &original);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::normalize_server_input;

    #[test]
    fn normalizes_bare_hostname_and_preserves_explicit_scheme() {
        assert_eq!(
            normalize_server_input("hiboss-server.alice.workers.dev/").unwrap(),
            "https://hiboss-server.alice.workers.dev"
        );
        assert_eq!(
            normalize_server_input("  http://127.0.0.1:8787/  ").unwrap(),
            "http://127.0.0.1:8787"
        );
        assert!(normalize_server_input("   ").is_err());
    }
}
