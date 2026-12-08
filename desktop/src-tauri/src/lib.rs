//! Tono for Windows and Linux: Tauri shell (window, tray, commands) around `core::Core`.

pub mod backend;
pub mod core;
pub mod eq;

use crate::core::{Core, View};
use std::sync::Mutex;
use tauri::menu::{Menu, MenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager, RunEvent, State, WindowEvent};

struct App(Mutex<Core>);

impl App {
    fn with<R>(&self, f: impl FnOnce(&mut Core) -> R) -> R {
        let mut core = self.0.lock().unwrap_or_else(|e| e.into_inner());
        f(&mut core)
    }
}

#[tauri::command] fn get_view(app: State<App>) -> View { app.with(|c| c.view()) }
#[tauri::command] fn set_enabled(app: State<App>, on: bool) -> View { app.with(|c| c.set_enabled(on)) }
#[tauri::command] fn set_output(app: State<App>, id: Option<String>) -> View { app.with(|c| c.set_output(id)) }
#[tauri::command] fn set_gain(app: State<App>, band: usize, db: f64) -> View { app.with(|c| c.set_gain(band, db)) }
#[tauri::command] fn set_gains(app: State<App>, gains: Vec<f64>) -> View { app.with(|c| c.set_gains(gains)) }
#[tauri::command] fn set_tone(app: State<App>, control: String, db: f64) -> View { app.with(|c| c.set_tone(&control, db)) }
#[tauri::command] fn apply_preset(app: State<App>, id: String) -> View { app.with(|c| c.apply_preset(&id)) }
#[tauri::command] fn save_preset(app: State<App>, name: String) -> View { app.with(|c| c.save_preset(&name)) }
#[tauri::command] fn delete_preset(app: State<App>, id: String) -> View { app.with(|c| c.delete_preset(&id)) }
#[tauri::command] fn set_preamp(app: State<App>, db: f64) -> View { app.with(|c| c.set_preamp(db)) }
#[tauri::command] fn set_auto_headroom(app: State<App>, on: bool) -> View { app.with(|c| c.set_auto_headroom(on)) }
#[tauri::command] fn set_bypass(app: State<App>, on: bool) -> View { app.with(|c| c.set_bypass(on)) }

/// Opens the backend's help page (only URLs the backend itself provides).
#[tauri::command]
fn open_help(app: State<App>) {
    let Some(url) = app.with(|c| c.view().availability.help_url) else { return };
    #[cfg(target_os = "windows")]
    let _ = std::process::Command::new("explorer").arg(&url).spawn();
    #[cfg(not(target_os = "windows"))]
    let _ = std::process::Command::new("xdg-open").arg(&url).spawn();
}

fn show_main(app: &AppHandle) {
    if let Some(w) = app.get_webview_window("main") {
        let _ = w.show();
        let _ = w.unminimize();
        let _ = w.set_focus();
    }
}

fn quit(app: &AppHandle) {
    app.state::<App>().with(|c| c.shutdown());
    app.exit(0);
}

pub fn run() {
    tauri::Builder::default()
        .setup(|app| {
            let path = app.path().app_config_dir()?.join("settings.json");
            app.manage(App(Mutex::new(Core::new(backend::create(), Some(path)))));

            let show = MenuItem::with_id(app, "show", "Open Tono…", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "Quit Tono", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show, &quit_item])?;
            let mut tray = TrayIconBuilder::with_id("tono").tooltip("Tono").menu(&menu).show_menu_on_left_click(false);
            if let Some(icon) = app.default_window_icon() { tray = tray.icon(icon.clone()); }
            tray.on_menu_event(|app, e| match e.id.as_ref() {
                    "show" => show_main(app),
                    "quit" => quit(app),
                    _ => {}
                })
                .on_tray_icon_event(|tray, e| {
                    if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = e {
                        show_main(tray.app_handle());
                    }
                })
                .build(app)?;
            Ok(())
        })
        // Closing the window keeps the EQ running in the tray, like the menu bar app on macOS.
        .on_window_event(|w, e| {
            if let WindowEvent::CloseRequested { api, .. } = e {
                let _ = w.hide();
                api.prevent_close();
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_view, set_enabled, set_output, set_gain, set_gains, set_tone, apply_preset, save_preset,
            delete_preset, set_preamp, set_auto_headroom, set_bypass, open_help
        ])
        .build(tauri::generate_context!())
        .expect("couldn't start Tono")
        .run(|app, e| {
            if let RunEvent::Exit = e { app.state::<App>().with(|c| c.shutdown()); }
        });
}
