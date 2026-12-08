//! EQ model shared by every backend: the same 10 bands, Q, presets and headroom rule as the macOS app
//! (Sources/Equalizer/EQModel.swift), so a preset sounds the same on every platform.

use serde::{Deserialize, Serialize};

pub const FREQUENCIES: [f64; 10] = [31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0];
pub const Q: f64 = 1.41; // ~1 octave per band
pub const MAX_DB: f64 = 12.0;
const SAMPLE_RATE: f64 = 48_000.0; // only used for the response curve; peaking filters barely depend on it

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Preset {
    pub id: String,   // stable identifier ("bassBoost"); the typed name for user presets
    pub name: String, // display name
    pub gains: Vec<f64>,
    #[serde(default)]
    pub custom: bool,
}

pub fn built_in_presets() -> Vec<Preset> {
    let p = |id: &str, name: &str, gains: [f64; 10]| Preset { id: id.into(), name: name.into(), gains: gains.to_vec(), custom: false };
    vec![
        p("flat", "Original", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        p("bassBoost", "Bass Boost", [6.0, 5.0, 4.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        p("bassMax", "Deep Bass", [9.0, 8.0, 6.0, 3.0, 0.0, -1.0, -1.0, 0.0, 0.0, 0.0]),
        p("trebleBoost", "Treble Boost", [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0, 4.0, 5.0, 6.0]),
        p("loudness", "Low Volume", [5.0, 4.0, 1.0, 0.0, -1.0, 0.0, -1.0, 1.0, 4.0, 3.0]),
        p("vocal", "Vocal", [-2.0, -2.0, -1.0, 1.0, 3.0, 4.0, 3.0, 2.0, 0.0, -1.0]),
        p("podcast", "Podcasts & Videos", [-5.0, -4.0, -1.0, 1.0, 3.0, 4.0, 4.0, 2.0, 0.0, -2.0]),
        p("rock", "Rock", [5.0, 4.0, 2.0, -1.0, -2.0, -1.0, 2.0, 3.0, 4.0, 4.0]),
        p("pop", "Pop", [-1.0, 1.0, 3.0, 4.0, 3.0, 0.0, -1.0, -1.0, 0.0, 1.0]),
        p("electronic", "Electronic", [6.0, 5.0, 2.0, 0.0, -2.0, 0.0, 1.0, 2.0, 4.0, 5.0]),
        p("hipHop", "Hip-Hop", [6.0, 5.0, 2.0, 3.0, -1.0, -1.0, 1.0, 0.0, 2.0, 3.0]),
        p("jazz", "Jazz", [3.0, 2.0, 1.0, 2.0, -1.0, -1.0, 0.0, 1.0, 2.0, 3.0]),
        p("classical", "Classical", [4.0, 3.0, 2.0, 1.0, -1.0, -1.0, 0.0, 2.0, 3.0, 4.0]),
    ]
}

/// Simple controls: each one moves several weighted bands (same weights as the macOS app).
pub fn tone_weights(control: &str) -> Option<[f64; 10]> {
    match control {
        "bass" => Some([1.0, 1.0, 0.7, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        "voice" => Some([0.0, 0.0, 0.0, 0.2, 0.5, 0.9, 1.0, 0.6, 0.0, 0.0]),
        "treble" => Some([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.2, 0.6, 1.0, 1.0]),
        _ => None,
    }
}

/// Everything the user can change; persisted as JSON.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Settings {
    pub enabled: bool,           // the user wants the EQ on
    pub gains: Vec<f64>,
    pub preamp: f64,             // dB, manual
    pub auto_headroom: bool,     // subtracts the largest boost so it doesn't clip
    pub bypass: bool,            // quick A/B without tearing the filter down
    pub preset: Option<String>,
    pub custom_presets: Vec<Preset>,
    pub output: Option<String>,  // backend device id; None = the system output
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            enabled: false, gains: vec![0.0; FREQUENCIES.len()], preamp: 0.0, auto_headroom: true, bypass: false,
            preset: Some("flat".into()), custom_presets: vec![], output: None,
        }
    }
}

impl Settings {
    /// Repairs values a hand-edited or older file may carry.
    pub fn sanitized(mut self) -> Self {
        self.gains.resize(FREQUENCIES.len(), 0.0);
        for g in &mut self.gains { *g = clamp_db(*g); }
        self.preamp = clamp_db(self.preamp);
        self
    }

    pub fn all_presets(&self) -> Vec<Preset> {
        let mut all = built_in_presets();
        all.extend(self.custom_presets.iter().cloned());
        all
    }

    /// What the filter actually applies: flat while bypassed.
    pub fn applied_gains(&self) -> Vec<f64> {
        if self.bypass { vec![0.0; FREQUENCIES.len()] } else { self.gains.clone() }
    }

    pub fn effective_preamp(&self) -> f64 {
        if self.bypass { return 0.0; }
        self.preamp - if self.auto_headroom { max_boost(&self.gains).max(0.0) } else { 0.0 }
    }

    pub fn tone_value(&self, control: &str) -> f64 {
        let Some(w) = tone_weights(control) else { return 0.0 };
        let total: f64 = w.iter().sum();
        w.iter().zip(&self.gains).map(|(w, g)| w * g).sum::<f64>() / total
    }

    /// Moves the bands of a simple control so its weighted average becomes `value`, keeping their shape.
    /// Scaling by Σw/Σw² makes the average land on the value instead of short of it.
    pub fn set_tone(&mut self, control: &str, value: f64) {
        let Some(w) = tone_weights(control) else { return };
        let k = w.iter().sum::<f64>() / w.iter().map(|w| w * w).sum::<f64>();
        let delta = (clamp_db(value) - self.tone_value(control)) * k;
        for (g, w) in self.gains.iter_mut().zip(w) {
            if w > 0.0 { *g = clamp_db(((*g + delta * w) * 2.0).round() / 2.0); }
        }
        self.preset = self.all_presets().into_iter().find(|p| p.gains == self.gains).map(|p| p.id);
    }
}

pub fn clamp_db(v: f64) -> f64 {
    if v.is_finite() { v.clamp(-MAX_DB, MAX_DB) } else { 0.0 }
}

/// RBJ peaking biquad, normalized (a0 = 1): [b0, b1, b2, a1, a2].
fn peaking(freq: f64, gain_db: f64) -> [f64; 5] {
    let a = 10f64.powf(gain_db / 40.0);
    let w0 = 2.0 * std::f64::consts::PI * freq / SAMPLE_RATE;
    let alpha = w0.sin() / (2.0 * Q);
    let c = w0.cos();
    let a0 = 1.0 + alpha / a;
    [(1.0 + alpha * a) / a0, -2.0 * c / a0, (1.0 - alpha * a) / a0, -2.0 * c / a0, (1.0 - alpha / a) / a0]
}

fn magnitude_db(f: &[f64; 5], freq: f64) -> f64 {
    let w = 2.0 * std::f64::consts::PI * freq / SAMPLE_RATE;
    let (c1, s1, c2, s2) = (w.cos(), w.sin(), (2.0 * w).cos(), (2.0 * w).sin());
    let (nr, ni) = (f[0] + f[1] * c1 + f[2] * c2, -(f[1] * s1 + f[2] * s2));
    let (dr, di) = (1.0 + f[3] * c1 + f[4] * c2, -(f[3] * s1 + f[4] * s2));
    10.0 * ((nr * nr + ni * ni) / (dr * dr + di * di).max(1e-30)).max(1e-30).log10()
}

/// Summed response of all bands, 20 Hz – 20 kHz on a log scale.
pub fn response_curve(gains: &[f64], points: usize) -> Vec<(f64, f64)> {
    let filters: Vec<_> = FREQUENCIES.iter().zip(gains).filter(|(_, g)| **g != 0.0).map(|(f, g)| peaking(*f, *g)).collect();
    (0..points)
        .map(|i| {
            let f = 20.0 * 1000f64.powf(i as f64 / (points - 1) as f64);
            (f, filters.iter().map(|fl| magnitude_db(fl, f)).sum())
        })
        .collect()
}

/// Largest boost of the summed curve: what auto headroom subtracts.
pub fn max_boost(gains: &[f64]) -> f64 {
    response_curve(gains, 96).into_iter().map(|(_, db)| db).fold(f64::MIN, f64::max)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn presets_have_ten_bands_and_unique_ids() {
        let all = built_in_presets();
        assert_eq!(all.len(), 13);
        assert!(all.iter().all(|p| p.gains.len() == FREQUENCIES.len()));
        let ids: std::collections::HashSet<_> = all.iter().map(|p| &p.id).collect();
        assert_eq!(ids.len(), 13);
    }

    #[test]
    fn single_band_peaks_at_its_gain() {
        let mut g = vec![0.0; 10];
        g[5] = 6.0;
        let at_1k = magnitude_db(&peaking(1000.0, 6.0), 1000.0);
        assert!((at_1k - 6.0).abs() < 1e-9);
        assert!((max_boost(&g) - 6.0).abs() < 0.3);
    }

    #[test]
    fn flat_curve_needs_no_headroom() {
        let s = Settings::default();
        assert_eq!(max_boost(&s.gains), 0.0);
        assert_eq!(s.effective_preamp(), 0.0);
    }

    #[test]
    fn auto_headroom_subtracts_largest_boost() {
        let mut s = Settings { gains: built_in_presets()[1].gains.clone(), ..Settings::default() };
        assert!(s.effective_preamp() < -6.0); // overlapping bass bands sum above 6 dB
        s.auto_headroom = false;
        assert_eq!(s.effective_preamp(), 0.0);
    }

    #[test]
    fn bypass_is_flat_and_unity() {
        let s = Settings { gains: vec![6.0; 10], preamp: -3.0, bypass: true, ..Settings::default() };
        assert_eq!(s.applied_gains(), vec![0.0; 10]);
        assert_eq!(s.effective_preamp(), 0.0);
    }

    #[test]
    fn tone_control_moves_its_weighted_average() {
        let mut s = Settings::default();
        s.set_tone("bass", 4.0);
        assert!((s.tone_value("bass") - 4.0).abs() < 0.25); // bands snap to 0.5 dB
        assert_eq!(s.gains[9], 0.0); // treble untouched
        assert_eq!(s.preset, None);
        s.set_tone("bass", 0.0);
        assert!(s.tone_value("bass").abs() < 0.25);

        let mut flat = Settings::default();
        flat.set_tone("voice", 0.0);
        assert_eq!(flat.preset.as_deref(), Some("flat")); // still exactly on a preset's curve
    }

    #[test]
    fn sanitize_repairs_bad_values() {
        let s = Settings { gains: vec![99.0, f64::NAN], preamp: -40.0, ..Settings::default() }.sanitized();
        assert_eq!(s.gains.len(), 10);
        assert_eq!(s.gains[0], 12.0);
        assert_eq!(s.gains[1], 0.0);
        assert_eq!(s.preamp, -12.0);
    }
}
