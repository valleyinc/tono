//! Audio backends: how each OS gets the system sound through the EQ.
//! - Linux: a PipeWire filter-chain virtual sink (pipewire.rs).
//! - Windows: Equalizer APO, driven through its config files (apo.rs).

use crate::eq::Settings;
use serde::Serialize;

pub mod apo;
pub mod pipewire;

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Output {
    pub id: String,   // backend identifier (PipeWire node.name, …)
    pub name: String, // shown to the user
}

/// Whether the backend can work on this machine, and what to tell the user when it can't.
#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Availability {
    pub ready: bool,
    pub message: Option<String>,
    pub help_url: Option<String>,
    pub can_choose_output: bool, // false when the engine picks devices itself (Equalizer APO)
}

pub trait Backend: Send {
    fn availability(&self) -> Availability;
    fn outputs(&self) -> Vec<Output>;
    /// The output that receives the equalized sound when the user didn't pick one.
    fn default_output(&self) -> Option<String>;
    /// Starts equalizing into `output` (None = system output) with the given settings.
    fn start(&mut self, settings: &Settings) -> Result<(), String>;
    /// Applies new gains/preamp to a running EQ, glitch-free.
    fn update(&mut self, settings: &Settings) -> Result<(), String>;
    fn stop(&mut self) -> Result<(), String>;
    fn is_running(&self) -> bool;
}

pub fn create() -> Box<dyn Backend> {
    #[cfg(target_os = "windows")]
    return Box::new(apo::ApoBackend::detect());
    #[cfg(not(target_os = "windows"))]
    return Box::new(pipewire::PipeWireBackend::new());
}
