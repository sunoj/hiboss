// Installs discoverable, refreshable HiBoss guidance for Codex and Claude agents.
// Exports SetupAgentsArgs, run, and embedded panel guide text.
// Dependencies: clap, dirs, and filesystem operations; no credentials or network.

use clap::Args;
use std::{
    error::Error,
    fs,
    io::Write,
    path::{Path, PathBuf},
};

pub const PANEL_GUIDE: &str = include_str!("../../resources/panel-agent-guide.md");
const BEGIN: &str = "<!-- hiboss:panels:begin -->";
const END: &str = "<!-- hiboss:panels:end -->";
pub(crate) const PROMPT: &str = include_str!("../../resources/agent-instructions.md");
const COMMUNICATION_BEGIN: &str = "<!-- hiboss:begin -->";
const COMMUNICATION_END: &str = "<!-- hiboss:end -->";

#[derive(Debug, Args)]
pub struct SetupAgentsArgs {
    #[arg(long, help = "Preview destinations and the managed global instruction block")]
    pub dry_run: bool,
    #[arg(long, help = "Agent home directory (default: current user's home)")]
    pub home_dir: Option<PathBuf>,
}

pub fn run(args: &SetupAgentsArgs) -> Result<(), Box<dyn Error>> {
    let home = args.home_dir.clone().or_else(dirs::home_dir).ok_or("Cannot find agent home directory")?;
    let guide = home.join(".config/hiboss/panel-agent-guide.md");
    let paths = [home.join(".codex/AGENTS.md"), home.join(".claude/CLAUDE.md")];
    let mut updates = Vec::new();
    for path in paths {
        let existing = if path.exists() { fs::read_to_string(&path)? } else { String::new() };
        updates.push((path, managed_content(&existing, false)?));
    }
    updates.push((guide, PANEL_GUIDE.to_owned()));
    if args.dry_run { println!("{PROMPT}\n"); }
    for (path, content) in updates {
        if args.dry_run { println!("Would update {}", path.display()); }
        else { write_atomic(&path, &content)?; println!("Updated {}", path.display()); }
    }
    Ok(())
}

fn replace_block(
    existing: &str,
    begin: &str,
    end: &str,
    replacement: &str,
) -> Result<String, Box<dyn Error>> {
    let starts: Vec<_> = existing.match_indices(begin).collect();
    let ends: Vec<_> = existing.match_indices(end).collect();
    if starts.is_empty() && ends.is_empty() { return Ok(existing.to_owned()); }
    if starts.len() != 1 || ends.len() != 1 || starts[0].0 >= ends[0].0 {
        return Err("Invalid HiBoss instruction block; repair its markers first".into());
    }
    let mut content = existing.to_owned();
    content.replace_range(starts[0].0..ends[0].0 + end.len(), replacement);
    Ok(content)
}

fn managed_content(existing: &str, remove: bool) -> Result<String, Box<dyn Error>> {
    let content = replace_block(existing, COMMUNICATION_BEGIN, COMMUNICATION_END, "")?;
    let replacement = if remove { "" } else { PROMPT.trim_end() };
    let updated = replace_block(&content, BEGIN, END, replacement)?;
    if remove || content.contains(BEGIN) { return Ok(updated); }
    Ok(format!("{}\n\n{}\n", updated.trim_end(), PROMPT.trim_end()))
}

/// Whether the file holds one well-formed HiBoss guidance block, which hook setup leaves as it
/// is. Damaged markers fall through to the path that reports them.
pub(crate) fn has_managed_block(path: &Path) -> bool {
    let Ok(content) = fs::read_to_string(path) else { return false };
    let (starts, ends) = (content.matches(BEGIN).count(), content.matches(END).count());
    starts == 1 && ends == 1 && content.find(BEGIN) < content.find(END)
}

/// Adds the runtime's profile line to a kept block that lacks it, changing nothing else.
pub(crate) fn ensure_profile_line(path: &Path, profile: &str) -> Result<(), Box<dyn Error>> {
    let mut content = fs::read_to_string(path)?;
    let line = profile_line(profile);
    if content.contains(&line) {
        return Ok(());
    }
    let end = content.find(END).ok_or("Missing HiBoss guidance marker")?;
    content.insert_str(end, &line);
    write_atomic(path, &content)
}

