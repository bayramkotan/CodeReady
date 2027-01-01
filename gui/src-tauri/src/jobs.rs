// CodeReady GUI: installing and removing in the background.
//
// A job is one run of the script over a list of programs. The window asks for
// new lines a few times a second; that works the same in the desktop app and
// in the browser. Lines starting with "@@" are progress, the rest is output.

use crate::{engine, ssh};
use serde::Serialize;
use std::collections::HashMap;
use std::io::{BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{Child, Stdio};
use std::sync::{Arc, LazyLock, Mutex};

const MAX_LINES: usize = 20_000;

struct Job {
    lines: Vec<String>,
    dropped: usize,
    exit: Option<i32>,
    child: Arc<Mutex<Option<Child>>>,
    remote: bool,
    stop_file: PathBuf,
}

static JOBS: LazyLock<Mutex<HashMap<u64, Job>>> = LazyLock::new(Default::default);

#[derive(Serialize)]
pub struct Progress {
    pub lines: Vec<String>,
    pub next: usize,
    pub done: bool,
    pub exit: Option<i32>,
}

/// Progress bars redraw one line with \r, and colours are escape codes.
/// Keep what would be left on the screen.
fn tidy(raw: &[u8]) -> String {
    let text = String::from_utf8_lossy(raw);
    let last = text.trim_end_matches(['\r', '\n']).rsplit('\r').find(|p| !p.trim().is_empty()).unwrap_or("").to_string();
    let mut out = String::with_capacity(last.len());
    let mut chars = last.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\u{1b}' {
            if chars.peek() == Some(&'[') {
                chars.next();
                for c in chars.by_ref() { if ('@'..='~').contains(&c) { break; } }
            } else { chars.next(); }
        } else if c == '\t' || !c.is_control() { out.push(c); }
    }
    out
}

fn push(id: u64, line: String) {
    if let Some(job) = JOBS.lock().unwrap().get_mut(&id) {
        job.lines.push(line);
        if job.lines.len() > MAX_LINES {
            let n = MAX_LINES / 4;
            job.lines.drain(..n);
            job.dropped += n;
        }
    }
}

fn pump(id: u64, stream: impl Read + Send + 'static) -> std::thread::JoinHandle<()> {
    std::thread::spawn(move || {
        use std::io::BufRead;
        let mut reader = BufReader::new(stream);
        let mut buf = Vec::new();
        while matches!(reader.read_until(b'\n', &mut buf), Ok(n) if n > 0) {
            let line = tidy(&buf);
            if !line.trim().is_empty() { push(id, line); }
            buf.clear();
        }
    })
}

/// `host` is None for this computer.
pub fn start(host: Option<(ssh::Host, String)>, action: &str, keys: &[String], sudo: &str) -> Result<u64, String> {
    if action != "install" && action != "uninstall" { return Err("Unknown action.".into()); }
    if keys.is_empty() { return Err("Nothing selected.".into()); }
    if let Some(bad) = keys.iter().find(|k| !engine::is_known_key(k)) { return Err(format!("CodeReady does not know \"{bad}\".")); }

    static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
    let id = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let stop_file = std::env::temp_dir().join(format!("codeready-stop-{}-{id}", std::process::id()));

    let mut args = vec!["--stream".to_string(), format!("--{action}")];
    args.extend(keys.iter().cloned());
    let (mut cmd, input) = match &host {
        Some((h, secret)) => (h.codeready(secret, &args)?, ssh::payload(sudo).map_err(|e| e.to_string())?),
        None => {
            if !sudo.is_empty() { args.insert(0, "--sudo-stdin".into()); }
            let mut c = engine::local_command(&args)?;
            c.env("CODEREADY_STOP", &stop_file);
            (c, format!("{}\n", sudo.replace(['\n', '\r'], "")).into_bytes())
        }
    };
    let mut child = cmd
        .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("Could not start: {e}"))?;
    let (mut stdin, stdout, stderr) = (child.stdin.take().unwrap(), child.stdout.take().unwrap(), child.stderr.take().unwrap());
    let child = Arc::new(Mutex::new(Some(child)));
    JOBS.lock().unwrap().insert(id, Job { lines: vec![], dropped: 0, exit: None, child: child.clone(), remote: host.is_some(), stop_file: stop_file.clone() });

    std::thread::spawn(move || { let _ = stdin.write_all(&input); });
    let readers = [pump(id, stdout), pump(id, stderr)];
    std::thread::spawn(move || {
        for r in readers { let _ = r.join(); }
        let code = child.lock().unwrap().take().and_then(|mut c| c.wait().ok()).and_then(|s| s.code()).unwrap_or(-1);
        let _ = std::fs::remove_file(&stop_file);
        if let Some(job) = JOBS.lock().unwrap().get_mut(&id) {
            if code == 255 && job.remote {
                let why = ssh::explain(&job.lines.join("\n"));
                job.lines.push(format!("@@ error {why}"));
            }
            job.exit = Some(code);
        }
    });
    Ok(id)
}

pub fn poll(id: u64, from: usize) -> Result<Progress, String> {
    let mut jobs = JOBS.lock().unwrap();
    let job = jobs.get(&id).ok_or("This job is no longer known.")?;
    let next = job.dropped + job.lines.len();
    let p = Progress { lines: job.lines[from.saturating_sub(job.dropped).min(job.lines.len())..].to_vec(), next, done: job.exit.is_some(), exit: job.exit };
    if p.done && from >= next { jobs.remove(&id); } // everything has been read
    Ok(p)
}

/// This computer: stop after the current program, so that no package manager is
/// killed halfway. Another machine: close the connection.
pub fn stop(id: u64) -> Result<(), String> {
    let jobs = JOBS.lock().unwrap();
    let job = jobs.get(&id).ok_or("This job is no longer known.")?;
    if job.remote {
        if let Some(c) = job.child.lock().unwrap().as_mut() { let _ = c.kill(); }
        return Ok(());
    }
    std::fs::write(&job.stop_file, "").map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::tidy;

    #[test]
    fn output_is_reduced_to_what_stays_on_the_screen() {
        assert_eq!(tidy(b"\x1b[32m  ok\x1b[0m\r\n"), "  ok");
        assert_eq!(tidy(b" 10%\r 55%\r100%\n"), "100%");
        assert_eq!(tidy("yüklendi\n".as_bytes()), "yüklendi");
        assert_eq!(tidy(b"\n"), "");
    }
}
