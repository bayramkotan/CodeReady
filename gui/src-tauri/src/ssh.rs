// CodeReady GUI: other machines over SSH.
//
// Uses the system's own ssh program, so ~/.ssh/config, known_hosts, the agent
// and hardware keys work as they do in a terminal. A password never appears on
// a command line, where every user of the machine could read it: ssh asks this
// very program for it (SSH_ASKPASS) and gets it from the environment.

use crate::engine;
use serde::{Deserialize, Serialize};
use std::io::Write;
use std::process::{Command, Stdio};

pub const ASKPASS_FLAG: &str = "CODEREADY_ASKPASS";
const ASKPASS_VALUE: &str = "CODEREADY_ASKPASS_VALUE";

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq)]
pub struct Host {
    #[serde(default)]
    pub label: String,
    pub host: String,
    #[serde(default)]
    pub user: String,
    #[serde(default = "default_port")]
    pub port: u16,
    /// key, agent or password
    #[serde(default = "default_auth")]
    pub auth: String,
    #[serde(default)]
    pub key: String,
    /// user@host[:port]
    #[serde(default)]
    pub jump: String,
    /// Older versions wrote 0 and 1.
    #[serde(default, deserialize_with = "flag")]
    pub strict: bool,
}

fn default_port() -> u16 { 22 }
fn default_auth() -> String { "key".into() }
fn flag<'de, D: serde::Deserializer<'de>>(d: D) -> Result<bool, D::Error> {
    Ok(match serde_json::Value::deserialize(d)? {
        serde_json::Value::Bool(b) => b,
        serde_json::Value::Number(n) => n.as_i64() != Some(0),
        _ => false,
    })
}

/// Called first thing in main(): when ssh started us to ask for the password,
/// print it and stop.
pub fn answer_askpass() -> bool {
    if std::env::var_os(ASKPASS_FLAG).is_none() { return false; }
    println!("{}", std::env::var(ASKPASS_VALUE).unwrap_or_default());
    true
}

impl Host {
    /// Refuses anything ssh could read as an option, like "-oProxyCommand=...".
    pub fn check(&self) -> Result<(), String> {
        let ok = |s: &str, extra: &str| !s.starts_with('-') && s.chars().all(|c| c.is_ascii_alphanumeric() || "_.".contains(c) || extra.contains(c));
        if self.host.is_empty() || !ok(&self.host, ":%-") { return Err(format!("\"{}\" is not a host name.", self.host)); }
        if !ok(&self.user, "-") { return Err(format!("\"{}\" is not a user name.", self.user)); }
        if !ok(&self.jump, "@:,%-") { return Err(format!("\"{}\" is not a jump host.", self.jump)); }
        if self.port == 0 { return Err("Port 0 does not exist.".into()); }
        Ok(())
    }

    fn target(&self) -> String {
        if self.user.is_empty() { self.host.clone() } else { format!("{}@{}", self.user, self.host) }
    }

    /// ssh with every option set; the remote command still has to be added.
    fn command(&self, secret: &str) -> Result<Command, String> {
        self.check()?;
        let mut c = Command::new("ssh");
        c.args(["-T", "-o", "ConnectTimeout=12", "-o", "ServerAliveInterval=30", "-o", "ServerAliveCountMax=3", "-o", "NumberOfPasswordPrompts=1"]);
        c.args(["-o", if self.strict { "StrictHostKeyChecking=yes" } else { "StrictHostKeyChecking=accept-new" }]);
        c.args(["-p", &self.port.to_string()]);
        if !self.jump.is_empty() { c.args(["-J", &self.jump]); }
        if self.auth == "key" && !self.key.is_empty() {
            let key = match self.key.strip_prefix('~') {
                Some(rest) => engine::home_dir().join(rest.trim_start_matches(['/', '\\'])),
                None => self.key.clone().into(),
            };
            c.arg("-i").arg(key).args(["-o", "IdentitiesOnly=yes"]);
        }
        if self.auth == "password" {
            c.args(["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive"]);
        }
        if secret.is_empty() {
            c.args(["-o", "BatchMode=yes"]); // fail at once instead of waiting for an answer
        } else {
            let me = std::env::current_exe().map_err(|e| e.to_string())?;
            c.env("SSH_ASKPASS", me).env("SSH_ASKPASS_REQUIRE", "force").env(ASKPASS_FLAG, "1").env(ASKPASS_VALUE, secret);
            if std::env::var_os("DISPLAY").is_none() { c.env("DISPLAY", ":0"); } // OpenSSH before 8.4 wants one
        }
        engine::quiet(&mut c);
        c.arg("--").arg(self.target());
        Ok(c)
    }

