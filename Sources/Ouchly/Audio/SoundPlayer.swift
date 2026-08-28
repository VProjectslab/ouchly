import AppKit

/// Plays event sounds.
///
/// Uses NSSound, not AVAudioPlayer. AVAudioPlayer spins up a full audio
/// engine — several CoreAudio threads that keep running long after the sound
/// ends and never shut down while the app lives. Measured cost on an M2 Air:
/// ~5% CPU idle before any sound, ~15% forever after the first one.
/// NSSound is built for exactly this job: play a short file, release it.
///
/// Sounds may overlap (a slap during a creak is fine), so each play() keeps
/// its own NSSound alive until it finishes.
final class SoundPlayer: NSObject, ObservableObject, NSSoundDelegate {

    /// How many sounds are alive right now, plus whether the purr loop runs.
    /// Surfaced in Diagnostics: a number that grows on its own means sounds
    /// are firing when they shouldn't, or players aren't being released.
    @Published private(set) var activeCount = 0
    @Published private(set) var loopRunning = false

    private var active: [NSSound] = [] {
        didSet { activeCount = active.count }
    }

    // MARK: - Public

    /// Play the sound assigned to an event, honoring toggles and volumes.
    /// A real event with no sound file stays SILENT — beeping belongs only
    /// to the preview button.
    func play(event: AppEvent, settings: AppSettings) {
        guard settings[event].enabled else { return }
        let volume = settings[event].volume * settings.masterVolume
        guard volume > 0, let url = resolveURL(for: event, settings: settings) else { return }
        play(url: url, volume: volume)
    }

    /// Preview from the Play button — always audible. With no sound assigned
    /// it plays our own soft placeholder knock (NOT the system beep, which
    /// reads as a mystery notification).
    func preview(event: AppEvent, settings: AppSettings) {
        let volume = settings[event].volume * settings.masterVolume
        if let url = resolveURL(for: event, settings: settings) {
            play(url: url, volume: max(volume, 0.1))
        } else if let placeholder = Bundle.main.resourceURL?
            .appendingPathComponent("Sounds/_ui/placeholder.wav"),
            FileManager.default.fileExists(atPath: placeholder.path) {
            play(url: placeholder, volume: max(volume, 0.2))
        }
    }

    /// Low-level: play a specific file at a given volume (0...1).
    func play(url: URL, volume: Double) {
        guard let sound = NSSound(contentsOf: url, byReference: false) else {
            NSLog("Ouchly: cannot load \(url.lastPathComponent)")
            return
        }
        sound.volume = Float(min(max(volume, 0), 1))
        sound.delegate = self
        // Safety net: if a delegate callback never arrives (zero-length file,
        // device hiccup), sounds would pile up here holding their audio data.
        if active.count > 8 { active.removeFirst().stop() }
        active.append(sound)
        if !sound.play() {
            active.removeAll { $0 === sound }
            NSLog("Ouchly: play() refused \(url.lastPathComponent)")
        }
    }

    func stopAll() {
        active.forEach { $0.stop() }
        active.removeAll()
        stopLoop()
    }

    // MARK: - Loop channel (continuous sounds like the purr)

    private var loopPlayer: NSSound?

    /// Start (or keep) a looped sound for an event. Volume can be updated
    /// live via `setLoopVolume` — e.g. faster lid movement → louder purr.
    func startLoop(event: AppEvent, settings: AppSettings, volumeScale: Double) {
        let base = settings[event].volume * settings.masterVolume
        let volume = Float(min(max(base * volumeScale, 0), 1))

        if let loopPlayer {
            loopPlayer.volume = volume
            return
        }
        guard settings[event].enabled, base > 0,
              let url = resolveURL(for: event, settings: settings),
              let sound = NSSound(contentsOf: url, byReference: false) else { return }
        sound.loops = true
        sound.volume = volume
        sound.play()
        loopPlayer = sound
        loopRunning = true
    }

    /// The purr for petting the cat: a fixed file from the bundled cat pack,
    /// completely independent of which pack is selected and of what the user
    /// assigned to lid movement.
    ///
    /// Petting used to reuse the lidMove event, and the purr sound only exists
    /// in the cat pack — so with the spicy pack selected, stroking the cat
    /// played a moan.
    func startPurrLoop(volumeScale: Double, masterVolume: Double) {
        let volume = Float(min(max(0.8 * masterVolume * volumeScale, 0), 1))
        if let loopPlayer {
            loopPlayer.volume = volume
            return
        }
        guard let url = Self.purrURL(),
              let sound = NSSound(contentsOf: url, byReference: false) else { return }
        sound.loops = true
        sound.volume = volume
        sound.play()
        loopPlayer = sound
        loopRunning = true
    }

