import Foundation
import IOKit          // IOServiceMatching, IORegistryEntrySetCFProperty
import IOKit.hid

/// ouchly-sensord — root helper for Ouchly.
///
/// Apple Silicon hides its motion sensors (Apple SPU HID devices) from
/// user-space entirely, so slap detection needs a tiny privileged process.
/// This one does exactly one thing: finds the accelerometer, watches for
/// impacts and prints events to stdout. The app runs it via a NOPASSWD
/// sudoers rule created by install_slaps.sh and reads the stream.
///
/// Two things are non-obvious and cost a day of debugging:
///
/// 1. The IMU must be WOKEN UP first — see wakeSensorDrivers(). Power and
///    reporting flags live on the AppleSPUHIDDriver service in the
///    IORegistry, not on the IOHIDDevice. Without it the device opens
///    happily and never sends a single report.
/// 2. Other projects map page 0xFF00 usage 3 to the accelerometer and
///    usage 9 to the gyroscope. On this M2 Air the channel that streamed
///    675 Hz AND behaved like gravity was usage 9, so the mapping is not
///    universal — the endpoint is chosen by behaviour, never by number.
///
/// A single input-report callback per device serves both phases —
/// re-registering a callback on a live device proved unreliable (the old
/// one silently stayed active), so the phase is a flag, not a re-register.
///
/// Protocol on stdout, one event per line:
///   READY <info>              sensor found, detection running
///   LEVEL <peak-g> <reports>  telemetry 5×/sec: peak deviation + report count
///   IMPACT <peak-g>           impact detected
///   FAIL <reason>             could not find/open the sensor
/// The daemon exits when stdin closes (the app quit) — no orphans.

if CommandLine.arguments.contains("--version") {
    print("ouchly-sensord 0.2.0")
    exit(0)
}

setvbuf(stdout, nil, _IOLBF, 0)   // line-buffered even when piped

// If the app dies first, our next print would raise SIGPIPE and kill us
// INSTANTLY — before restoreSensorDrivers() ever runs, leaving the user's
// sensors spun up. Ignoring it turns that into a harmless failed write, and
// the EOF watcher below then shuts us down properly.
signal(SIGPIPE, SIG_IGN)

var signalSources: [DispatchSourceSignal] = []

// MARK: - Exit when the app goes away

let stdinWatch = DispatchSource.makeReadSource(fileDescriptor: 0, queue: .main)
stdinWatch.setEventHandler {
    var buf = [UInt8](repeating: 0, count: 256)
    if read(0, &buf, 256) <= 0 { shutDown() }
}
stdinWatch.resume()

/// Single exit path: always hand the sensors back exactly as we found them.
func shutDown(_ code: Int32 = 0) -> Never {
    restoreSensorDrivers()
    exit(code)
}

// Also cover kill/terminate, not just the app closing our stdin.
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { shutDown() }
    src.resume()
    signalSources.append(src)
}

// MARK: - Shared state (globals: C callbacks can't capture)

var detectionActive = false
var chosenCandidate: Candidate?

var baseline: Double = 0
var peak: Double = 0
var peakStartedAt: Date?
var lastImpactAt = Date.distantPast
var recentActivityAt = Date.distantPast
var levelPeak: Double = 0
var windowReports = 0
// 0.010 was tuned when the sensor ran at 800 Hz. After dropping it to 200 Hz
// (to stop the Mac from heating) each sample is noisier, and that threshold
// started firing on nothing: the app played slap sounds continuously and the
// audio engine alone ate ~20% CPU. A real slap is well above this.
let noiseFloor = 0.030
let peakWindow = 0.06
let cooldown = 0.30
let preQuiet = 0.18      // s of stillness required before a slap counts:
                         // typing hums continuously and never qualifies

// MARK: - Candidates