    /// Runs codeready.sh on the other machine. The caller must feed `payload()`
    /// to the standard input. The scripts are deleted there at the end.
    pub fn codeready(&self, secret: &str, args: &[String]) -> Result<Command, String> {
        // No single quotes inside: the whole program is one single-quoted word, which
        // means the same to bash, zsh, fish and sh.
        const BOOT: &str = r#"IFS= read -r pw; d=$(mktemp -d "${TMPDIR:-/tmp}/codeready.XXXXXX") || exit 70; trap "rm -rf \"$d\"" EXIT; tar -xf - -C "$d" || exit 71; b=bash; for x in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x "$x" ] && b=$x && break; done; if [ -n "$pw" ]; then printf "%s\n" "$pw" | "$b" "$d/codeready.sh" --sudo-stdin "$@"; else "$b" "$d/codeready.sh" "$@" </dev/null; fi"#;
        debug_assert!(!BOOT.contains('\''));
        for a in args {
            if !a.chars().all(|c| c.is_ascii_alphanumeric() || "-_@.".contains(c)) { return Err(format!("\"{a}\" cannot be sent.")); }
        }
        let mut c = self.command(secret)?;
        c.arg(format!("bash -c '{BOOT}' codeready {}", args.join(" ")));
        Ok(c)
    }
}

/// What the remote side reads: one line with the sudo password (may be empty),
/// then a tar archive with the two scripts.
pub fn payload(sudo: &str) -> std::io::Result<Vec<u8>> {
    let mut out = format!("{}\n", sudo.replace(['\n', '\r'], "")).into_bytes();
    let mut tar = tar::Builder::new(&mut out);
    for (name, text) in [("codeready.sh", engine::CODEREADY_SH), ("definitions.sh", engine::DEFINITIONS_SH)] {
        let text = engine::unix(text);
        let mut h = tar::Header::new_ustar();
        h.set_size(text.len() as u64);
        h.set_mode(0o700);
        tar.append_data(&mut h, name, text.as_bytes())?;
    }
    tar.finish()?;
    drop(tar);
    Ok(out)
}

/// ssh's messages, in words that say what to do.
pub fn explain(stderr: &str) -> String {
    let s = stderr.to_lowercase();
    let has = |t: &str| s.contains(t);
    if has("remote host identification has changed") {
        "This machine's identity changed since last time. If you reinstalled it, remove the old one with ssh-keygen -R and try again.".into()
    } else if has("host key verification failed") {
        "This machine is not in known_hosts yet, and strict checking is on.".into()
    } else if has("permission denied") || has("too many authentication failures") {
        "Sign-in refused. Check the user name and the key or password.".into()
    } else if has("connection refused") {
        "Nothing answers on that port. Is the SSH server running?".into()
    } else if has("timed out") {
        "No answer. The machine is off, unreachable, or behind a firewall.".into()
    } else if has("could not resolve") || has("not known") {
        "That host name does not exist.".into()
    } else if has("no route to host") || has("network is unreachable") {
        "There is no route to that machine from this network.".into()
    } else if has("needs bash 4") {
        "The Mac at the other end needs a newer bash: brew install bash".into()
    } else if has("identity file") && has("no such file") {
        "The key file does not exist.".into()
    } else {
        stderr.lines().rev().find(|l| !l.trim().is_empty()).unwrap_or("The SSH connection failed.").trim().to_string()
    }
}

