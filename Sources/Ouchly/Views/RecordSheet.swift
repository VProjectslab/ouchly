import SwiftUI

/// Sheet for recording a new sound into the user's library.
/// The recording is saved under a name (never overwrites) and immediately
/// assigned to the event it was opened from.
struct RecordSheet: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = SoundRecorder()
    @State private var name = ""

    let event: AppEvent

    var body: some View {
        VStack(spacing: 18) {
            Label("Record for: \(event.title)", systemImage: event.sfSymbol)
                .font(.title3.bold())

            switch recorder.state {
            case .idle:
                VStack(spacing: 10) {
                    Text("Record any sound with your voice — it goes to My Sounds and gets assigned to this event.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        recorder.startRecording(for: event)
                    } label: {
                        Label("Record", systemImage: "mic.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    Text("Up to 10 seconds. Press Stop (or Space) to finish.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .denied:
                Label("Microphone access denied. Allow it in System Settings → Privacy & Security → Microphone.",
                      systemImage: "mic.slash")
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            case .recording:
                VStack(spacing: 10) {
                    Image(systemName: "record.circle")
                        .font(.system(size: 44))
                        .foregroundStyle(.red)
                    Text(String(format: "%.1f s", recorder.elapsed))
                        .font(.title2.monospacedDigit())
                    Button("Stop") { recorder.stopRecording() }
                        .keyboardShortcut(.space, modifiers: [])
                }
            case .recorded:
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button {
                            recorder.preview()
                        } label: {
                            Label("Listen", systemImage: "play.circle")
                        }
                        Button {
                            recorder.discard()
                        } label: {
                            Label("Retake", systemImage: "arrow.counterclockwise")
                        }
                    }
                    TextField("Name, e.g. “my scream”", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 260)
                    Button {
                        let fallback = "\(event.title) recording"
                        if let path = recorder.save(named: name.isEmpty ? fallback : name) {
                            store.settings[event].source = .custom(path)
                            dismiss()
                        }
                    } label: {
                        Label("Save & assign", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            Divider()

            HStack {
                Text("Saved sounds live in Sounds → My Sounds.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Close") {
                    recorder.discard()
                    dismiss()
                }
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
