import Foundation
import IOBluetooth

/// Connect/disconnect Bluetooth headphones. A Bluetooth device's audio UID starts with its address
/// ("84-AC-60-E7-18-75:output"), which is what IOBluetooth understands.
enum BluetoothLink {
    static func address(fromUID uid: String) -> String? {
        let a = String(uid.prefix { $0 != ":" })
        return a.count == 17 && a.filter({ $0 == "-" }).count == 5 ? a : nil
    }

    /// Runs off the main thread (opening the connection blocks for a few seconds) and reports back on main.
    @MainActor
    static func setConnected(_ on: Bool, uid: String, done: @escaping @MainActor (Bool) -> Void) {
        guard let addr = address(fromUID: uid) else { done(false); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let ok: Bool
            if let d = IOBluetoothDevice(addressString: addr) {
                ok = (on ? d.openConnection() : d.closeConnection()) == kIOReturnSuccess
            } else { ok = false }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(ok) } }
        }
    }
}