/// Run to the end and return standard output.
pub fn output(host: &Host, secret: &str, args: &[String]) -> Result<String, String> {
    let mut child = host
        .codeready(secret, args)?
        .stdin(Stdio::piped()).stdout(Stdio::piped()).stderr(Stdio::piped())
        .spawn()
        .map_err(|_| "The ssh program is missing. Install the OpenSSH client.".to_string())?;
    let mut stdin = child.stdin.take().expect("piped");
    let data = payload("").map_err(|e| e.to_string())?;
    let feeder = std::thread::spawn(move || { let _ = stdin.write_all(&data); });
    let out = child.wait_with_output().map_err(|e| e.to_string())?;
    let _ = feeder.join();
    if out.status.success() { Ok(String::from_utf8_lossy(&out.stdout).into_owned()) } else { Err(explain(&String::from_utf8_lossy(&out.stderr))) }
}

// ─── Saved machines, shared with the terminal version ────────────

fn hosts_file() -> std::path::PathBuf { engine::home_dir().join(".codeready").join("remote-hosts.json") }

pub fn load_hosts() -> Vec<Host> {
    let Ok(text) = std::fs::read_to_string(hosts_file()) else { return vec![] };
    match serde_json::from_str::<serde_json::Value>(text.trim_start_matches('\u{feff}')) {
        Ok(serde_json::Value::Array(list)) => list.into_iter().filter_map(|v| serde_json::from_value(v).ok()).collect(),
        Ok(one) => serde_json::from_value(one).map(|h| vec![h]).unwrap_or_default(),
        Err(_) => vec![],
    }
}

fn write_hosts(hosts: &[Host]) -> Result<(), String> {
    let file = hosts_file();
    let err = |e: std::io::Error| format!("Could not save {}: {e}", file.display());
    std::fs::create_dir_all(file.parent().expect("has a parent")).map_err(err)?;
    let tmp = file.with_extension("new");
    std::fs::write(&tmp, serde_json::to_string_pretty(hosts).expect("plain data")).map_err(err)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o600)).map_err(err)?;
    }
    std::fs::rename(&tmp, &file).map_err(err)
}

/// Saves under host.label; `previous` is the label it had before editing.
pub fn save_host(mut host: Host, previous: &str) -> Result<Vec<Host>, String> {
    host.check()?;
    host.label = host.label.trim().to_string();
    if host.label.is_empty() { host.label = host.host.clone(); }
    let mut all = load_hosts();
    if host.label != previous && all.iter().any(|h| h.label == host.label) {
        return Err(format!("There is already a machine called {}.", host.label));
    }
    match all.iter().position(|h| !previous.is_empty() && h.label == previous) {
        Some(i) => all[i] = host,
        None => all.push(host),
    }
    write_hosts(&all)?;
    Ok(all)
}

pub fn delete_host(label: &str) -> Result<Vec<Host>, String> {
    let mut all = load_hosts();
    all.retain(|h| h.label != label);
    write_hosts(&all)?;
    Ok(all)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn option_injection_is_refused() {
        let h = |host: &str, user: &str, jump: &str| Host { host: host.into(), user: user.into(), jump: jump.into(), port: 22, ..Default::default() };
        assert!(h("10.0.0.5", "deploy", "").check().is_ok());
        assert!(h("fe80::1%eth0", "", "me@gate:2222").check().is_ok());
        for bad in [h("-oProxyCommand=id", "", ""), h("a b", "", ""), h("a;id", "", ""), h("a", "-l", ""), h("a", "", "-oX"), h("", "", "")] {
            assert!(bad.check().is_err(), "{bad:?}");
        }
    }

    #[test]
    fn arguments_cannot_leave_the_quotes() {
        let h = Host { host: "a".into(), port: 22, ..Default::default() };
        assert!(h.codeready("", &["--install".into(), "python@3.14".into()]).is_ok());
        assert!(h.codeready("", &["x'; id".into()]).is_err());
    }

    #[test]
    fn reads_what_older_versions_wrote() {
        let h: Host = serde_json::from_str(r#"{"label":"dev","host":"1.2.3.4","user":"root","port":22,"key":"","auth":"key","jump":"","strict":1}"#).unwrap();
        assert!(h.strict);
        let h: Host = serde_json::from_str(r#"{"host":"x"}"#).unwrap();
        assert_eq!((h.port, h.auth.as_str()), (22, "key"));
    }

    #[test]
    fn payload_starts_with_one_password_line() {
        let p = payload("a\nb").unwrap();
        assert!(p.starts_with(b"ab\ncodeready.sh\0"));
    }
}
