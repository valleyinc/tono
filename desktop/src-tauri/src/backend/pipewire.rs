//! Linux backend: a PipeWire filter-chain that shows up as a virtual output ("Tono Equalizer").
//!
//! Tono runs a private `pipewire -c tono-filter.conf` process holding the filter-chain module, makes its sink
//! the default output (so every app plays through it) and sends the equalized sound to the real device.
//! Gains change live with `pw-cli set-param … Props`, without restarting anything. The child process dies
//! with Tono (PR_SET_PDEATHSIG), and WirePlumber then moves the streams back to the real output.

use super::{Availability, Backend, Output};
use crate::eq::{Settings, FREQUENCIES, Q};
use serde_json::Value;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

pub const SINK_NAME: &str = "tono_eq";
const OUTPUT_NAME: &str = "tono_eq.output";

pub struct PipeWireBackend {
    child: Option<Child>,
    node_id: Option<u64>,
    previous_default: Option<String>, // restored on stop
}

impl PipeWireBackend {
    pub fn new() -> Self { PipeWireBackend { child: None, node_id: None, previous_default: None } }

    fn conf_path() -> PathBuf {
        let dir = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
        dir.join("tono-filter.conf")
    }

    fn wait_for_node(&mut self) -> Result<u64, String> {
        let deadline = Instant::now() + Duration::from_secs(5);
        loop {
            if let Some(id) = dump().ok().and_then(|d| node_id(&d, SINK_NAME)) { return Ok(id); }
            if let Some(child) = &mut self.child {
                if let Ok(Some(status)) = child.try_wait() {
                    return Err(format!("The PipeWire filter exited ({status})."));
                }
            }
            if Instant::now() > deadline { return Err("The PipeWire filter didn't start.".into()); }
            std::thread::sleep(Duration::from_millis(100));
        }
    }
}

impl Default for PipeWireBackend {
    fn default() -> Self { Self::new() }
}

impl Backend for PipeWireBackend {
    fn availability(&self) -> Availability {
        let ok = ["pipewire", "pw-cli", "pw-dump", "pw-metadata"].iter().all(|t| which(t)) && dump().is_ok();
        Availability {
            ready: ok,
            message: (!ok).then(|| "Tono needs PipeWire (with pw-cli, pw-dump and pw-metadata) running.".into()),
            help_url: (!ok).then(|| "https://pipewire.org".into()),
            can_choose_output: true,
        }
    }

    fn outputs(&self) -> Vec<Output> { dump().map(|d| sinks(&d)).unwrap_or_default() }

    fn default_output(&self) -> Option<String> {
        let current = dump().ok().and_then(|d| default_sink(&d));
        match current.as_deref() {
            Some(SINK_NAME) | None => self.previous_default.clone(),
            _ => current,
        }
    }

    fn start(&mut self, s: &Settings) -> Result<(), String> {
        if self.is_running() { self.stop()?; }
        let target = s.output.clone().or_else(|| self.default_output());
        let path = Self::conf_path();
        std::fs::write(&path, filter_conf(s, target.as_deref())).map_err(|e| e.to_string())?;

        let mut cmd = Command::new("pipewire");
        cmd.arg("-c").arg(&path).stdout(Stdio::null()).stderr(Stdio::null());
        #[cfg(target_os = "linux")]
        unsafe {
            use std::os::unix::process::CommandExt;
            cmd.pre_exec(|| {
                libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
                Ok(())
            });
        }
        self.child = Some(cmd.spawn().map_err(|e| format!("Couldn't run pipewire: {e}"))?);
        match self.wait_for_node() {
            Ok(id) => self.node_id = Some(id),
            Err(e) => { let _ = self.stop(); return Err(e); }
        }
        self.previous_default = target.clone();
        set_default_sink(SINK_NAME)
    }

    fn update(&mut self, s: &Settings) -> Result<(), String> {
        let Some(id) = self.node_id else { return Ok(()) };
        run("pw-cli", &["set-param", &id.to_string(), "Props", &props_param(s)]).map(|_| ())
    }

    fn stop(&mut self) -> Result<(), String> {
        if let Some(prev) = self.previous_default.take() { let _ = set_default_sink(&prev); }
        if let Some(mut child) = self.child.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
        self.node_id = None;
        Ok(())
    }

    fn is_running(&self) -> bool { self.child.is_some() }
}

