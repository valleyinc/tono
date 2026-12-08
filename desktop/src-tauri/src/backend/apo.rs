//! Windows backend: Equalizer APO (https://sourceforge.net/projects/equalizerapo/) does the system-wide
//! processing; Tono writes its filters to `tono.txt` in APO's config folder and adds `Include: tono.txt` to
//! `config.txt` once. APO reloads the files by itself on every change. The devices APO processes are
//! chosen in APO's Configurator, so Tono doesn't offer an output picker here.

use super::{Availability, Backend, Output};
use crate::eq::{Settings, FREQUENCIES, Q};
use std::path::{Path, PathBuf};

const OWN_FILE: &str = "tono.txt";
const INCLUDE_LINE: &str = "Include: tono.txt";
pub const DOWNLOAD_URL: &str = "https://sourceforge.net/projects/equalizerapo/";

pub struct ApoBackend {
    config_dir: Option<PathBuf>,
    running: bool,
}

impl ApoBackend {
    pub fn with_config_dir(dir: Option<PathBuf>) -> Self { ApoBackend { config_dir: dir, running: false } }

    /// Finds APO's config folder: the path the installer stores in the registry, or the default one.
    pub fn detect() -> Self { Self::with_config_dir(find_config_dir()) }

    fn dir(&self) -> Result<&Path, String> {
        self.config_dir.as_deref().ok_or_else(|| "Equalizer APO isn't installed.".to_string())
    }

    fn write_filters(&self, contents: &str) -> Result<(), String> {
        let dir = self.dir()?;
        ensure_included(&dir.join("config.txt"))?;
        write_atomically(&dir.join(OWN_FILE), contents)
    }
}

impl Backend for ApoBackend {
    fn availability(&self) -> Availability {
        let ready = self.config_dir.is_some();
        Availability {
            ready,
            message: (!ready).then(|| {
                "Tono uses Equalizer APO to process the system sound on Windows. Install it, select your \
                 output in its Configurator, restart Windows and open Tono again."
                    .into()
            }),
            help_url: (!ready).then(|| DOWNLOAD_URL.into()),
            can_choose_output: false,
        }
    }

    fn outputs(&self) -> Vec<Output> { vec![] }
    fn default_output(&self) -> Option<String> { None }

    fn start(&mut self, s: &Settings) -> Result<(), String> {
        self.write_filters(&filters_text(s))?;
        self.running = true;
        Ok(())
    }

    fn update(&mut self, s: &Settings) -> Result<(), String> {
        if self.running { self.write_filters(&filters_text(s)) } else { Ok(()) }
    }

    fn stop(&mut self) -> Result<(), String> {
        if self.config_dir.is_some() { self.write_filters(OFF_TEXT)?; }
        self.running = false;
        Ok(())
    }

    fn is_running(&self) -> bool { self.running }
}

#[cfg(target_os = "windows")]
fn find_config_dir() -> Option<PathBuf> {
    use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};
    let from_registry = RegKey::predef(HKEY_LOCAL_MACHINE)
        .open_subkey("SOFTWARE\\EqualizerAPO")
        .and_then(|k| k.get_value::<String, _>("ConfigPath"))
        .ok()
        .map(PathBuf::from);
    from_registry
        .into_iter()
        .chain([PathBuf::from(r"C:\Program Files\EqualizerAPO\config")])
        .find(|d| d.join("config.txt").is_file())
}

#[cfg(not(target_os = "windows"))]
fn find_config_dir() -> Option<PathBuf> { None }

const OFF_TEXT: &str = "# Written by Tono. The equalizer is off.\n";

/// Equalizer APO syntax: one preamp line and a peaking filter per band.
pub fn filters_text(s: &Settings) -> String {
    let mut text = String::from("# Written by Tono. Changes made here are overwritten.\n");
    text += &format!("Preamp: {:.1} dB\n", s.effective_preamp());
    for (i, (f, g)) in FREQUENCIES.iter().zip(s.applied_gains()).enumerate() {
        text += &format!("Filter {}: ON PK Fc {f} Hz Gain {g:.1} dB Q {Q}\n", i + 1);
    }
    text
}

/// Adds `Include: tono.txt` at the end of config.txt (once), keeping everything the user had there.
fn ensure_included(config: &Path) -> Result<(), String> {
    let current = std::fs::read_to_string(config).unwrap_or_default();
    if current.lines().any(|l| l.trim().eq_ignore_ascii_case(INCLUDE_LINE)) { return Ok(()); }
    let sep = if current.is_empty() || current.ends_with('\n') { "" } else { "\n" };
    write_atomically(config, &format!("{current}{sep}{INCLUDE_LINE}\n"))
        .map_err(|e| format!("Couldn't update Equalizer APO's config.txt: {e}"))
}

/// APO watches the folder; a rename guarantees it never reads a half-written file.
fn write_atomically(path: &Path, contents: &str) -> Result<(), String> {
    let tmp = path.with_extension("tono-tmp");
    std::fs::write(&tmp, contents).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("tono-apo-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn text_has_preamp_and_ten_peaking_filters() {
        let mut s = Settings { auto_headroom: false, preamp: -3.0, ..Settings::default() };
        s.gains[0] = 6.0;
        let t = filters_text(&s);
        assert!(t.contains("Preamp: -3.0 dB\n"));
        assert!(t.contains("Filter 1: ON PK Fc 31 Hz Gain 6.0 dB Q 1.41\n"));
        assert!(t.contains("Filter 10: ON PK Fc 16000 Hz Gain 0.0 dB Q 1.41\n"));
        assert_eq!(t.matches("ON PK").count(), 10);
    }

    #[test]
    fn start_includes_once_and_keeps_user_config() {
        let dir = temp_dir("start");
        std::fs::write(dir.join("config.txt"), "Device: Speakers\nPreamp: -1 dB").unwrap();
        let mut b = ApoBackend::with_config_dir(Some(dir.clone()));
        b.start(&Settings::default()).unwrap();
        b.update(&Settings::default()).unwrap();
        let config = std::fs::read_to_string(dir.join("config.txt")).unwrap();
        assert_eq!(config, "Device: Speakers\nPreamp: -1 dB\nInclude: tono.txt\n");
        assert!(std::fs::read_to_string(dir.join(OWN_FILE)).unwrap().contains("Filter 10"));

        b.stop().unwrap();
        assert_eq!(std::fs::read_to_string(dir.join(OWN_FILE)).unwrap(), OFF_TEXT);
        assert!(!b.is_running());
    }

    #[test]
    fn missing_apo_is_reported() {
        let mut b = ApoBackend::with_config_dir(None);
        assert!(!b.availability().ready);
        assert_eq!(b.availability().help_url.as_deref(), Some(DOWNLOAD_URL));
        assert!(b.start(&Settings::default()).is_err());
    }
}
