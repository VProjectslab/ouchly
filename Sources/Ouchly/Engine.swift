import AppKit          // NSApplication.willTerminateNotification
import Combine
import Foundation

/// Wires sensors to the sound player, honoring user settings.
/// Sensors report raw happenings; Engine decides what (and whether) to play.
struct LogEntry: Identifiable {
    let id = UUID()
    let time: Date
    let title: String
    let note: String?
}

final class Engine: ObservableObject {
    let lid = LidSensor()
    let power = PowerMonitor()
    let motion = MotionSensor()
    let output = AudioOutputMonitor()

    /// Last events, newest first. Shown in the tucked-away Activity list.
    @Published private(set) var log: [LogEntry] = []

    /// The cat watches these and reacts. Carries a unique id so two identical
    /// events in a row (two slaps!) still count as two — onChange only fires
    /// when the value actually differs.
    struct CatReaction: Equatable {
        let event: AppEvent
        let id = UUID()
    }
    @Published var lastCatReaction: CatReaction?

    private let store: SettingsStore
    private let player: SoundPlayer
    private let haptics = HapticPurr()
    private var forwarders: [AnyCancellable] = []
    private var petTimer: Timer?
    /// True while a finger is stroking the trackpad on the Pet tab.
    ///
    /// Touching the machine nudges the lid by a fraction of a degree, and the
    /// lid sensor reads that as movement — so petting the cat was playing the
    /// Lid Moving sound (a moan, with the spicy pack on). While petting, the
    /// lid channel stays quiet: the purr is the only thing you should hear.
    private var isPetting = false

    /// The one silence gate all real events pass through.
    /// Previews from the UI deliberately bypass it.
    var silenceReason: String? {
        let s = store.settings
        if !s.masterEnabled {
            return "Ouchly is switched off"
        }
        if s.muteWithHeadphones && output.isHeadphones {
            return "headphones connected"
        }
        if s.quietHoursEnabled {
            let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let minutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
            let start = s.quietStartMinutes, end = s.quietEndMinutes
            let inWindow = start <= end
                ? (minutes >= start && minutes < end)
                : (minutes >= start || minutes < end)   // overnight, e.g. 22:00–08:00
            if inWindow { return "quiet hours" }
        }
        return nil
    }

    private var silencedNow: Bool { silenceReason != nil }

    init(store: SettingsStore, player: SoundPlayer) {
        self.store = store
        self.player = player

        // Nested ObservableObjects don't bubble up on their own, so we forward
        // their changes — but THROTTLED to once per second.
        //
        // Every republish makes SwiftUI redraw the whole window, and the
        // profiler showed a quarter of the main thread going into
        // CA::Transaction::commit because of it. Diagnostics shows an angle
        // and a g-value — once per second reads as "live" to the eye and
        // costs four times less than 4/sec.
        // ONE merged pipeline, not four separate ones: four independent
        // throttles have four independent windows and can still fire four
        // full window redraws per second.
        Publishers.MergeMany(lid.objectWillChange, power.objectWillChange,
                             motion.objectWillChange, output.objectWillChange)
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &forwarders)

        lid.onEvent = { [weak self] event in
            guard let self else { return }
            guard !self.silencedNow else { self.note(event.title, "muted"); return }
            // A discrete lid event interrupts the movement loop so the
            // meow isn't buried under the purr.
            self.player.stopLoop()
            self.player.play(event: event, settings: self.store.settings)
            self.note(event.title, nil)
            self.lastCatReaction = CatReaction(event: event)
        }

        lid.onMovement = { [weak self] speed, moving in
            guard let self else { return }
            guard !self.isPetting else { return }   // stroking the trackpad shakes the lid
            if moving, !self.silencedNow {
                // 25 °/s (slow push) → quiet, 150+ °/s (swing) → full volume.
                let scale = min(max((speed - 20) / 130, 0.25), 1.0)
                self.player.startLoop(event: .lidMove,
                                      settings: self.store.settings,
                                      volumeScale: scale)
                if self.store.settings.hapticPurr { self.haptics.start() }
            } else {
                self.player.stopLoop()
                self.haptics.stop()
            }
        }

        power.onEvent = { [weak self] event in
            guard let self else { return }
            guard !self.silencedNow else { self.note(event.title, "muted"); return }
            self.player.play(event: event, settings: self.store.settings)
            self.note(event.title, nil)
            self.lastCatReaction = CatReaction(event: event)
        }

