// CodeReady: the same window in a browser.
//
//   codeready-web            http://127.0.0.1:3500, this computer only
//   codeready-web --lan      also for other devices, with the secret link it prints
//   codeready-web --open     opens the browser as well
//
// Whoever reaches this server can install and remove software, so:
//   - without --lan it listens on this computer only,
//   - with --lan every request from another device needs the key in the link,
//   - web pages from elsewhere cannot use it (no CORS, and Host and Origin are checked).

mod api;
mod engine;
mod jobs;
mod shortcut;
mod ssh;

use actix_files as fs;
use actix_web::{web, App, HttpRequest, HttpResponse, HttpServer};
use std::path::PathBuf;

const PORT: u16 = 3500;

struct Access { key: String }

fn is_local_name(host: &str) -> bool {
    let name = host.rsplit_once(':').filter(|(_, p)| p.chars().all(|c| c.is_ascii_digit())).map_or(host, |(h, _)| h);
    matches!(name, "localhost" | "127.0.0.1" | "[::1]")
}

fn allowed(key: &str, from_here: bool, host: &str, origin: Option<&str>, given: Option<&str>) -> bool {
    if given.is_some_and(|g| g.len() == key.len() && g.bytes().zip(key.bytes()).fold(0, |a, (x, y)| a | (x ^ y)) == 0) { return true; }
    let origin_ok = origin.is_none_or(|o| o.split_once("://").is_some_and(|(_, h)| h == host || h == "localhost:5173"));
    from_here && is_local_name(host) && origin_ok
}

async fn call(req: HttpRequest, op: web::Path<String>, args: web::Json<serde_json::Value>, access: web::Data<Access>) -> HttpResponse {
    let header = |n: &str| req.headers().get(n).and_then(|v| v.to_str().ok());
    let from_here = req.peer_addr().is_some_and(|a| a.ip().is_loopback());
    if !allowed(&access.key, from_here, header("host").unwrap_or(""), header("origin"), header("x-codeready-key")) {
        return HttpResponse::Forbidden().json(serde_json::json!({ "error": "Open CodeReady with the full link that the server printed." }));
    }
    match web::block(move || api::handle(&op, args.into_inner())).await {
        Ok(Ok(v)) => HttpResponse::Ok().json(v),
        Ok(Err(e)) => HttpResponse::BadRequest().json(serde_json::json!({ "error": e })),
        Err(e) => HttpResponse::InternalServerError().json(serde_json::json!({ "error": e.to_string() })),
    }
}

fn find_dist() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok().and_then(|p| p.parent().map(PathBuf::from));
    [exe.map(|d| d.join("dist")), Some("dist".into()), Some("../dist".into()), Some(PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../dist"))]
        .into_iter().flatten().find(|d| d.join("index.html").is_file())
}

fn open_browser(url: &str) {
    let (program, args): (&str, Vec<&str>) = if cfg!(windows) { ("cmd", vec!["/c", "start", "", url]) } else if cfg!(target_os = "macos") { ("open", vec![url]) } else { ("xdg-open", vec![url]) };
    let _ = std::process::Command::new(program).args(args).spawn();
}

/// Started with sudo (older instructions said so): carry on as the person who
/// typed it, so nothing is installed into root's home folder.
#[cfg(unix)]
fn leave_root() {
    use std::os::unix::process::CommandExt;
    let user = std::env::var("SUDO_USER").unwrap_or_default();
    let root = std::process::Command::new("id").arg("-u").output().is_ok_and(|o| o.stdout.trim_ascii() == b"0");
    if !root || user.is_empty() || user == "root" || std::env::var_os("CODEREADY_AS_ROOT").is_some() { return; }
    let Ok(exe) = std::env::current_exe() else { return };
    let e = std::process::Command::new("sudo").args(["-H", "-u", &user, "--"]).arg(exe).args(std::env::args_os().skip(1)).exec();
    eprintln!("Could not continue as {user}: {e}");
}

#[actix_web::main]
async fn main() -> std::io::Result<()> {
    if ssh::answer_askpass() { return Ok(()); }
    #[cfg(unix)]
    leave_root();
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (lan, open) = (args.iter().any(|a| a == "--lan"), args.iter().any(|a| a == "--open"));
    let Some(dist) = find_dist() else {
        eprintln!("The interface has not been built yet. In the gui folder, run: npm install && npm run build");
        std::process::exit(1);
    };

    let mut raw = [0u8; 16];
    getrandom::fill(&mut raw).map_err(|e| std::io::Error::other(e.to_string()))?;
    let key: String = raw.iter().map(|b| format!("{b:02x}")).collect();

    println!("\n  CodeReady {}\n\n  This computer   http://127.0.0.1:{PORT}", env!("CARGO_PKG_VERSION"));
    if lan {
        let ip = local_ip_address::local_ip().map(|i| i.to_string()).unwrap_or_else(|_| "<address>".into());
        println!("  Other devices   http://{ip}:{PORT}/#key={key}\n\n  Anyone with that link can install software here. The connection is not\n  encrypted: use it on a network you trust.");
    } else {
        println!("  Other devices   start with --lan to allow them");
    }
    println!("\n  Ctrl+C stops it.\n");

    let access = web::Data::new(Access { key });
    let server = HttpServer::new(move || {
        App::new()
            .app_data(access.clone())
            .route("/api/{op}", web::post().to(call))
            .service(fs::Files::new("/", &dist).index_file("index.html"))
    })
    .bind((if lan { "0.0.0.0" } else { "127.0.0.1" }, PORT))?;
    if open { open_browser(&format!("http://127.0.0.1:{PORT}")); }
    server.run().await
}

#[cfg(test)]
mod tests {
    use super::allowed;

    #[test]
    fn who_may_use_the_server() {
        let k = "secret";
        // the browser on this computer
        assert!(allowed(k, true, "127.0.0.1:3500", None, None));
        assert!(allowed(k, true, "localhost:3500", Some("http://localhost:3500"), None));
        // a web page from elsewhere, and DNS rebinding
        assert!(!allowed(k, true, "127.0.0.1:3500", Some("https://evil.example"), None));
        assert!(!allowed(k, true, "evil.example:3500", Some("http://evil.example:3500"), None));
        // another device, without and with the key
        assert!(!allowed(k, false, "192.168.1.5:3500", None, None));
        assert!(!allowed(k, false, "127.0.0.1:3500", None, Some("secreT")));
        assert!(allowed(k, false, "192.168.1.5:3500", Some("http://192.168.1.5:3500"), Some("secret")));
    }
}
