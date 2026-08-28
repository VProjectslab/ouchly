import SwiftUI

/// The cat lives here. Stroke the trackpad to pet it, feed it, watch it doze
/// off when you leave it alone.
struct PetTab: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var player: SoundPlayer
    /// Engine commands arrive as closures, NOT through @EnvironmentObject:
    /// subscribing to Engine redrew this whole tab (cat animation included)
    /// on every diagnostics update, four times a second.
    let startPurring: () -> Void
    let stopPurring: () -> Void
    /// The last app event. The cat reacts to it — but we observe this single
    /// value rather than the whole engine, or the tab would redraw on every
    /// diagnostics tick.
    let reaction: Engine.CatReaction?

    @State private var animation: CatAnimation = .sitting
    @State private var petting = false
    @State private var mood = "Stroke the trackpad to pet me"
    @State private var idleSince = Date()
    @State private var idleTimer: Timer?
    @State private var treats = 0

    var body: some View {
        VStack(spacing: 14) {
            Text(mood)
                .font(.title3.weight(.medium))
                .foregroundStyle(petting ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .animation(.easeInOut(duration: 0.2), value: mood)

            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(petting ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                  lineWidth: petting ? 3 : 1)

                CatView(animation: animation) {
                    // one-shot finished → back to idling
                    animation = .sitting
                }

                // Invisible trackpad reader on top of the cat
                PurrPadView { active in
                    guard active != petting else { return }
                    petting = active
                    if active {
                        startPurring()
                        animation = .washing          // eyes closed, enjoying it
                        mood = "Purrr…"
                    } else {
                        stopPurring()
                        animation = .sitting
                        mood = "More, please"
                        touchIdle()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Button {
                    feed()
                } label: {
                    Label("Give a treat", systemImage: "fish.fill")
                }
                .buttonStyle(.borderedProminent)

                if treats > 0 {
                    Text("\(treats) treat\(treats == 1 ? "" : "s") today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("Keep this window in front — petting reads the trackpad, and that only works while the app is active. No system permissions needed.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .onChange(of: reaction) { value in
            guard let value else { return }
            react(to: value.event)
        }
        .onAppear { touchIdle() }
        .onDisappear {
            stopPurring()
            idleTimer?.invalidate()
        }
    }

    // MARK: - Behaviour

    /// How the cat answers what is happening to the laptop.
    private func react(to event: AppEvent) {
        guard !petting else { return }        // being petted — don't interrupt
        idleSince = Date()

        switch event {
        case .slapHard:
            animation = .scared
            mood = "HEY! What was that for?"
        case .slapSoft:
            animation = .scared
            mood = "Hey, watch it"
        case .lidOpen:
            animation = .pawing               // waves a paw: hello
            mood = "Oh, you're back"
        case .lidClose:
            animation = .sleeping
            mood = "Fine, I'll nap"
        case .powerConnected:
            animation = .jumping              // dinner has arrived
            mood = "Dinner time!"
        case .powerDisconnected:
            animation = .sittingTail
            mood = "Hey, my dinner"
        case .lidMove, .petIdle:
            return                            // the cat stays quiet for these
        }

        // Back to ordinary life after a couple of seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if !petting, animation != .sleeping {
                animation = .sitting
                mood = "Stroke the trackpad to pet me"
            }
        }
    }

    private func feed() {
        treats += 1
        idleSince = Date()
        animation = .jumping                 // pounces on the treat
        mood = "Nom nom nom"
        // A cat trill from the cat pack, NOT the charger event: with the
        // spicy pack selected, feeding the cat played a moan.
        if let treat = SoundPlayer.catSound(.powerConnected) {
            player.play(url: treat, volume: store.settings.masterVolume * 0.8)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            animation = .washingLong          // washes up after eating
            mood = "That was good"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if !petting { animation = .sitting; mood = "Stroke the trackpad to pet me" }
            }
        }
    }

    /// Idle behaviour: after a while the cat gets bored, then falls asleep.
    private func touchIdle() {
        idleSince = Date()
        idleTimer?.invalidate()
        let t = Timer(timeInterval: 5, repeats: true) { _ in
            guard !petting else { return }
            let idle = Date().timeIntervalSince(idleSince)
            switch idle {
            case 60...:
                if animation != .sleeping {
                    animation = .sleeping
                    mood = "Zzz…"
                }
            case 20..<60:
                // Small signs of life so it doesn't look frozen
                if animation == .sitting, Bool.random() {
                    animation = Bool.random() ? .sittingTail : .washing
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        if !petting, animation != .sleeping { animation = .sitting }
                    }
                }
            default:
                break
            }
        }
        RunLoop.main.add(t, forMode: .common)
        idleTimer = t
    }
}
