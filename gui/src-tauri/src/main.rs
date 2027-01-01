// CodeReady: the desktop app (Tauri v2)
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod api;
mod engine;
mod jobs;
mod shortcut;
mod ssh;

#[tauri::command]
async fn api(op: String, args: serde_json::Value) -> Result<serde_json::Value, String> {
    tauri::async_runtime::spawn_blocking(move || api::handle(&op, args)).await.map_err(|e| e.to_string())?
}

fn main() {
    if ssh::answer_askpass() { return; }
    tauri::Builder::default()
        .invoke_handler(tauri::generate_handler![api])
        .run(tauri::generate_context!())
        .expect("CodeReady could not open its window");
}
