use std::fs;
use std::path::PathBuf;
use std::process::Command;
use tauri::Manager;

const VAULT_FILENAME: &str = "wardrobe.json";

fn ensure_app_data_dir(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    let dir = app
        .path()
        .app_data_dir()
        .map_err(|e| format!("Failed to resolve app data directory: {e}"))?;
    if !dir.exists() {
        fs::create_dir_all(&dir)
            .map_err(|e| format!("Failed to create app data directory: {e}"))?;
    }
    Ok(dir)
}

#[tauri::command]
fn get_storage_dir(app: tauri::AppHandle) -> Result<String, String> {
    let dir = ensure_app_data_dir(&app)?;
    Ok(dir.to_string_lossy().into_owned())
}

#[tauri::command]
fn get_storage_path(app: tauri::AppHandle) -> Result<String, String> {
    let dir = ensure_app_data_dir(&app)?;
    Ok(dir.join(VAULT_FILENAME).to_string_lossy().into_owned())
}

#[tauri::command]
fn load_wardrobe_data(app: tauri::AppHandle) -> Result<Option<String>, String> {
    let dir = ensure_app_data_dir(&app)?;
    let file_path = dir.join(VAULT_FILENAME);
    if !file_path.exists() {
        return Ok(None);
    }
    let content = fs::read_to_string(&file_path)
        .map_err(|e| format!("Failed to read wardrobe vault: {e}"))?;
    Ok(Some(content))
}

#[tauri::command]
fn save_wardrobe_data(app: tauri::AppHandle, json: String) -> Result<(), String> {
    let dir = ensure_app_data_dir(&app)?;
    let target_path = dir.join(VAULT_FILENAME);
    let temp_path = dir.join("wardrobe.json.tmp");

    fs::write(&temp_path, json.as_bytes())
        .map_err(|e| format!("Failed to write temporary wardrobe vault: {e}"))?;
    fs::rename(&temp_path, &target_path)
        .map_err(|e| format!("Failed to finalize atomic wardrobe vault save: {e}"))?;
    Ok(())
}

#[tauri::command]
fn write_export_file(path: String, content: String) -> Result<(), String> {
    fs::write(&path, content.as_bytes())
        .map_err(|e| format!("Failed to export file to {path}: {e}"))
}

#[tauri::command]
fn read_import_file(path: String) -> Result<String, String> {
    fs::read_to_string(&path)
        .map_err(|e| format!("Failed to read import file {path}: {e}"))
}

#[tauri::command]
fn reveal_storage_dir(app: tauri::AppHandle) -> Result<(), String> {
    let dir = ensure_app_data_dir(&app)?;

    #[cfg(target_os = "macos")]
    {
        Command::new("open")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("Failed to open Finder: {e}"))?;
    }

    #[cfg(target_os = "windows")]
    {
        Command::new("explorer")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("Failed to open Explorer: {e}"))?;
    }

    #[cfg(target_os = "linux")]
    {
        Command::new("xdg-open")
            .arg(&dir)
            .spawn()
            .map_err(|e| format!("Failed to open file manager: {e}"))?;
    }

    Ok(())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![
            get_storage_dir,
            get_storage_path,
            load_wardrobe_data,
            save_wardrobe_data,
            write_export_file,
            read_import_file,
            reveal_storage_dir
        ])
        .run(tauri::generate_context!())
        .expect("error while running Wardrobe Atelier");
}
