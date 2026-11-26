import SwiftUI

/// Shown at the top of the Events tab while slaps are switched on but can't
/// run yet. One button, the standard macOS password dialog, done.
struct SlapSetupBanner: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        if engine.motion.needsSetup {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Slaps need a one-time setup", systemImage: "hand.raised.fill")
                        .font(.headline)
                    Text("The motion sensor on Apple Silicon is only readable by the system, so Ouchly installs a tiny helper for it. macOS will ask for your password once.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    SlapSetupButton(mode: .install)
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// The install / remove button with its own progress and result line.
struct SlapSetupButton: View {
    enum Mode { case install, remove }

    @EnvironmentObject var engine: Engine
    let mode: Mode
    @State private var busy = false
    @State private var message: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button(mode == .install ? "Enable slaps…" : "Remove slap helper…") {
                    run()
                }
                .disabled(busy)
                if busy { ProgressView().controlSize(.small) }
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    private func run() {
        busy = true
        message = nil
        if mode == .remove {
            // Let the running helper exit and hand the sensors back first.
            engine.motion.stop()
        }
        let finish: (SlapSetup.Outcome) -> Void = { outcome in
            busy = false
            switch outcome {
            case .done:
                failed = false
                message = mode == .install ? "Done — slap your Mac." : "Removed."
            case .cancelled:
                failed = false
                message = nil
            case .failed(let why):
                failed = true
                message = why
            }
            engine.retrySlaps()
        }
        switch mode {
        case .install: SlapSetup.install(completion: finish)
        case .remove:  SlapSetup.uninstall(completion: finish)
        }
    }
}
