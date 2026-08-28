import AppKit

/// Purring you can FEEL: the trackpad vibrates under your fingers.
///
/// macOS gives no continuous vibration — only discrete taps. But a real cat's
/// purr IS discrete: roughly 25 pulses per second. So we fire taps at that
/// rate and the trackpad does the rest.
///
/// Uses the public NSHapticFeedbackManager only. No private APIs, no
/// entitlements, nothing to ask the user for.
final class HapticPurr {

    private var timer: Timer?
    private let performer = NSHapticFeedbackManager.defaultPerformer

    /// True cat purr sits at 25 Hz. Taps any faster than ~30/sec start to
    /// blur into a buzz, slower than ~15 feels like knocking.
    private let pulsesPerSecond = 25.0

    var isRunning: Bool { timer != nil }

    /// Trackpad haptics exist on Force Touch trackpads (2015+) and are absent
    /// on external mice and older Macs. There's no direct capability check in
    /// the public API, so treat "no haptics" as harmless: the calls are simply
    /// ignored by the system.
    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / pulsesPerSecond, repeats: true) { [weak self] _ in
            self?.pulse()
        }
        // .common so the purr doesn't stall while a menu is open
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func pulse() {
        // .levelChange is the most noticeable of the three patterns.
        // .now bypasses the system's own timing so pulses land at OUR rate.
        performer.perform(.levelChange, performanceTime: .now)
    }

    deinit { stop() }
}
