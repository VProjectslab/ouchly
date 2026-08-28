import SwiftUI

// MARK: - Appearance

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }

    /// nil = follow macOS, which also live-switches when the system does.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

// MARK: - Per-event settings

/// Where an event's sound comes from. The default follows the globally
/// selected pack; any event can instead pin a specific pack or use the
/// user's own file (recorded or imported) — a full per-event mixer.
enum SoundSource: Codable, Equatable {
    case pack                    // follow the globally selected pack
    case packSpecific(String)    // always this pack (random among its variants)
    case packFile(String, String) // exactly one variant: (packID, fileName)
    case custom(String)          // absolute path: recording or imported file

    /// A source is only usable if it points where it claims to point.
    ///
    /// This check used to live in the preset importer alone, which left the
    /// other door open: ~/Library/Application Support is writable by any
    /// unsandboxed app, so an edited settings.json could name a pack of
    /// "../../.." or a custom path anywhere on disk, and we would happily
    /// hand that file to the audio decoders. Validating on decode covers
    /// every way settings can arrive — file, import, migration.
    var isSafe: Bool {
        switch self {
        case .pack:
            return true
        case .packSpecific(let id):
            return SoundPack.byID(id) != nil
        case .packFile(let id, let file):
            return SoundPack.byID(id) != nil
                && !file.contains("/") && !file.contains("..") && !file.isEmpty
        case .custom(let path):
            // Custom sounds live in our own library folder, nowhere else.
            let dir = SoundLibrary.dir.standardizedFileURL.path
            let p = URL(fileURLWithPath: path).standardizedFileURL.path
            if p.hasPrefix(dir + "/") { return true }
            // A bare filename with no directory is what an EXPORTED preset
            // carries: the exporter strips absolute paths on purpose, because
            // they contain the macOS account name. Such a source is not usable
            // as-is, but it must survive decoding — the importer remaps it to
            // a real path straight afterwards. Rejecting it here silently
            // dropped every custom sound out of every imported preset.
            let bare = URL(fileURLWithPath: path).lastPathComponent
            return !path.contains("/") && !bare.isEmpty && bare != ".."
        }
    }

    /// True when this source still needs the importer to resolve it.
    /// Nothing may PLAY a bare name — SoundPlayer falls back to the pack.
    var isUnresolvedImport: Bool {
        if case .custom(let path) = self { return !path.contains("/") }
        return false
    }
}

struct EventSettings: Codable, Equatable {
    var enabled: Bool = true
    var volume: Double = 0.8
    var source: SoundSource = .pack

    init() {}

    /// Pet Mode is opt-in: everything else defaults to on, the pet to off.
    init(defaultFor event: AppEvent) {
        if event == .petIdle { enabled = false }
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, volume, source, customSoundPath
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        // Through clamp() like every other number: an imported preset with
        // NaN or 1e308 here used to survive into settings.json and break the
        // slider on every launch.
        volume = AppSettings.clamp(try c.decodeIfPresent(Double.self, forKey: .volume),
                                   0...1, 0.8)
        // Anything that fails isSafe falls back to the pack sound. Silently:
        // a bad path is either someone's tampering or a stale settings file,
        // and neither deserves a dialog — the event keeps making noise.
        if let s = try c.decodeIfPresent(SoundSource.self, forKey: .source) {
            source = s.isSafe ? s : .pack
        } else if let legacy = try c.decodeIfPresent(String.self, forKey: .customSoundPath) {
            let migrated = SoundSource.custom(legacy)   // pre-mixer format
            source = migrated.isSafe ? migrated : .pack
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(volume, forKey: .volume)
        try c.encode(source, forKey: .source)
    }
}

// MARK: - App settings (everything persisted)

struct AppSettings: Codable, Equatable {
    /// Master switch: off = the app stays running but never makes a sound.
    var masterEnabled: Bool = true
    var appearance: Appearance = .system
    var masterVolume: Double = 0.8
    var selectedPackID: String = "cat"
    var events: [String: EventSettings] = [:]

    /// 0 = least sensitive (only hard hits), 1 = most sensitive.
    var slapSensitivity: Double = 0.5

    var quietHoursEnabled: Bool = false
    var quietStartMinutes: Int = 22 * 60   // 22:00
    var quietEndMinutes: Int = 8 * 60      // 08:00
    var muteWithHeadphones: Bool = false
    var launchAtLogin: Bool = false

    /// Pet Mode cadence: average minutes between spontaneous sounds.
    var petIntervalMinutes: Double = 20

    /// Vibrate the trackpad while the lid moves — purring you can feel.
    var hapticPurr: Bool = false

    init() {}

    /// Every number is clamped on the way in. Settings can arrive from an
    /// imported preset made by someone else — an out-of-range value there
    /// used to be able to crash the app on every launch, unfixable without
    /// hand-editing JSON.
    // fileprivate, not private: EventSettings sits in this same file and
    // needs the very same guard for its own volume.
    fileprivate static func clamp(_ value: Double?, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        masterEnabled = try c.decodeIfPresent(Bool.self, forKey: .masterEnabled) ?? true
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
        masterVolume = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .masterVolume), 0...1, 0.8)
        let packID = try c.decodeIfPresent(String.self, forKey: .selectedPackID) ?? "cat"
        selectedPackID = SoundPack.byID(packID) != nil ? packID : "cat"
        events = try c.decodeIfPresent([String: EventSettings].self, forKey: .events) ?? [:]
        slapSensitivity = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .slapSensitivity), 0...1, 0.5)
        quietHoursEnabled = try c.decodeIfPresent(Bool.self, forKey: .quietHoursEnabled) ?? false
        let start = try c.decodeIfPresent(Int.self, forKey: .quietStartMinutes) ?? 22 * 60
        let end = try c.decodeIfPresent(Int.self, forKey: .quietEndMinutes) ?? 8 * 60
        quietStartMinutes = (0...1439).contains(start) ? start : 22 * 60
        quietEndMinutes = (0...1439).contains(end) ? end : 8 * 60
        muteWithHeadphones = try c.decodeIfPresent(Bool.self, forKey: .muteWithHeadphones) ?? false
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        petIntervalMinutes = Self.clamp(try c.decodeIfPresent(Double.self, forKey: .petIntervalMinutes), 5...60, 20)
        hapticPurr = try c.decodeIfPresent(Bool.self, forKey: .hapticPurr) ?? false
    }

    /// Per-event settings with defaults for events never touched by the user.
    subscript(event: AppEvent) -> EventSettings {
        get { events[event.rawValue] ?? EventSettings(defaultFor: event) }
        set { events[event.rawValue] = newValue }
    }
}

// MARK: - Store (load / debounced save)

final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { scheduleSave() }
    }

    private var saveWork: DispatchWorkItem?

    static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Ouchly/settings.json")
    }

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = loaded
        } else {
            settings = AppSettings()
        }
    }

    /// Slider drags fire many updates per second; write at most ~3/sec.
    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    func saveNow() {
        do {
            let dir = Self.fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(settings).write(to: Self.fileURL, options: .atomic)
        } catch {
            NSLog("Ouchly: failed to save settings: \(error)")
        }
    }
}