impl Drop for PipeWireBackend {
    fn drop(&mut self) { let _ = self.stop(); }
}

// ---- config and parameters ---------------------------------------------------------------------------

/// The private PipeWire config: a pre-gain stage (high shelf at 0 Hz = broadband gain) and 10 peaking bands.
pub fn filter_conf(s: &Settings, target: Option<&str>) -> String {
    let gains = s.applied_gains();
    let mut nodes = vec![format!(
        "          {{ type = builtin name = pre label = bq_highshelf control = {{ Freq = 0 Q = 1.0 Gain = {:.2} }} }}",
        s.effective_preamp()
    )];
    let mut links = vec![];
    for (i, (f, g)) in FREQUENCIES.iter().zip(&gains).enumerate() {
        nodes.push(format!(
            "          {{ type = builtin name = b{n} label = bq_peaking control = {{ Freq = {f} Q = {Q} Gain = {g:.2} }} }}",
            n = i + 1
        ));
        let from = if i == 0 { "pre".to_string() } else { format!("b{i}") };
        links.push(format!("          {{ output = \"{from}:Out\" input = \"b{}:In\" }}", i + 1));
    }
    let target = target.map(|t| format!(" target.object = \"{}\"", t.replace('"', ""))).unwrap_or_default();
    format!(
        r#"# Generated by Tono — the equalizer filter. Recreated on every start.
context.properties = {{ log.level = 1 }}
context.spa-libs = {{ audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }}
context.modules = [
  {{ name = libpipewire-module-protocol-native }}
  {{ name = libpipewire-module-client-node }}
  {{ name = libpipewire-module-adapter }}
  {{ name = libpipewire-module-filter-chain
    args = {{
      node.description = "Tono Equalizer"
      media.name = "Tono Equalizer"
      filter.graph = {{
        nodes = [
{nodes}
        ]
        links = [
{links}
        ]
      }}
      audio.channels = 2
      audio.position = [ FL FR ]
      capture.props = {{ node.name = "{SINK_NAME}" media.class = Audio/Sink }}
      playback.props = {{ node.name = "{OUTPUT_NAME}" node.passive = true stream.dont-remix = true{target} }}
    }} }}
]
"#,
        nodes = nodes.join("\n"),
        links = links.join("\n")
    )
}

/// `Props` pod that sets every control at once.
pub fn props_param(s: &Settings) -> String {
    let mut params = vec![format!("\"pre:Gain\" {:.2}", s.effective_preamp())];
    for (i, g) in s.applied_gains().iter().enumerate() {
        params.push(format!("\"b{}:Gain\" {g:.2}", i + 1));
    }
    format!("{{ params = [ {} ] }}", params.join(" "))
}

// ---- pw-dump parsing ---------------------------------------------------------------------------------

fn props(o: &Value) -> Option<&Value> { o.get("info")?.get("props") }

pub fn node_id(dump: &Value, name: &str) -> Option<u64> {
    dump.as_array()?.iter().find(|o| props(o).and_then(|p| p.get("node.name")).and_then(Value::as_str) == Some(name))?
        .get("id")?.as_u64()
}

/// Real outputs: every Audio/Sink except Tono's own.
pub fn sinks(dump: &Value) -> Vec<Output> {
    let mut out: Vec<Output> = dump.as_array().into_iter().flatten()
        .filter_map(|o| {
            let p = props(o)?;
            if p.get("media.class")?.as_str()? != "Audio/Sink" { return None; }
            let id = p.get("node.name")?.as_str()?;
            if id.starts_with(SINK_NAME) { return None; }
            let name = p.get("node.description").or_else(|| p.get("node.nick")).and_then(Value::as_str).unwrap_or(id);
            Some(Output { id: id.into(), name: name.into() })
        })
        .collect();
    out.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    out
}

/// node.name of the current default output, from the "default" metadata (whose props sit at the top level).
pub fn default_sink(dump: &Value) -> Option<String> {
    let meta = dump.as_array()?.iter().find(|o| {
        o.get("type").and_then(Value::as_str) == Some("PipeWire:Interface:Metadata")
            && o.get("props").and_then(|p| p.get("metadata.name")).and_then(Value::as_str) == Some("default")
    })?;
    let entries = meta.get("metadata")?.as_array()?;
    let value = |key: &str| {
        entries.iter().find(|e| e.get("key").and_then(Value::as_str) == Some(key))
            .and_then(|e| e.get("value")?.get("name")?.as_str().map(String::from))
    };
    value("default.audio.sink").or_else(|| value("default.configured.audio.sink"))
}