    /// A sound taken straight from the bundled cat pack, ignoring which pack
    /// is selected and whatever the user assigned to that event.
    ///
    /// The Pet tab needs this: the cat must sound like a cat. Reusing the
    /// normal event sounds meant stroking it purred like a door hinge and
    /// feeding it moaned, once the spicy pack was on.
    static func catSound(_ event: AppEvent) -> URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        for name in ["\(event.rawValue).wav", "\(event.rawValue)_2.wav"] {
            let url = resources.appendingPathComponent("Sounds/cat/\(name)")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    /// The purr: cat pack, lid-movement recordings. Missing file means silent
    /// petting, haptics still work.
    static func purrURL() -> URL? { catSound(.lidMove) }

    func setLoopVolume(_ volume: Double) {
        loopPlayer?.volume = Float(min(max(volume, 0), 1))
    }

    func stopLoop() {
        guard let sound = loopPlayer else { return }
        loopPlayer = nil
        loopRunning = false
        sound.stop()
    }

    // MARK: - File resolution

    /// Per-event source: user's own file, a pinned pack, or the selected
    /// pack. Missing files fall back to the selected pack instead of dying.
    func resolveURL(for event: AppEvent, settings: AppSettings) -> URL? {
        switch settings[event].source {
        case .custom(let path):
            // A bare filename means an imported preset that was never remapped
            // (its file did not come with the archive) — play the pack sound.
            guard path.contains("/") else {
                return Self.packURL(for: event, packID: settings.selectedPackID)
            }
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: url.path) { return url }
            return Self.packURL(for: event, packID: settings.selectedPackID)
        case .packFile(let packID, let fileName):
            if let resources = Bundle.main.resourceURL {
                let url = resources.appendingPathComponent("Sounds/\(packID)/\(fileName)")
                if FileManager.default.fileExists(atPath: url.path) { return url }
            }
            return Self.packURL(for: event, packID: settings.selectedPackID)
        case .packSpecific(let packID):
            return Self.packURL(for: event, packID: packID)
                ?? Self.packURL(for: event, packID: settings.selectedPackID)
        case .pack:
            return Self.packURL(for: event, packID: settings.selectedPackID)
        }
    }

    /// Pack files are named by event id: `lidOpen.wav`, plus optional
    /// variants `lidOpen_2.wav`… — a random one is picked each time so
    /// repeats don't get stale.
    static func packURL(for event: AppEvent, packID: String) -> URL? {
        packFiles(for: event, packID: packID).randomElement()
    }

    static func packHasSound(for event: AppEvent, packID: String) -> Bool {
        !packFiles(for: event, packID: packID).isEmpty
    }

    /// Variants in stable order: lidOpen.wav, lidOpen_2.wav, lidOpen_3.wav…
    /// so "Variant N" in the UI always means the same file.
    static func sortedPackFiles(for event: AppEvent, packID: String) -> [URL] {
        packFiles(for: event, packID: packID).sorted { a, b in
            func index(_ u: URL) -> Int {
                let base = u.deletingPathExtension().lastPathComponent
                if let sep = base.range(of: "_", options: .backwards),
                   let n = Int(base[sep.upperBound...]) { return n }
                return 1
            }
            return index(a) < index(b)
        }
    }

    /// Bundled packs never change while the app runs, but this was being
    /// called ~50 times per window redraw (once per event row, per pack, plus
    /// menus) — each one a directory listing.
    private static var packFilesCache: [String: [URL]] = [:]

    private static func packFiles(for event: AppEvent, packID: String) -> [URL] {
        let cacheKey = "\(packID)/\(event.rawValue)"
        if let hit = packFilesCache[cacheKey] { return hit }
        guard let resources = Bundle.main.resourceURL else { return [] }
        let packDir = resources.appendingPathComponent("Sounds/\(packID)")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: packDir, includingPropertiesForKeys: nil)) ?? []
        let matches = files.filter { url in
            let base = url.deletingPathExtension().lastPathComponent
            return base == event.rawValue || base.hasPrefix(event.rawValue + "_")
        }
        packFilesCache[cacheKey] = matches
        return matches
    }

    // MARK: - NSSoundDelegate

    func sound(_ sound: NSSound, didFinishPlaying finished: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.active.removeAll { $0 === sound }
        }
    }
}