        motion.onImpact = { [weak self] strength in
            guard let self, !self.silencedNow else { return }
            // A real slap peaks at a few g; hundreds mean a misread channel.
            guard strength < 20 else { return }
            let s = self.store.settings
            // Sensitivity slider maps the "hard slap" threshold from 0.12 g
            // (calm — only real smacks) down to 0.035 g (jumpy — light taps).
            // Soft slaps get their own, much lower curve: real light taps on
            // a real light tap measures only 0.015–0.03 g, so tying soft to a
            // fraction of hard made them fire rarely.
            // Both curves sit above the helper's own noise floor (0.030),
            // otherwise the slider's "jumpy" end just lets noise through.
            let hard = 0.14 - s.slapSensitivity * 0.07     // 0.14 … 0.07
            let soft = 0.075 - s.slapSensitivity * 0.035   // 0.075 … 0.04
            if strength >= hard {
                self.player.play(event: .slapHard, settings: s)
                self.note("Hard Slap", String(format: "%.3f g", strength))
                self.lastCatReaction = CatReaction(event: .slapHard)
            } else if strength >= soft {
                self.player.play(event: .slapSoft, settings: s)
                self.note("Light Slap", String(format: "%.3f g", strength))
                self.lastCatReaction = CatReaction(event: .slapSoft)
            }
        }

        lid.start()
        power.start()
        output.start()
        // motion is NOT started here on purpose — see syncMotion().
        syncMotion()

        // Settings change → maybe the root helper is no longer needed.
        // receive(on:) matters: objectWillChange fires BEFORE the value
        // changes, so reading settings synchronously would give the old one.
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.syncMotion() }
            .store(in: &forwarders)

        // Quitting is the normal way this app ends, and the helper must not
        // outlive it holding sensors awake.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in self?.shutDown() }

        schedulePet()
    }

    // MARK: - The root helper runs only when it is actually needed

    /// Slap detection is the ONLY feature that needs root, so the helper has
    /// no business running while slaps are off. It used to start with the app
    /// and never stop: someone who never slaps their Mac still got a permanent
    /// root process and woken-up sensors, with no way to switch it off short
    /// of quitting. Least privilege applies inside your own app too.
    private func syncMotion() {
        let s = store.settings
        let needed = s.masterEnabled && (s[.slapSoft].enabled || s[.slapHard].enabled)
        guard needed != motion.running else { return }
        if needed { motion.start() } else { motion.stop() }
    }

    /// After the slap setup (or removal): start over from a clean state, so
    /// slaps work right away without relaunching the app.
    func retrySlaps() {
        motion.stop()
        syncMotion()
    }

    /// Called when the app quits: hand the sensors back without waiting for
    /// the pipe to be closed by process teardown.
    func shutDown() {
        motion.stop()
        haptics.stop()
        player.stopLoop()
    }

    // MARK: - Pet Mode

    /// A pet doesn't run on a schedule: next sound comes at a random moment
    /// between 0.5× and 1.5× of the configured average interval.
    private func schedulePet() {
        let average = min(max(store.settings.petIntervalMinutes, 5), 60) * 60
        let delay = Double.random(in: (average * 0.5)...(average * 1.5))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.store.settings[.petIdle].enabled, !self.silencedNow {
                self.player.play(event: .petIdle, settings: self.store.settings)
                self.note("Pet Mode", "spontaneous")
            }
            self.schedulePet()
        }
        RunLoop.main.add(timer, forMode: .common)
        petTimer = timer
    }

    /// Petting: trackpad vibration plus the purring sound, for as long as a
    /// finger keeps moving. The original PurrPad idea, finally.
    /// Petting: trackpad vibration plus a real cat purr.
    ///
    /// The purr is a FIXED file from the cat pack, not the lidMove event —
    /// that borrowed sound turned stroking the cat into a door creak, or a
    /// moan when the spicy pack was selected.
    func startPurring() {
        guard !silencedNow else { return }
        isPetting = true
        player.stopLoop()          // kill any lid-movement sound already playing
        if store.settings.hapticPurr { haptics.start() }
        player.startPurrLoop(volumeScale: 0.7,
                             masterVolume: store.settings.masterVolume)
    }

    func stopPurring() {
        isPetting = false
        haptics.stop()
        player.stopLoop()
    }

    /// Two seconds of purr on demand — separates "haptics don't work at all"
    /// from "they don't fire while the lid moves".
    func testHaptics() {
        haptics.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.haptics.stop()
        }
    }

    // MARK: - Activity log

    private func note(_ title: String, _ detail: String?) {
        DispatchQueue.main.async {
            self.log.insert(LogEntry(time: Date(), title: title, note: detail), at: 0)
            if self.log.count > 25 { self.log.removeLast(self.log.count - 25) }
        }
    }
}
