import Foundation
import IOKit.ps

/// Watches whether the Mac runs on AC or battery and fires events on the
/// transition. Uses the system's power-source notification (no polling);
/// works on every Mac, needs no permissions.
final class PowerMonitor: ObservableObject {

    @Published private(set) var onAC = false
    var onEvent: ((AppEvent) -> Void)?

    private var runLoopSource: CFRunLoopSource?

    func start() {
        onAC = Self.currentlyOnAC()

        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.powerChanged()
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            runLoopSource = source
            // .commonModes: with a menu open, .defaultMode sources stop firing and
            // a charger plugged in during that time is missed entirely.
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
    }

    /// The notification fires on any power change (battery % ticks too),
    /// so only a real AC↔battery transition produces an event.
    private func powerChanged() {
        let nowAC = Self.currentlyOnAC()
        guard nowAC != onAC else { return }
        onAC = nowAC
        onEvent?(nowAC ? .powerConnected : .powerDisconnected)
    }

    static func currentlyOnAC() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let typeCF = IOPSGetProvidingPowerSourceType(snapshot)?.takeRetainedValue() else {
            return false
        }
        return (typeCF as String) == "AC Power"
    }
}
