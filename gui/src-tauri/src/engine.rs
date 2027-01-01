// CodeReady GUI: starting the scripts.
//
// The GUI knows nothing about packages. codeready.sh and codeready.ps1 do all
// the work, so the terminal and the window always behave the same. The scripts
// are built into the program and written to a cache folder at start-up: an
// installed .deb, .AppImage, .msi or .dmg has no repository next to it.

use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::OnceLock;

pub const CODEREADY_SH: &str = include_str!("../../../codeready.sh");
pub const DEFINITIONS_SH: &str = include_str!("../../../definitions.sh");
#[cfg(windows)]
const CODEREADY_PS1: &str = include_str!("../../../codeready.ps1");

pub fn home_dir() -> PathBuf {
    let key = if cfg!(windows) { "USERPROFILE" } else { "HOME" };
    std::env::var_os(key).map(PathBuf::from).unwrap_or_else(std::env::temp_dir)
}

/// The scripts with Unix line endings, whatever the checkout they were built from had.
pub fn unix(text: &str) -> String {
    text.replace("\r\n", "\n")
}

fn script_dir() -> Result<PathBuf, String> {
    static DIR: OnceLock<Result<PathBuf, String>> = OnceLock::new();
    DIR.get_or_init(|| {
        let base = if cfg!(windows) {
            std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(home_dir)
        } else if cfg!(target_os = "macos") {
            home_dir().join("Library/Caches")
        } else {
            std::env::var_os("XDG_CACHE_HOME").map(PathBuf::from).unwrap_or_else(|| home_dir().join(".cache"))
        };
        let dir = base.join("codeready").join(env!("CARGO_PKG_VERSION"));
        let write = || -> std::io::Result<()> {
            std::fs::create_dir_all(&dir)?;
            std::fs::write(dir.join("codeready.sh"), unix(CODEREADY_SH))?;
            std::fs::write(dir.join("definitions.sh"), unix(DEFINITIONS_SH))?;
            #[cfg(windows)]
            std::fs::write(dir.join("codeready.ps1"), CODEREADY_PS1)?;
            Ok(())
        };
        write().map(|_| dir.clone()).map_err(|e| format!("Could not write to {}: {e}", dir.display()))
    })
    .clone()
}

/// An AppImage points library paths at its own bundle. pacman, flatpak and
/// python must not inherit that.
#[cfg(target_os = "linux")]
fn clean_appimage_env(cmd: &mut Command) {
    let Some(appdir) = std::env::var("APPDIR").ok().filter(|d| !d.is_empty()) else { return };
    for (key, value) in std::env::vars() {
        if key == "APPDIR" || key == "APPIMAGE" || !value.contains(&appdir) {
            continue;
        }
        let rest: Vec<&str> = value.split(':').filter(|p| !p.is_empty() && !p.contains(&appdir)).collect();
        if rest.is_empty() { cmd.env_remove(&key); } else { cmd.env(&key, rest.join(":")); }
    }
}

/// Helper programs must not flash a console window on Windows.
pub fn quiet(cmd: &mut Command) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    #[cfg(target_os = "linux")]
    clean_appimage_env(cmd);
    let _ = cmd;
}

#[cfg(not(windows))]
fn find_bash() -> Result<PathBuf, String> {
    if cfg!(target_os = "macos") {
        // macOS still ships bash 3.2 from 2007
        for p in ["/opt/homebrew/bin/bash", "/usr/local/bin/bash"] {
            if Path::new(p).exists() { return Ok(p.into()); }
        }
        return Err("needs-bash".into());
    }
    for p in ["/bin/bash", "/usr/bin/bash", "/run/current-system/sw/bin/bash"] {
        if Path::new(p).exists() { return Ok(p.into()); }
    }
    Err("bash is missing on this system.".into())
}

/// The script for this computer, with arguments.
pub fn local_command(args: &[String]) -> Result<Command, String> {
    let dir = script_dir()?;
    #[cfg(windows)]
    let mut cmd = {
        let mut c = Command::new("powershell");
        c.args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File"]).arg(dir.join("codeready.ps1"));
        c
    };
    #[cfg(not(windows))]
    let mut cmd = {
        let mut c = Command::new(find_bash()?);
        c.arg(dir.join("codeready.sh"));
        c
    };
    cmd.args(args).current_dir(home_dir());
    quiet(&mut cmd);
    Ok(cmd)
}

// ─── Reading definitions.sh ──────────────────────────────────────

#[derive(serde::Serialize, Clone, Debug)]
pub struct Profile {
    pub id: u32,
    pub name: String,
    pub name_tr: String,
    pub keys: Vec<String>,
}

fn quoted_rows() -> impl Iterator<Item = Vec<&'static str>> {
    DEFINITIONS_SH.lines().filter_map(|l| l.trim().strip_prefix('"')?.strip_suffix('"')).map(|l| l.split('|').collect())
}

pub fn profiles() -> Vec<Profile> {
    quoted_rows()
        .filter(|f| f.len() == 4)
        .filter_map(|f| Some(Profile {
            id: f[0].parse().ok()?,
            name: f[1].into(),
            name_tr: f[2].into(),
            keys: f[3].split_whitespace().map(String::from).collect(),
        }))
        .collect()
}

/// key -> versions, the default first.
pub fn versions() -> std::collections::BTreeMap<&'static str, Vec<&'static str>> {
    quoted_rows().filter(|f| f.len() == 3).map(|f| (f[0], f[1].split_whitespace().collect())).collect()
}

/// Only keys from the catalog ever reach a command line.
pub fn is_known_key(spec: &str) -> bool {
    let (key, version) = spec.split_once('@').unwrap_or((spec, ""));
    version.len() <= 12
        && version.chars().all(|c| c.is_ascii_alphanumeric() || c == '.')
        && quoted_rows().any(|f| f.len() == 7 && f[1] == key)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_profile_uses_known_keys() {
        let all = profiles();
        assert_eq!(all.len(), 15);
        for p in &all {
            assert!(!p.name_tr.is_empty());
            for k in &p.keys { assert!(is_known_key(k), "{k} in profile {}", p.id); }
        }
    }

    #[test]
    fn versions_belong_to_known_keys() {
        let v = versions();
        assert_eq!(v["java"][0], "25");
        for (k, list) in &v { for n in list { assert!(is_known_key(&format!("{k}@{n}"))); } }
    }

    #[test]
    fn rejects_anything_that_is_not_a_key() {
        assert!(is_known_key("python@3.14"));
        for bad in ["", "nope", "go;id", "python@$(id)", "python@3.14 x", "--yes", "go\nrust"] {
            assert!(!is_known_key(bad), "{bad:?}");
        }
    }
}
