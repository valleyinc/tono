import Foundation
import IOBluetooth

/// Conectar/desconectar o fone Bluetooth. O UID de áudio de um aparelho Bluetooth começa pelo endereço
/// ("84-AC-60-E7-18-75:output"), que é o que o IOBluetooth entende.
enum BluetoothLink {
    static func address(fromUID uid: String) -> String? {
        let a = String(uid.prefix { $0 != ":" })
        return a.count == 17 && a.filter({ $0 == "-" }).count == 5 ? a : nil
    }

    /// Roda fora da main (abrir a conexão bloqueia por alguns segundos) e devolve o resultado na main.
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
