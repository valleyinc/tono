//! End-to-end test against a real PipeWire (run in desktop/docker, which provides a "fake_speakers" sink):
//! starts the filter, checks it became the default output, measures a tone through it and stops.
//!   docker run --rm -v "$PWD/desktop:/src" tono-linux test
#![cfg(target_os = "linux")]

use std::process::Command;
use tono_lib::backend::pipewire::{default_sink, node_id, PipeWireBackend, SINK_NAME};
use tono_lib::backend::Backend;
use tono_lib::eq::Settings;

fn dump() -> serde_json::Value {
    serde_json::from_slice(&Command::new("pw-dump").output().unwrap().stdout).unwrap()
}

/// Level (dBFS) of a sine played into `sink`, as recorded at the fake speakers.
fn level(sink: &str, freq: u32) -> f64 {
    let probe = concat!(env!("CARGO_MANIFEST_DIR"), "/../docker/probe.py");
    let out = Command::new("python3").args([probe, sink, &freq.to_string()]).output().unwrap();
    String::from_utf8_lossy(&out.stdout).trim().parse().unwrap()
}

fn wait_for_default(name: &str) -> bool {
    (0..30).any(|_| {
        std::thread::sleep(std::time::Duration::from_millis(100));
        default_sink(&dump()).as_deref() == Some(name)
    })
}

#[test]
#[ignore = "needs a running PipeWire with a fake_speakers sink (desktop/docker)"]
fn equalizes_the_system_output() {
    let mut b = PipeWireBackend::new();
    assert!(b.availability().ready, "PipeWire isn't running");
    assert!(b.outputs().iter().any(|o| o.id == "fake_speakers"));
    let reference = level("fake_speakers", 1000);

    let mut s = Settings { auto_headroom: false, output: Some("fake_speakers".into()), ..Settings::default() };
    s.gains[5] = 6.0; // +6 dB at 1 kHz
    b.start(&s).unwrap();
    assert!(node_id(&dump(), SINK_NAME).is_some());
    assert!(wait_for_default(SINK_NAME), "Tono didn't become the default output");
    assert!(!b.outputs().iter().any(|o| o.id == SINK_NAME), "Tono lists itself as an output");

    let boosted = level(SINK_NAME, 1000) - reference;
    assert!((boosted - 6.0).abs() < 0.5, "expected +6 dB at 1 kHz, got {boosted:.2}");
    let untouched = level(SINK_NAME, 125) - level("fake_speakers", 125);
    assert!(untouched.abs() < 0.5, "125 Hz moved by {untouched:.2} dB");

    // live update: auto headroom compensates the boost
    s.auto_headroom = true;
    b.update(&s).unwrap();
    std::thread::sleep(std::time::Duration::from_millis(200));
    let compensated = level(SINK_NAME, 1000) - reference;
    assert!(compensated.abs() < 0.5, "headroom should cancel the peak, got {compensated:.2}");

    b.stop().unwrap();
    assert!(wait_for_default("fake_speakers"), "the previous output wasn't restored");
    std::thread::sleep(std::time::Duration::from_millis(300));
    assert!(node_id(&dump(), SINK_NAME).is_none(), "the filter is still there");
}
