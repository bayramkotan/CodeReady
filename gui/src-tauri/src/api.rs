// CodeReady GUI: what the window can ask for. The desktop app and the web
// server both call `handle`, so there is one list of operations.

use crate::{engine, jobs, shortcut, ssh};
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Deserialize)]
struct Target {
    /// None: this computer
    #[serde(default)]
    host: Option<ssh::Host>,
    /// Password or key passphrase. Kept in memory only.
    #[serde(default)]
    secret: String,
}

fn field<T: serde::de::DeserializeOwned>(args: &Value, name: &str) -> Result<T, String> {
    serde_json::from_value(args.get(name).cloned().unwrap_or(Value::Null)).map_err(|e| format!("{name}: {e}"))
}

fn scan(target: Target) -> Result<Value, String> {
    let args = ["--scan-json".to_string()];
    let text = match target.host {
        Some(h) => ssh::output(&h, &target.secret, &args)?,
        None => {
            let out = engine::local_command(&args)?.stdin(std::process::Stdio::null()).output().map_err(|e| e.to_string())?;
            String::from_utf8_lossy(&out.stdout).into_owned()
        }
    };
    // A login script may print something of its own first
    let line = text.lines().rev().find(|l| l.trim_start().starts_with("{\"version\"")).ok_or("The scan gave no result.")?;
    serde_json::from_str(line).map_err(|e| format!("The scan result could not be read: {e}"))
}

pub fn handle(op: &str, args: Value) -> Result<Value, String> {
    let text = |name: &str| args.get(name).and_then(Value::as_str).unwrap_or("").to_string();
    match op {
        "info" => Ok(json!({
            "version": env!("CARGO_PKG_VERSION"),
            "os": std::env::consts::OS,
            "user": std::env::var("USER").or_else(|_| std::env::var("USERNAME")).unwrap_or_default(),
            "profiles": engine::profiles(),
            "versions": engine::versions(),
            "hosts": ssh::load_hosts(),
        })),
        "scan" => scan(field(&args, "target")?),
        "job_start" => {
            let t: Target = field(&args, "target")?;
            let keys: Vec<String> = field(&args, "keys")?;
            jobs::start(t.host.map(|h| (h, t.secret)), &text("action"), &keys, &text("sudo")).map(|id| json!(id))
        }
        "job_poll" => Ok(json!(jobs::poll(field(&args, "id")?, field(&args, "from")?)?)),
        "job_stop" => jobs::stop(field(&args, "id")?).map(|_| Value::Null),
        "host_save" => ssh::save_host(field(&args, "host")?, &text("previous")).map(|h| json!(h)),
        "host_delete" => ssh::delete_host(&text("label")).map(|h| json!(h)),
        "shortcut" => shortcut::create().map(|m| json!(m)),
        _ => Err(format!("Unknown operation: {op}")),
    }
}