final class Candidate {
    let device: IOHIDDevice
    let pageUsage: String
    // Heap buffer owned for the process lifetime. IOKit writes into this
    // pointer 200×/sec long after registration returns, so handing it a
    // Swift array's temporary baseAddress is undefined behaviour — heap
    // corruption in a ROOT process, the worst place for it. Never freed on
    // purpose: the driver still points here until we exit.
    // 256 bytes: the ALS endpoint emits 122-byte reports, the IMU 22.
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
    let bufferSize = 256
    var reportCount = 0
    var reportLength = 0
    var magnitudes: [Double] = []

    init(device: IOHIDDevice, pageUsage: String) {
        self.device = device
        self.pageUsage = pageUsage
        buffer.initialize(repeating: 0, count: bufferSize)
    }

    /// X/Y/Z as signed 32-bit LE at offsets 6/10/14 (reverse-engineered
    /// AppleSPU report layout).
    static func magnitude(_ report: UnsafePointer<UInt8>, _ length: CFIndex) -> Double? {
        guard length >= 18 else { return nil }
        func int32(_ o: Int) -> Int32 {
            Int32(report[o]) | Int32(report[o + 1]) << 8
                | Int32(report[o + 2]) << 16 | Int32(report[o + 3]) << 24
        }
        let x = Double(int32(6)), y = Double(int32(10)), z = Double(int32(14))
        let m = (x * x + y * y + z * z).squareRoot()
        return m > 0 ? m : nil
    }
}

var candidates: [Candidate] = []

/// One callback for both phases. Identification: collect stats for every
/// candidate. Detection: run impact math, but only for the chosen device.
let reportCallback: IOHIDReportCallback = { context, _, _, _, _, report, reportLength in
    guard let context else { return }
    let cand = Unmanaged<Candidate>.fromOpaque(context).takeUnretainedValue()

    if !detectionActive {
        cand.reportCount += 1
        cand.reportLength = reportLength
        if cand.magnitudes.count < 600,
           let m = Candidate.magnitude(report, reportLength) {
            cand.magnitudes.append(m)
        }
        return
    }

    guard cand === chosenCandidate,
          let m = Candidate.magnitude(report, reportLength) else { return }

    windowReports += 1
    if baseline == 0 { baseline = m }
    let deviation = abs(m - baseline) / baseline
    if deviation < 0.008 { baseline = baseline * 0.995 + m * 0.005 }
    levelPeak = max(levelPeak, deviation)

    let now = Date()
    let previousActivity = recentActivityAt
    // Activity = deviations that could themselves be impacts. Ambient
    // micro-tremor must NOT count here, or the gate never opens at all.
    if deviation > noiseFloor { recentActivityAt = now }

    guard now.timeIntervalSince(lastImpactAt) > cooldown else { return }
    if let started = peakStartedAt {
        peak = max(peak, deviation)
        if now.timeIntervalSince(started) >= peakWindow {
            lastImpactAt = now
            peakStartedAt = nil
            print(String(format: "IMPACT %.4f", peak))
            peak = 0
        }
    } else if deviation > noiseFloor,
              now.timeIntervalSince(previousActivity) > preQuiet {
        // Only an impact that comes OUT OF STILLNESS opens a window.
        peakStartedAt = now
        peak = deviation
    }
}

var wakeReport = ""
/// 200 Hz — enough for impacts, cheap for the battery.
let reportIntervalMicros: Int32 = 5000

/// Every property we touch, as it was BEFORE we touched it, keyed by the
/// service's registry entry ID. Restoring blanket zeros would be wrong: the
/// ambient-light driver ships at ~197380 µs (5 Hz) and needs it for
/// auto-brightness. We hand back exactly what we found — all three values,
/// not just the interval.
/// Factory values of one driver. Optional on purpose: a property the driver
/// never had must stay absent, not become zero — writing 0 to "ReportInterval"
/// means "never report again", and on the ambient light sensor that is a
/// silently broken auto-brightness.
struct SensorState {
    var interval: Int32?
    var reporting: Int32?
    var power: Int32?
}
var originalStates: [UInt64: SensorState] = [:]
/// Drivers we found already holding OUR value with no baseline on disk.
/// We touch them, but we will not write anything back — inventing a number
/// is what broke the sensor last time.
var unknownBaseline: [UInt64] = []
var baselineIsNew = false