fn profile_line(profile: &str) -> String {
    format!("- For this runtime, prefix every HiBoss command with `HIBOSS_PROFILE={profile}`.\n")
}

pub(crate) fn install_panel_guide() -> Result<(), Box<dyn Error>> {
    let home = dirs::home_dir().ok_or("Cannot find agent home directory")?;
    let guide = home.join(".config/hiboss/panel-agent-guide.md");
    write_atomic(&guide, PANEL_GUIDE)
}

pub(crate) fn apply_prompt_changes(path: &Path, remove: bool) -> Result<(), Box<dyn Error>> {
    if remove && !path.exists() { return Ok(()); }
    let existing = if path.exists() { fs::read_to_string(path)? } else { String::new() };
    let content = managed_content(&existing, remove)?;
    write_atomic(path, &content)?;
    Ok(())
}

pub(crate) fn apply_profile_prompt_changes(path: &Path, profile: &str) -> Result<(), Box<dyn Error>> {
    let existing = if path.exists() { fs::read_to_string(path)? } else { String::new() };
    let mut content = managed_content(&existing, false)?;
    let end = content.find(END).ok_or("Missing HiBoss guidance marker")?;
    content.insert_str(end, &profile_line(profile));
    write_atomic(path, &content)?;
    Ok(())
}

pub(crate) fn write_atomic(path: &Path, content: &str) -> Result<(), Box<dyn Error>> {
    let resolved = resolve_write_path(path)?;
    let parent = resolved.parent().ok_or("Invalid instruction destination")?;
    fs::create_dir_all(parent).map_err(|error| atomic_write_error(path, &resolved, error))?;
    let name = resolved
        .file_name()
        .ok_or("Invalid instruction destination")?;
    let temporary = parent.join(format!(
        ".{}.hiboss-{}.tmp",
        name.to_string_lossy(),
        std::process::id()
    ));
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temporary)
        .map_err(|error| atomic_write_error(path, &resolved, error))?;
    file.write_all(content.as_bytes())
        .map_err(|error| atomic_write_error(path, &resolved, error))?;
    file.sync_all()
        .map_err(|error| atomic_write_error(path, &resolved, error))?;
    drop(file);
    if resolved.exists() {
        let permissions = fs::metadata(&resolved)
            .map_err(|error| atomic_write_error(path, &resolved, error))?
            .permissions();
        fs::set_permissions(&temporary, permissions)
            .map_err(|error| atomic_write_error(path, &resolved, error))?;
    }
    fs::rename(temporary, &resolved)
        .map_err(|error| atomic_write_error(path, &resolved, error))?;
    Ok(())
}

fn atomic_write_error(path: &Path, resolved: &Path, error: std::io::Error) -> Box<dyn Error> {
    if path == resolved {
        return error.into();
    }
    format!(
        "Cannot safely update symlink {} -> {}: {error}",
        path.display(),
        resolved.display()
    )
    .into()
}

fn resolve_write_path(path: &Path) -> Result<PathBuf, Box<dyn Error>> {
    let metadata = match fs::symlink_metadata(path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            return Ok(path.to_path_buf());
        }
        Err(error) => return Err(error.into()),
    };
    if !metadata.file_type().is_symlink() {
        return Ok(path.to_path_buf());
    }
    let link_target = fs::read_link(path)?;
    let target = path
        .parent()
        .ok_or("Invalid instruction destination")?
        .join(link_target);
    fs::canonicalize(path).map_err(|error| {
        format!(
            "Cannot safely update symlink {} -> {}: resolved target is unavailable: {error}",
            path.display(),
            target.display()
        )
        .into()
    })
}

#[cfg(test)]
mod tests {
    use super::{PANEL_GUIDE, PROMPT, managed_content};

    #[test]
    fn installed_guidance_links_acknowledgements_to_boss_replies() {
        let installed = managed_content("Existing guidance", false).expect("valid guidance");
        for text in [installed.as_str(), PROMPT, PANEL_GUIDE] {
            assert!(text.contains("hiboss reply <reply-id>"));
            assert!(text.contains("hiboss react <reply-id> 👍"));
        }
        assert!(installed.starts_with("Existing guidance"));
        assert!(PROMPT.contains("```copy"), "agents learn the copy block syntax");
        assert!(PROMPT.contains("`hiboss-card`"), "agents learn the message card fence");
    }
}
