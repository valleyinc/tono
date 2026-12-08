//! App state without any UI: settings, persistence and the backend. The Tauri commands in lib.rs are thin
//! wrappers around these methods, and every method returns the full `View` the UI renders.

use crate::backend::{Availability, Backend, Output};
use crate::eq::{self, clamp_db, Preset, Settings};
use serde::Serialize;
use std::path::PathBuf;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    pub settings: Settings,
    pub presets: Vec<Preset>,
    pub frequencies: Vec<f64>,
    pub outputs: Vec<Output>,
    pub system_output: Option<String>, // name of the device "System output" means right now
    pub availability: Availability,
    pub running: bool,
    pub effective_preamp: f64,
    pub tones: [f64; 3], // bass, voice, treble
    pub error: Option<String>,
}

pub struct Core {
    pub settings: Settings,
    backend: Box<dyn Backend>,
    path: Option<PathBuf>, // settings.json; None in tests
    error: Option<String>,
}

impl Core {
    pub fn new(backend: Box<dyn Backend>, path: Option<PathBuf>) -> Self {
        let settings = path.as_ref()
            .and_then(|p| std::fs::read_to_string(p).ok())
            .and_then(|s| serde_json::from_str::<Settings>(&s).ok())
            .unwrap_or_default()
            .sanitized();
        let mut core = Core { settings, backend, path, error: None };
        if core.settings.enabled && core.backend.availability().ready { core.start(); }
        core
    }

    pub fn view(&self) -> View {
        let outputs = self.backend.outputs();
        let system = self.backend.default_output();
        let system_output = system.and_then(|id| outputs.iter().find(|o| o.id == id).map(|o| o.name.clone()));
        let s = &self.settings;
        View {
            settings: s.clone(),
            presets: s.all_presets(),
            frequencies: eq::FREQUENCIES.to_vec(),
            outputs,
            system_output,
            availability: self.backend.availability(),
            running: self.backend.is_running(),
            effective_preamp: s.effective_preamp(),
            tones: [s.tone_value("bass"), s.tone_value("voice"), s.tone_value("treble")],
            error: self.error.clone(),
        }
    }

    // ---- power ----

    pub fn set_enabled(&mut self, on: bool) -> View {
        self.settings.enabled = on;
        if on { self.start() } else { self.stop() }
        self.save();
        self.view()
    }

    fn start(&mut self) {
        self.error = self.backend.start(&self.settings).err();
        if self.error.is_some() { self.settings.enabled = false; }
    }

    fn stop(&mut self) { self.error = self.backend.stop().err(); }

    pub fn shutdown(&mut self) { let _ = self.backend.stop(); }

    pub fn set_output(&mut self, id: Option<String>) -> View {
        self.settings.output = id.filter(|s| !s.is_empty());
        if self.backend.is_running() { self.start(); } // the filter is rebuilt toward the new device
        self.save();
        self.view()
    }

    // ---- EQ ----

    pub fn set_gain(&mut self, band: usize, db: f64) -> View {
        if let Some(g) = self.settings.gains.get_mut(band) { *g = (clamp_db(db) * 10.0).round() / 10.0; }
        self.settings.preset = None;
        self.changed()
    }

    pub fn set_gains(&mut self, gains: Vec<f64>) -> View {
        self.settings.gains = gains;
        self.settings = std::mem::take(&mut self.settings).sanitized();
        self.settings.preset = None;
        self.changed()
    }

    pub fn set_tone(&mut self, control: &str, db: f64) -> View {
        self.settings.set_tone(control, db);
        self.changed()
    }

    pub fn apply_preset(&mut self, id: &str) -> View {
        if let Some(p) = self.settings.all_presets().into_iter().find(|p| p.id == id) {
            self.settings.gains = p.gains;
            self.settings.preset = Some(p.id);
            self.settings.bypass = false;
        }
        self.changed()
    }

    pub fn save_preset(&mut self, name: &str) -> View {
        let name = name.trim();
        if !name.is_empty() && !eq::built_in_presets().iter().any(|p| p.id == name || p.name == name) {
            self.settings.custom_presets.retain(|p| p.id != name);
            self.settings.custom_presets.push(Preset {
                id: name.into(), name: name.into(), gains: self.settings.gains.clone(), custom: true,
            });
            self.settings.preset = Some(name.into());
        }
        self.save();
        self.view()
    }

    pub fn delete_preset(&mut self, id: &str) -> View {
        self.settings.custom_presets.retain(|p| p.id != id);
        if self.settings.preset.as_deref() == Some(id) { self.settings.preset = None; }
        self.save();
        self.view()
    }

    pub fn set_preamp(&mut self, db: f64) -> View {
        self.settings.preamp = (clamp_db(db) * 10.0).round() / 10.0;
        self.changed()
    }

    pub fn set_auto_headroom(&mut self, on: bool) -> View {
        self.settings.auto_headroom = on;
        self.changed()
    }

    pub fn set_bypass(&mut self, on: bool) -> View {
        self.settings.bypass = on;
        self.changed()
    }