// MARK: - The baseline file
//
// We cannot recover the factory values by looking at the registry, because a
// run that died without restoring leaves OUR values there. Guessing from the
// current state was the old approach and it poisoned itself: after one hard
// kill the next run recorded our 5000 as "factory", then dutifully restored
// something the user never had. The real numbers are written down ONCE, on
// the very first run, and every later run restores from that file.
let baselineFile = "/Library/PrivilegedHelperTools/ouchly-sensord.baseline"

func loadBaseline() -> [UInt64: SensorState] {
    guard let text = try? String(contentsOfFile: baselineFile, encoding: .utf8) else { return [:] }
    var out: [UInt64: SensorState] = [:]
    // One driver per line: <entryID> <interval> <reporting> <power>, "-" = absent
    for line in text.split(separator: "\n") {
        let f = line.split(separator: " ")
        guard f.count == 4, let id = UInt64(f[0]) else { continue }
        func num(_ s: Substring) -> Int32? { s == "-" ? nil : Int32(s) }
        out[id] = SensorState(interval: num(f[1]), reporting: num(f[2]), power: num(f[3]))
    }
    return out
}

func saveBaseline(_ states: [UInt64: SensorState]) {
    func str(_ v: Int32?) -> String { v.map(String.init) ?? "-" }
    let text = states.map { "\($0.key) \(str($0.value.interval)) "
                          + "\(str($0.value.reporting)) \(str($0.value.power))" }
                     .joined(separator: "\n")
    // 0600 root-only: nothing here is secret, but a file that decides what
    // gets written back into driver properties must not be user-writable.
    try? text.write(toFile: baselineFile, atomically: true, encoding: .utf8)
    chmod(baselineFile, 0o600)
}

// MARK: - Waking the sensors
//
// CRITICAL. On Apple Silicon the IMU streams nothing until power and
// reporting are switched on — and these properties live on the
// AppleSPUHIDDriver SERVICE in the IORegistry, not on the IOHIDDevice.
// Setting them on the device object is silently ignored: open succeeds,
// the callback never fires, and every diagnostic looks fine. This single
// omission is what made the sensor "randomly stop working".
func wakeSensorDrivers() {
    guard let matching = IOServiceMatching("AppleSPUHIDDriver") else { return }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return }
    defer { IOObjectRelease(iterator) }

    // What the machine looked like before Ouchly ever ran. Written once,
    // trusted forever after — see the baseline file section above.
    originalStates = loadBaseline()

    // ReportInterval is THE switch, in MICROSECONDS: silent endpoints sit at
    // 0 ("never report"), the one that streamed showed 197380 and ran at
    // exactly 5 Hz. Zero means off.
    //
    // 5000 µs = 200 Hz. Deliberately NOT 800 Hz: waking every SPU endpoint to
    // maximum rate heated the Mac and made it lag, and impact detection does
    // not need that resolution — a slap lasts tens of milliseconds, so 200 Hz
    // still gives dozens of samples per hit.
    var service = IOIteratorNext(iterator)
    var results: [String] = []
    while service != 0 {
        // Remember the factory values once, before the first write.
        var entryID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &entryID)
        if originalStates[entryID] == nil {
            func read(_ key: String) -> Int32? {
                IORegistryEntryCreateCFProperty(service, key as CFString,
                                                kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? Int32
            }
            let interval = read("ReportInterval")
            // Our own value already sitting there means a previous run died
            // without restoring AND the baseline file is gone. We genuinely
            // do not know the factory number, so we refuse to invent one:
            // this driver is left out of the map entirely and will not be
            // written back on exit. A reboot restores it.
            if interval == reportIntervalMicros {
                unknownBaseline.append(entryID)
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
                continue
            }
            // reporting/power are unreadable on this platform (the snapshot
            // always shows "-") and we no longer write them. The fields stay
            // in case another model exposes them.
            originalStates[entryID] = SensorState(
                interval: interval,
                reporting: read("SensorPropertyReportingState"),
                power: read("SensorPropertyPowerState"))
            baselineIsNew = true
        }

        // Only ReportInterval is written now.
        //
        // SensorPropertyReportingState and SensorPropertyPowerState cannot be
        // READ back — the baseline snapshot shows "-" for both on every driver.
        // Writing something we are unable to restore breaks the one rule that
        // matters here: never leave someone else's hardware in a state you
        // changed and cannot undo. They were added back when the sensor stayed
        // silent and we were throwing everything at it; if the interval alone
        // wakes the IMU, they were never needed.
        for (key, value) in [("ReportInterval", reportIntervalMicros)] {
            var v = value
            if let num = CFNumberCreate(kCFAllocatorDefault, .sInt32Type, &v) {
                let rc = IORegistryEntrySetCFProperty(service, key as CFString, num)
                let short = key == "ReportInterval" ? "iv"
                    : (key.hasPrefix("SensorPropertyReport") ? "rep" : "pwr")
                results.append(String(format: "%@=0x%X", short, rc))
            }
        }
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
    }
    // Persist the very first snapshot, before anything can go wrong later.
    if baselineIsNew { saveBaseline(originalStates) }

    // Report codes matter: 0 means the driver accepted the write, anything
    // else (typically 0xE00002C7 unsupported) means this whole wake-up is a
    // no-op and the cause lies elsewhere.
    wakeReport = results.isEmpty ? "no AppleSPUHIDDriver services"
                                 : results.joined(separator: ",")
    if !unknownBaseline.isEmpty {
        wakeReport += ",unknown-baseline=\(unknownBaseline.count)"
    }
}

