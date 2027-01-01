// CodeReady: "Create shortcut". Puts the app on the desktop and in the
// application menu, with its own icon.

use std::path::{Path, PathBuf};

/// What the shortcut starts. Inside an AppImage the running program sits in a
/// temporary mount that is gone after closing, so the AppImage itself is used.
fn program() -> Result<PathBuf, String> {
    if let Some(p) = std::env::var_os("APPIMAGE").map(PathBuf::from).filter(|p| p.is_file()) { return Ok(p); }
    std::env::current_exe().map_err(|e| format!("Could not find the program itself: {e}"))
}

/// The browser version has to open the browser too.
fn is_web(program: &Path) -> bool { program.file_stem().is_some_and(|n| n.to_string_lossy().contains("web")) }

#[cfg(target_os = "linux")]
pub fn create() -> Result<String, String> {
    use std::os::unix::fs::PermissionsExt;
    let home = crate::engine::home_dir();
    let data = std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).filter(|p| p.is_absolute()).unwrap_or_else(|| home.join(".local/share"));
    let err = |e: std::io::Error| format!("The shortcut could not be written: {e}");

    let icons = data.join("icons/hicolor/256x256/apps");
    std::fs::create_dir_all(&icons).map_err(err)?;
    std::fs::write(icons.join("codeready.png"), include_bytes!("../icons/128x128@2x.png")).map_err(err)?;

    let program = program()?;
    let entry = desktop_entry(&program.to_string_lossy(), is_web(&program));
    let menu = data.join("applications");
    std::fs::create_dir_all(&menu).map_err(err)?;
    std::fs::write(menu.join("codeready.desktop"), &entry).map_err(err)?;

    // The desktop folder has a translated name on many systems: Masaüstü, Schreibtisch...
    let desktop = std::process::Command::new("xdg-user-dir").arg("DESKTOP").output().ok()
        .map(|o| PathBuf::from(String::from_utf8_lossy(&o.stdout).trim()))
        .filter(|p| p.is_dir() && *p != home)
        .or_else(|| Some(home.join("Desktop")).filter(|p| p.is_dir()));
    if let Some(dir) = &desktop {
        let file = dir.join("codeready.desktop");
        std::fs::write(&file, &entry).map_err(err)?;
        let _ = std::fs::set_permissions(&file, std::fs::Permissions::from_mode(0o755));
        // GNOME shows an untrusted launcher as a text file
        let _ = std::process::Command::new("gio").args(["set"]).arg(&file).args(["metadata::trusted", "true"]).output();
    }
    let _ = std::process::Command::new("update-desktop-database").arg(&menu).output();
    Ok(if desktop.is_some() { "desktop-and-menu" } else { "menu" }.into())
}

#[cfg(any(target_os = "linux", test))]
fn desktop_entry(program: &str, web: bool) -> String {
    // Quoting rules of the desktop entry specification
    let mut exec = String::new();
    for c in program.chars() {
        match c {
            '"' | '`' | '$' => { exec.push_str("\\\\"); exec.push(c); }
            '\\' => exec.push_str("\\\\\\\\"),
            '%' => exec.push_str("%%"),
            c => exec.push(c),
        }
    }
    format!(
        "[Desktop Entry]\nType=Application\nVersion=1.0\nName=CodeReady\nComment=Set up your development tools\nComment[tr]=Geliştirme araçlarını kur\nExec=\"{exec}\"{}\nIcon=codeready\nTerminal={web}\nCategories=Development;\nStartupWMClass=codeready-gui\n",
        if web { " --open" } else { "" }
    )
}

#[cfg(windows)]
pub fn create() -> Result<String, String> {
    let program = program()?;
    let mut cmd = std::process::Command::new("powershell");
    // The path travels in the environment, so no quoting can go wrong
    cmd.env("CR_TARGET", &program).env("CR_ARGS", if is_web(&program) { "--open" } else { "" }).args(["-NoProfile", "-NonInteractive", "-Command",
        "$ErrorActionPreference = 'Stop'; $w = New-Object -ComObject WScript.Shell; \
         foreach ($d in 'Desktop', 'Programs') { \
           $s = $w.CreateShortcut((Join-Path ([Environment]::GetFolderPath($d)) 'CodeReady.lnk')); \
           $s.TargetPath = $env:CR_TARGET; $s.Arguments = $env:CR_ARGS; $s.WorkingDirectory = Split-Path $env:CR_TARGET; \
           $s.IconLocation = $env:CR_TARGET + ',0'; $s.Description = 'Set up your development tools'; $s.Save() }"]);
    crate::engine::quiet(&mut cmd);
    let out = cmd.output().map_err(|e| e.to_string())?;
    if out.status.success() { Ok("desktop-and-menu".into()) } else { Err(format!("The shortcut could not be written: {}", String::from_utf8_lossy(&out.stderr).trim())) }
}

#[cfg(target_os = "macos")]
pub fn create() -> Result<String, String> {
    use std::os::unix::fs::PermissionsExt;
    let program = program()?;
    let desktop = crate::engine::home_dir().join("Desktop");
    let err = |e: std::io::Error| format!("The shortcut could not be written: {e}");
    if let Some(app) = program.ancestors().find(|p| p.extension().is_some_and(|e| e == "app")) {
        if app.starts_with("/Volumes") || app.to_string_lossy().contains("AppTranslocation") {
            return Err("Move CodeReady to the Applications folder first.".into());
        }
        let link = desktop.join("CodeReady.app");
        if link.is_symlink() { std::fs::remove_file(&link).map_err(err)?; }
        std::os::unix::fs::symlink(app, &link).map_err(err)?;
    } else {
        let file = desktop.join("CodeReady.command");
        std::fs::write(&file, format!("#!/bin/sh\nexec '{}' --open\n", program.to_string_lossy().replace('\'', "'\\''"))).map_err(err)?;
        std::fs::set_permissions(&file, std::fs::Permissions::from_mode(0o755)).map_err(err)?;
    }
    Ok("desktop".into())
}

#[cfg(test)]
mod tests {
    #[test]
    fn exec_line_is_quoted() {
        let e = super::desktop_entry("/home/a b/50% $x/CodeReady.AppImage", false);
        assert!(e.contains("Exec=\"/home/a b/50%% \\\\$x/CodeReady.AppImage\"\n"), "{e}");
        assert!(super::desktop_entry("/x/codeready-web", true).contains("codeready-web\" --open\n"));
    }
}
