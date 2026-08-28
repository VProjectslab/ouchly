import AppKit
import AVFoundation

/// Records a custom sound from the microphone for one event.
/// Files land in Application Support/Ouchly/Custom/, one per event —
/// re-recording replaces the previous take.
final class SoundRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {

    enum State: Equatable {
        case idle
        case denied            // mic permission refused
        case recording
        case recorded(URL)     // take done, not yet saved
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var elapsed: TimeInterval = 0

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var previewSound: NSSound?

    private static func takeURL(for event: AppEvent) -> URL {
        SoundLibrary.dir.appendingPathComponent(".\(event.rawValue)-take.wav")
    }

    // MARK: - Recording

    func startRecording(for event: AppEvent) {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else {
                    self.state = .denied
                    return
                }
                self.beginRecording(for: event)
            }
        }
    }

    private func beginRecording(for event: AppEvent) {
        // Double-tap on Record (the button stays up until the async permission
        // callback lands) used to leave an orphaned timer ticking forever and
        // a second recorder writing into the same file.
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        recorder = nil
        do {
            SoundLibrary.ensureDir()          // 0700: your voice, your folder
            let url = Self.takeURL(for: event)
            try? FileManager.default.removeItem(at: url)

            // Linear PCM (.wav), not AAC: playback now goes through NSSound,
            // and PCM is the format it handles without question. A few seconds
            // of mono audio costs a few hundred KB — irrelevant here.
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.record()
            self.recorder = recorder
            state = .recording
            elapsed = 0

            // .common mode so the 10-second cap still fires while a menu is
            // open — otherwise the mic keeps recording past what the UI promises.
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let rec = self.recorder else { return }
                self.elapsed = rec.currentTime
                if rec.currentTime >= 10 { self.stopRecording() }   // hard cap 10 s
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } catch {
            NSLog("Ouchly: recording failed to start: \(error)")
            state = .idle
        }
    }

    func stopRecording() {
        timer?.invalidate()
        timer = nil
        guard let recorder else { return }
        let url = recorder.url
        recorder.stop()
        self.recorder = nil
        state = .recorded(url)
    }

    // MARK: - Preview & save

    /// NSSound, not AVAudioPlayer: the latter spins up CoreAudio threads that
    /// never sleep again, which is exactly what SoundPlayer was rewritten to
    /// avoid. One click on "Listen" used to undo that.
    func preview() {
        guard case .recorded(let url) = state else { return }
        previewSound?.stop()
        previewSound = NSSound(contentsOf: url, byReference: false)
        previewSound?.play()
    }

    /// Save the take into the user's sound library under a chosen name.
    /// Never overwrites — names get a numeric suffix if taken.
    func save(named name: String) -> String? {
        guard case .recorded(let takeURL) = state else { return nil }
        let final = SoundLibrary.uniqueURL(name: name, ext: "wav")
        do {
            try FileManager.default.moveItem(at: takeURL, to: final)
            SoundLibrary.lockDown(final)      // 0600, same reason
            state = .idle
            return final.path
        } catch {
            NSLog("Ouchly: cannot save recording: \(error)")
            return nil
        }
    }

    /// Order matters: stop first, THEN delete. The old order checked for a
    /// finished take while still recording, so closing the sheet mid-record
    /// left the user's voice on disk under a dot-file name.
    func discard() {
        if state == .recording { stopRecording() }
        if case .recorded(let url) = state {
            try? FileManager.default.removeItem(at: url)
        }
        recorder?.stop()
        recorder = nil
        timer?.invalidate()
        timer = nil
        state = .idle
    }

    deinit {
        timer?.invalidate()
        if let recorder, recorder.isRecording {
            recorder.stop()
            try? FileManager.default.removeItem(at: recorder.url)
        }
        // A finished-but-unsaved take used to survive here: closing the sheet
        // with Esc left the voice recording on disk until the next launch,
        // while the user was sure they had cancelled it.
        if case .recorded(let url) = state {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Sweep leftovers from earlier crashes or Esc-closed sheets.
    static func cleanUpStaleTakes() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: SoundLibrary.dir, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(".")
            && file.lastPathComponent.contains("-take") {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