/// Give every driver back exactly what it had before we started — all three
/// properties, in reverse order of how we set them. Leaving a sensor powered
/// or reporting after we quit is a battery drain on someone else's Mac, and
/// invisible: nothing in the UI would ever hint at it.
func restoreSensorDrivers() {
    guard !originalStates.isEmpty,
          let matching = IOServiceMatching("AppleSPUHIDDriver") else { return }
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return }
    defer { IOObjectRelease(iterator) }

    var service = IOIteratorNext(iterator)
    while service != 0 {
        var entryID: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &entryID)
        if let original = originalStates[entryID] {
            for (key, value) in [("ReportInterval", original.interval),
                                 ("SensorPropertyReportingState", original.reporting),
                                 ("SensorPropertyPowerState", original.power)] {
                // Absent means the driver never had this property. Writing a
                // made-up value would be worse than leaving it alone.
                guard var v = value else { continue }
                if let num = CFNumberCreate(kCFAllocatorDefault, .sInt32Type, &v) {
                    IORegistryEntrySetCFProperty(service, key as CFString, num)
                }
            }
        }
        IOObjectRelease(service)
        service = IOIteratorNext(iterator)
    }
}

// MARK: - Discovery

wakeSensorDrivers()   // step 0: power the IMU up before looking for it

// Enumeration stays exactly as in the version that worked: IOHIDManager
// over the vendor sensor pages. Changing discovery AND adding the wake-up
// in one go would leave two variables in one experiment.
let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
let matching = [
    [kIOHIDDeviceUsagePageKey: 0xFF00],
    [kIOHIDDeviceUsagePageKey: 0xFF0C],
] as CFArray
IOHIDManagerSetDeviceMatchingMultiple(manager, matching)
IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []

guard !devices.isEmpty else {
    print("FAIL no Apple SPU HID devices visible (running as root?); wake: \(wakeReport)")
    shutDown(1)
}

