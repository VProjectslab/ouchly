import Foundation
import IOKit
import IOKit.hid

/// Reads the hidden lid-angle sensor present in most MacBooks since 2019.
///
/// The sensor is found by its HID identity (Sensor usage page 0x20, Orientation
/// usage 0x8A) rather than a hard-coded path — the number one cause of
/// "doesn't work on my Mac" in similar projects. If it's absent, `available`
/// stays false and the app simply runs without lid events.
final class LidSensor: ObservableObject {

    @Published private(set) var available = false
    @Published private(set) var angle: Double = 0

    /// Discrete events derived from the angle stream.
    var onEvent: ((AppEvent) -> Void)?
    /// Continuous movement: speed in °/s and whether the lid is in motion.
    var onMovement: ((_ speed: Double, _ moving: Bool) -> Void)?

    // Tuning
    /// 10 Hz. Each poll is a synchronous trip into the driver, and at 20 Hz
    /// that alone was a measurable share of the app's CPU. Closing a lid takes
    /// a few tenths of a second, so ten samples per second still catches the
    /// threshold crossing and the movement speed.
    private let pollInterval = 0.1
    private let closeThreshold = 12.0        // crossing down → lidClose (sound must beat sleep)
    private let openThreshold = 18.0         // crossing up → lidOpen (gap = hysteresis)
    private let moveStartSpeed = 30.0        // °/s to count as "moving"
    private let moveStartStreak = 2          // consecutive fast samples required:
                                             // a hard keypress jolts the hinge for
                                             // exactly one sample, real movement lasts
    private let moveStopSpeed = 10.0         // below this → about to stop
    private let moveStopDelay = 0.35         // s of slowness before "stopped"
    private let eventCooldown = 1.0          // s between repeats of same event

    private var device: IOHIDDevice?
    private var timer: Timer?

    private var lastAngle: Double?
    private var lastSampleAt: Date?
    private var lastFired: [AppEvent: Date] = [:]
    private var moving = false
    private var slowSince: Date?
    private var fastStreak = 0

    // MARK: - Lifecycle

    /// Finds the lid sensor through the IOKit registry, NOT through
    /// IOHIDManager.
    ///
    /// IOHIDManagerOpen makes macOS treat the app as something that wants
    /// keyboard-class input, and it pops the "would like to receive
    /// keystrokes from any application" dialog — a keylogger-grade prompt in
    /// an app about sounds. Opening one specific device by its registry
    /// entry asks for nothing.
    private func findLidDevice() -> IOHIDDevice? {
        guard let matching = IOServiceMatching("AppleSPUHIDDevice") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var found: IOHIDDevice?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if found == nil, let device = IOHIDDeviceCreate(kCFAllocatorDefault, service) {
                let page = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? 0
                let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? 0
                if page == 0x0020 && usage == 0x008A { found = device }   // lid angle
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return found
    }

    func start() {
        guard let device = findLidDevice(),
              IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess,
              readAngle(from: device) != nil else {
            self.available = false
            NSLog("Ouchly: lid angle sensor not found on this Mac")
            return
        }

        self.device = device
        self.available = true
        self.angle = readAngle(from: device) ?? 0

        // .common mode: a plain scheduled timer stops firing while any menu
        // is open or a slider is being dragged — closing the lid with the
        // menu bar menu open would then make no sound at all.
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let device { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
        device = nil
    }

    // MARK: - Reading

    /// Feature report 1: [reportID, angleLo, angleHi] — degrees, 0–360.
    private func readAngle(from device: IOHIDDevice) -> Double? {
        var report = [UInt8](repeating: 0, count: 8)
        var length: CFIndex = report.count
        let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &length)
        guard result == kIOReturnSuccess, length >= 3 else { return nil }
        let raw = UInt16(report[1]) | (UInt16(report[2]) << 8)
        let degrees = Double(raw)
        guard degrees <= 360 else { return nil }
        return degrees
    }

    // MARK: - Event derivation

    private func poll() {
        guard let device, let current = readAngle(from: device) else {
            // Sensor went quiet mid-movement (driver hiccup, wake from sleep).
            // Without this the purr loop and the trackpad vibration we started
            // would run forever — only a restart would stop them.
            if moving { endMovement() }
            return
        }
        let now = Date()
        defer {
            lastAngle = current
            lastSampleAt = now
            // Publishing every poll (20×/sec) redrew the whole window; the
            // angle only matters to Diagnostics, and only to the degree.
            if abs(current - angle) >= 1 { angle = current }
        }

        guard let previous = lastAngle, let lastAt = lastSampleAt else { return }

        let dt = now.timeIntervalSince(lastAt)
        // Big gap = the Mac was asleep; the angle may have changed a lot.
        // Resync silently instead of firing phantom events.
        if dt > 0.5 {
            endMovement()
            return
        }

        guard dt > 0 else { return }        // NaN speed → NaN volume
        let speed = abs(current - previous) / dt

        // Discrete events with hysteresis
        if previous > closeThreshold && current <= closeThreshold {
            fire(.lidClose)
        }
        if previous < openThreshold && current >= openThreshold {
            fire(.lidOpen)
        }

        // Continuous movement with a stop-delay so brief pauses don't stutter
        if speed >= moveStartSpeed {
            slowSince = nil
            fastStreak += 1
            if !moving && fastStreak >= moveStartStreak {
                moving = true
            }
            if moving { onMovement?(speed, true) }
        } else {
            // Reset ALWAYS, not only while moving: otherwise single jolts
            // (a hard keypress now, another in an hour) accumulate and the
            // third one alone trips "movement" — exactly the false trigger
            // the streak was meant to prevent.
            fastStreak = 0
            if moving, speed < moveStopSpeed {
                if let since = slowSince {
                    if now.timeIntervalSince(since) > moveStopDelay { endMovement() }
                } else {
                    slowSince = now
                }
            } else if moving {
                slowSince = nil
                onMovement?(speed, true)
            }
        }
    }

    private func endMovement() {
        moving = false
        slowSince = nil
        fastStreak = 0
        onMovement?(0, false)
    }

    private func fire(_ event: AppEvent) {
        let now = Date()
        if let last = lastFired[event], now.timeIntervalSince(last) < eventCooldown { return }
        lastFired[event] = now
        onEvent?(event)
    }
}
