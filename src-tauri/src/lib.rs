#[tauri::command]
fn greet(name: &str) -> String {
    let snapped = sim_core::snap_to_frame(10_000, 60);
    let ready_sum = sim_data::crate_ready()
        + sim_dsl::crate_ready()
        + sim_optimizer::crate_ready()
        + sim_storage::crate_ready();
    format!("Hello, {name}! Engine snap: {snapped} us (modules check: {ready_sum})")
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let res = tauri::Builder::default()
        .plugin(tauri_plugin_log::Builder::new().build())
        .invoke_handler(tauri::generate_handler![greet])
        .run(tauri::generate_context!());

    if let Err(err) = res {
        eprintln!("error while running tauri application: {err}");
        std::process::exit(1);
    }
}