func usagePair(_ d: IOHIDDevice) -> (Int, Int) {
    ((IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? 0,
     (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? 0)
}

// Scan EVERY endpoint and let the gravity filter pick, exactly as in the
// version that once worked. Other projects map usage 3 to the accelerometer
// and 9 to the gyroscope, but on this Mac usage 9 was the channel that both
// streamed at 675 Hz AND passed the gravity test — so the mapping is not
// universal, and hard-coding a usage would be guessing twice.
let scanOrder = devices

for device in scanOrder {
    guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { continue }
    let (page, usage) = usagePair(device)
    let candidate = Candidate(device: device,
                              pageUsage: String(format: "page=0x%X usage=%d", page, usage))
    candidates.append(candidate)

    let context = Unmanaged.passUnretained(candidate).toOpaque()
    IOHIDDeviceRegisterInputReportCallback(
        candidate.device, candidate.buffer, candidate.bufferSize, reportCallback, context)
    IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
}

// step 5: wake again AFTER opening — opening can reset reporting state
wakeSensorDrivers()

guard !candidates.isEmpty else {
    print("FAIL SPU devices exist but none opened")
    shutDown(1)
}

// MARK: - Identification (0.8 s), then switch the flag

let identifyWindow = 0.8
DispatchQueue.main.asyncAfter(deadline: .now() + identifyWindow) {
    // The accelerometer must behave like GRAVITY at rest: a large, steady
    // magnitude whose every sample stays within a few percent of the median.
    // First pass mistakenly chose a channel jumping by 300–500× at rest
    // (some counter/service stream) — mean/std alone can't tell those apart,
    // per-sample bounds can.
    struct Stat {
        let cand: Candidate
        let mean: Double
        let cv: Double        // std / mean
        let maxDev: Double    // max |m - median| / median
    }
    let stats: [Stat] = candidates.compactMap { cand in
        let m = cand.magnitudes
        guard cand.reportCount > 40, m.count > 20 else { return nil }
        let mean = m.reduce(0, +) / Double(m.count)
        guard mean > 0 else { return nil }
        let variance = m.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(m.count)
        let median = m.sorted()[m.count / 2]
        let maxDev = m.map { abs($0 - median) / median }.max() ?? .infinity
        return Stat(cand: cand, mean: mean,
                    cv: variance.squareRoot() / mean, maxDev: maxDev)
    }

    let best = stats
        .filter { $0.cv < 0.05 && $0.maxDev < 0.2 }
        .max { $0.cand.reportCount < $1.cand.reportCount }?.cand

    guard let accel = best else {
        // Report EVERY candidate, not just those that produced enough data —
        // an empty list here used to say "seen:" and nothing, which hid the
        // actual problem (devices opened but sent no reports at all).
        let seen = candidates.map { cand -> String in
            if let s = stats.first(where: { $0.cand === cand }) {
                return String(format: "%@ n=%d len=%d cv=%.3f maxdev=%.2f",
                              cand.pageUsage, cand.reportCount, cand.reportLength,
                              s.cv, s.maxDev)
            }
            return "\(cand.pageUsage) n=\(cand.reportCount) len=\(cand.reportLength) (too little data)"
        }
        print("FAIL wake=[\(wakeReport)] \(candidates.count) devices, none gravity-like: \(seen.joined(separator: " | "))")
        shutDown(1)
    }

    // Silence everyone else, then flip the phase — the accel's callback
    // stays exactly as registered.
    for cand in candidates where cand !== accel {
        IOHIDDeviceUnscheduleFromRunLoop(cand.device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(cand.device, IOOptionBits(kIOHIDOptionsTypeNone))
    }
    chosenCandidate = accel
    detectionActive = true

    print("READY \(accel.pageUsage) wake=[\(wakeReport)] rate≈\(Int(Double(accel.reportCount) / identifyWindow))Hz len=\(accel.reportLength)")

    // Telemetry 5×/sec: peak deviation + how many reports arrived.
    // If the report count ever shows 0, the stream stalled — visible instantly.
    let telemetry = Timer(timeInterval: 0.2, repeats: true) { _ in
        print(String(format: "LEVEL %.4f %d", levelPeak, windowReports))
        levelPeak = 0
        windowReports = 0
    }
    RunLoop.main.add(telemetry, forMode: .default)
}

RunLoop.main.run()