    fn changed(&mut self) -> View {
        if self.backend.is_running() { self.error = self.backend.update(&self.settings).err(); }
        self.save();
        self.view()
    }

    fn save(&self) {
        let Some(path) = &self.path else { return };
        if let Some(dir) = path.parent() { let _ = std::fs::create_dir_all(dir); }
        if let Ok(json) = serde_json::to_string_pretty(&self.settings) { let _ = std::fs::write(path, json); }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    /// Records what the core asks the backend to do.
    #[derive(Default)]
    struct Log { starts: Vec<Settings>, updates: Vec<Settings>, stops: usize }
    struct Fake { log: Arc<Mutex<Log>>, running: bool, fail_start: bool }

    impl Backend for Fake {
        fn availability(&self) -> Availability {
            Availability { ready: true, message: None, help_url: None, can_choose_output: true }
        }
        fn outputs(&self) -> Vec<Output> { vec![Output { id: "usb".into(), name: "USB Headphones".into() }] }
        fn default_output(&self) -> Option<String> { Some("usb".into()) }
        fn start(&mut self, s: &Settings) -> Result<(), String> {
            if self.fail_start { return Err("no audio".into()); }
            self.log.lock().unwrap().starts.push(s.clone());
            self.running = true;
            Ok(())
        }
        fn update(&mut self, s: &Settings) -> Result<(), String> { self.log.lock().unwrap().updates.push(s.clone()); Ok(()) }
        fn stop(&mut self) -> Result<(), String> { self.log.lock().unwrap().stops += 1; self.running = false; Ok(()) }
        fn is_running(&self) -> bool { self.running }
    }

    fn core(fail_start: bool) -> (Core, Arc<Mutex<Log>>) {
        let log = Arc::new(Mutex::new(Log::default()));
        (Core::new(Box::new(Fake { log: log.clone(), running: false, fail_start }), None), log)
    }

    #[test]
    fn preset_changes_reach_the_running_backend() {
        let (mut c, log) = core(false);
        c.set_enabled(true);
        let v = c.apply_preset("bassBoost");
        assert!(v.running);
        assert_eq!(v.settings.preset.as_deref(), Some("bassBoost"));
        assert_eq!(log.lock().unwrap().updates.last().unwrap().gains[0], 6.0);
        assert!(v.effective_preamp < -6.0);
    }

    #[test]
    fn edits_while_off_dont_touch_the_backend() {
        let (mut c, log) = core(false);
        c.set_gain(3, 4.0);
        assert!(log.lock().unwrap().updates.is_empty());
        let v = c.set_enabled(true);
        assert_eq!(log.lock().unwrap().starts[0].gains[3], 4.0);
        assert_eq!(v.system_output.as_deref(), Some("USB Headphones"));
    }

    #[test]
    fn editing_a_band_leaves_the_preset_and_clamps() {
        let (mut c, _) = core(false);
        c.apply_preset("rock");
        let v = c.set_gain(0, 30.0);
        assert_eq!(v.settings.gains[0], 12.0);
        assert_eq!(v.settings.preset, None);
    }

    #[test]
    fn custom_presets_save_and_delete() {
        let (mut c, _) = core(false);
        c.set_gain(1, 2.5);
        let v = c.save_preset("  Mine ");
        assert_eq!(v.presets.last().unwrap().name, "Mine");
        assert_eq!(v.settings.preset.as_deref(), Some("Mine"));
        assert_eq!(c.save_preset("Rock").presets.len(), 14); // built-in names are reserved
        let v = c.delete_preset("Mine");
        assert_eq!(v.presets.len(), 13);
        assert_eq!(v.settings.preset, None);
    }

    #[test]
    fn failed_start_reports_and_turns_off() {
        let (mut c, _) = core(true);
        let v = c.set_enabled(true);
        assert!(!v.running);
        assert!(!v.settings.enabled);
        assert_eq!(v.error.as_deref(), Some("no audio"));
    }

    #[test]
    fn changing_output_restarts_toward_it() {
        let (mut c, log) = core(false);
        c.set_enabled(true);
        c.set_output(Some("hdmi".into()));
        assert_eq!(log.lock().unwrap().starts.last().unwrap().output.as_deref(), Some("hdmi"));
        c.set_output(Some(String::new()));
        assert_eq!(c.settings.output, None);
    }

    #[test]
    fn settings_persist_between_launches() {
        let path = std::env::temp_dir().join(format!("tono-core-{}.json", std::process::id()));
        let log = Arc::new(Mutex::new(Log::default()));
        let mut c = Core::new(Box::new(Fake { log: log.clone(), running: false, fail_start: false }), Some(path.clone()));
        c.apply_preset("jazz");
        c.set_enabled(true);
        drop(c);
        let c = Core::new(Box::new(Fake { log: log.clone(), running: false, fail_start: false }), Some(path.clone()));
        assert_eq!(c.settings.preset.as_deref(), Some("jazz"));
        assert_eq!(log.lock().unwrap().starts.len(), 2); // turned itself back on
        let _ = std::fs::remove_file(path);
    }
}