// ---- tools -------------------------------------------------------------------------------------------

fn which(tool: &str) -> bool {
    std::env::var_os("PATH").is_some_and(|p| std::env::split_paths(&p).any(|d| d.join(tool).is_file()))
}

fn run(cmd: &str, args: &[&str]) -> Result<String, String> {
    let out = Command::new(cmd).args(args).stdin(Stdio::null()).output().map_err(|e| format!("{cmd}: {e}"))?;
    if !out.status.success() {
        return Err(format!("{cmd} failed: {}", String::from_utf8_lossy(&out.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn dump() -> Result<Value, String> {
    serde_json::from_str(&run("pw-dump", &[])?).map_err(|e| e.to_string())
}

fn set_default_sink(name: &str) -> Result<(), String> {
    let value = serde_json::json!({ "name": name }).to_string();
    run("pw-metadata", &["-n", "default", "0", "default.configured.audio.sink", &value, "Spa:String:JSON"]).map(|_| ())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture() -> Value {
        serde_json::json!([
            { "id": 28, "type": "PipeWire:Interface:Node",
              "info": { "props": { "node.name": "alsa_output.usb", "node.description": "USB Headphones", "media.class": "Audio/Sink" } } },
            { "id": 29, "type": "PipeWire:Interface:Node",
              "info": { "props": { "node.name": "alsa_output.hdmi", "node.description": "HDMI", "media.class": "Audio/Sink" } } },
            { "id": 30, "type": "PipeWire:Interface:Node",
              "info": { "props": { "node.name": "tono_eq", "media.class": "Audio/Sink" } } },
            { "id": 31, "type": "PipeWire:Interface:Node",
              "info": { "props": { "node.name": "alsa_input.mic", "media.class": "Audio/Source" } } },
            { "id": 39, "type": "PipeWire:Interface:Metadata", "props": { "metadata.name": "settings" },
              "metadata": [ { "subject": 0, "key": "clock.rate", "type": "", "value": 48000 } ] },
            { "id": 40, "type": "PipeWire:Interface:Metadata", "props": { "metadata.name": "default" },
              "metadata": [ { "subject": 0, "key": "default.audio.sink", "type": "Spa:String:JSON", "value": { "name": "alsa_output.usb" } } ] }
        ])
    }

    #[test]
    fn lists_real_sinks_only_sorted() {
        let names: Vec<_> = sinks(&fixture()).into_iter().map(|o| o.name).collect();
        assert_eq!(names, ["HDMI", "USB Headphones"]);
    }

    #[test]
    fn finds_nodes_and_default() {
        assert_eq!(node_id(&fixture(), "tono_eq"), Some(30));
        assert_eq!(node_id(&fixture(), "nope"), None);
        assert_eq!(default_sink(&fixture()).as_deref(), Some("alsa_output.usb"));
    }

    #[test]
    fn conf_chains_preamp_and_ten_bands_to_target() {
        let s = Settings { gains: vec![3.0; 10], auto_headroom: false, preamp: -2.0, ..Settings::default() };
        let conf = filter_conf(&s, Some("alsa_output.usb"));
        assert!(conf.contains("name = pre label = bq_highshelf control = { Freq = 0 Q = 1.0 Gain = -2.00 }"));
        assert!(conf.contains("name = b10 label = bq_peaking control = { Freq = 16000 Q = 1.41 Gain = 3.00 }"));
        assert!(conf.contains("{ output = \"pre:Out\" input = \"b1:In\" }"));
        assert!(conf.contains("{ output = \"b9:Out\" input = \"b10:In\" }"));
        assert!(conf.contains("target.object = \"alsa_output.usb\""));
        assert!(!filter_conf(&s, None).contains("target.object"));
    }

    #[test]
    fn props_set_every_control() {
        let mut s = Settings { auto_headroom: false, ..Settings::default() };
        s.gains[5] = 6.0;
        let p = props_param(&s);
        assert!(p.starts_with("{ params = [ \"pre:Gain\" 0.00 \"b1:Gain\" 0.00"));
        assert!(p.contains("\"b6:Gain\" 6.00"));
        s.bypass = true;
        assert!(props_param(&s).contains("\"b6:Gain\" 0.00"));
    }
}
