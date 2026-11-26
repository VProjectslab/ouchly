import Foundation

/// Slap detection: a thin client for the root helper.
///
/// All sensor work happens in OuchlySensord — finding the accelerometer,
/// reading it, and deciding what counts as an impact. This class only spawns
/// that helper, parses its line protocol, and reports status for Diagnostics.
///
/// It must NOT open HID itself: doing so from this process silently starved
/// the helper of data on Apple Silicon.
final class MotionSensor: ObservableObject {

    @Published private(set) var available = false
    @Published private(set) var statusText = "Not started"
    /// Live deviation from baseline in g, throttled for the UI.
    @Published private(set) var currentDeviation: Double = 0
    /// True when slaps can't run until the one-time setup is done (or redone):
    /// the helper is missing, or sudo refused it — e.g. the app was updated
    /// and the rule still describes the old binary. The UI shows the
    /// "Enable slaps" button on this.
    @Published private(set) var needsSetup = false

    /// Fired on impact: peak deviation in g. Classification is the Engine's job.
    var onImpact: ((Double) -> Void)?



    // MARK: - Start

    /// Slap detection always goes through the root helper.
    ///
    /// The app deliberately does NOT touch HID itself. On Apple Silicon the
    /// motion sensors are invisible to user space anyway, and merely opening
    /// an IOHIDManager on those sensor pages from this process was enough to
    /// starve the helper: it saw all 13 endpoints but received zero reports
    /// from every one of them. Closing the manager afterwards did not release
    /// them. One reader, one path, no competition.
    func start() {
        guard !running else { return }   // no second root process
        running = true
        startHelper()
    }

    func stop() {
        // terminate() sends SIGTERM to a process that is now root and gets
        // EPERM back — it does nothing. What actually ends the helper is
        // closing its stdin: it watches for EOF and shuts down, restoring the
        // sensors on the way out. Do that explicitly instead of relying on
        // the pipe being closed as a side effect of releasing the Process.
        try? helperInput?.fileHandleForWriting.close()
        helperInput = nil
        helper = nil
        running = false
    }

    // MARK: - Root helper fallback
    //
    // The helper binary lives at a root-owned path outside any user-writable
    // folder (see install_slaps.sh) and is allowed via a one-line NOPASSWD
    // sudoers rule for exactly that path. We spawn it, read line events from
    // its stdout, and it exits by itself when we close its stdin.

    private var helper: Process?
    /// Kept so stop() can close the write end deliberately — that EOF is what
    /// makes the root helper exit and hand the sensors back.
    private var helperInput: Pipe?
    /// True while the root helper is actually running. The helper is started
    /// only when slaps are switched on, so this is not the same as "the app
    /// is open".
    private(set) var running = false
    private var helperLineTail = Data()
    // System-owned path: /usr/local was unsafe — on Macs with Homebrew it
    // belongs to the user, who could then swap the folder and hijack the
    // passwordless sudo rule.
    static let helperPath = "/Library/PrivilegedHelperTools/ouchly-sensord"

    private func startHelper() {
        guard FileManager.default.fileExists(atPath: Self.helperPath) else {
            statusText = "Needs one-time setup — press Enable slaps"
            needsSetup = true
            available = false
            running = false        // nothing started, so don't claim it did
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = ["-n", Self.helperPath]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        let input = Pipe()               // kept open; its EOF is the helper's exit signal
        process.standardInput = input
        helperInput = input

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // Empty data means EOF — the helper is gone. The handler MUST be
            // cleared here: otherwise the system keeps calling it forever and
            // the app spins at 100% CPU on a dead pipe. This one line was
            // behind every "the app eats a core" mystery today.
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.helperLineTail.append(data)
            while let nl = self.helperLineTail.firstIndex(of: 0x0A) {
                let lineData = self.helperLineTail.prefix(upTo: nl)
                self.helperLineTail.removeSubrange(...nl)
                if let line = String(data: lineData, encoding: .utf8) {
                    self.handleHelperLine(line.trimmingCharacters(in: .whitespaces))
                }
            }
        }
        process.terminationHandler = { [weak self] proc in
            // Belt and braces: drop the reader as soon as the process exits,
            // not only when EOF happens to be noticed.
            (proc.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                guard let self else { return }
                if self.available {
                    self.available = false
                    self.statusText = "Helper stopped"
                } else if self.statusText.hasPrefix("Starting") {
                    self.statusText = "The helper isn't allowed to run — press Enable slaps"
                    self.needsSetup = true
                }
            }
        }

        needsSetup = false                // the helper is in place; sudo decides next
        statusText = "Starting helper…"
        do {
            try process.run()
            helper = process
        } catch {
            statusText = "Cannot launch helper: \(error.localizedDescription)"
            available = false
            running = false
        }
    }

    private func handleHelperLine(_ line: String) {
        if line.hasPrefix("IMPACT ") {
            if let strength = Double(line.dropFirst(7)) {
                DispatchQueue.main.async {
                    self.onImpact?(strength)
                }
            }
        } else if line.hasPrefix("LEVEL ") {
            let parts = line.split(separator: " ")
            if parts.count >= 3, let level = Double(parts[1]), let reports = Int(parts[2]) {
                DispatchQueue.main.async {
                    // Publish only meaningful changes: assigning a nearly
                    // identical number still triggers a full SwiftUI redraw.
                    if abs(level - self.currentDeviation) > 0.002 {
                        self.currentDeviation = level
                    }
                    if reports == 0 && self.available {
                        self.statusText = "Sensor stream stalled (0 reports)"
                    }
                }
            }
        } else if line.hasPrefix("READY") {
            DispatchQueue.main.async {
                self.available = true
                self.needsSetup = false
                self.statusText = "Via root helper — \(line.dropFirst(6))"
            }
        } else if line.hasPrefix("FAIL") {
            DispatchQueue.main.async {
                self.available = false
                self.statusText = String(line.dropFirst(5))
            }
        }
    }

}
