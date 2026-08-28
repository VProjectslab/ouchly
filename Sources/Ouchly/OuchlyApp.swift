import SwiftUI

@main
struct OuchlyApp: App {
    @StateObject private var store: SettingsStore
    @StateObject private var player: SoundPlayer
    @StateObject private var engine: Engine

    init() {
        SoundRecorder.cleanUpStaleTakes()   // sweep aborted recordings
        SoundLibrary.lockDownExisting()     // 0600 on recordings made earlier
        let store = SettingsStore()
        let player = SoundPlayer()
        _store = StateObject(wrappedValue: store)
        _player = StateObject(wrappedValue: player)
        _engine = StateObject(wrappedValue: Engine(store: store, player: player))
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(engine)
        }
        .windowResizability(.contentSize)

        // Mini remote in the menu bar: works with the window closed.
        MenuBarExtra {
            MenuBarContent()
                .environmentObject(store)
        } label: {
            Image(systemName: store.settings.masterEnabled
                  ? "waveform.circle.fill" : "waveform.slash")
        }
    }
}

private struct MenuBarContent: View {
    @EnvironmentObject var store: SettingsStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Sounds enabled", isOn: $store.settings.masterEnabled)

        Picker("Sound pack", selection: $store.settings.selectedPackID) {
            ForEach(SoundPack.builtin) { pack in
                Text(pack.name).tag(pack.id)
            }
        }

        Divider()

        Button("Open Ouchly…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        Button("Quit Ouchly") {
            NSApp.terminate(nil)
        }
    }
}
