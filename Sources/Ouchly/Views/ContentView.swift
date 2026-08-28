import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var player: SoundPlayer
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(spacing: 0) {
            // Master switch, visible from every tab
            HStack(spacing: 10) {
                Image(systemName: store.settings.masterEnabled
                      ? "waveform.circle.fill" : "waveform.slash")
                    .font(.title2)
                    .foregroundStyle(store.settings.masterEnabled
                                     ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Ouchly")
                        .font(.headline)
                    Text(store.settings.masterEnabled
                         ? "Listening to your Mac"
                         : "Off — no sounds will play")
                        .font(.caption)
                        .foregroundStyle(store.settings.masterEnabled
                                         ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                }
                Spacer()
                Toggle("", isOn: $store.settings.masterEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.large)
                    .labelsHidden()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            TabView {
                EventsTab()
                    .tabItem { Label("Events", systemImage: "bell.badge") }
                SoundsTab()
                    .tabItem { Label("Sounds", systemImage: "music.note.list") }
                PetTab(startPurring: { engine.startPurring() },
                       stopPurring: { engine.stopPurring() },
                       reaction: engine.lastCatReaction)
                    .tabItem { Label("Pet", systemImage: "pawprint.fill") }
                SettingsTab()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
            }
            .disabled(false)
        }
        .frame(minWidth: 560, minHeight: 480)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .onChange(of: store.settings.masterEnabled) { enabled in
            if !enabled { player.stopAll() }   // cut a purr mid-loop too
        }
    }
}
