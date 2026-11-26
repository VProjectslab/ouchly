import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// One row per event: icon, name, sound-source menu (the mixer), preview,
/// volume, enable toggle.
struct EventsTab: View {
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        Form {
            SlapSetupBanner()
            Section {
                ForEach(AppEvent.allCases) { event in
                    EventRow(event: event)
                }
            } header: {
                Text("Events")
            } footer: {
                Text("Each event can take its sound from any pack, your recordings, or an imported file.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct EventRow: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var player: SoundPlayer
    let event: AppEvent
    @State private var showRecorder = false

    private var eventBinding: Binding<EventSettings> {
        Binding(
            get: { store.settings[event] },
            set: { store.settings[event] = $0 }
        )
    }

    /// Whether anything would actually play for this event right now.
    private var hasSound: Bool {
        player.resolveURL(for: event, settings: store.settings) != nil
    }

    @State private var showInfo = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: event.sfSymbol)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(event.title)
                    if event == .petIdle {
                        Button {
                            showInfo.toggle()
                        } label: {
                            Image(systemName: "info.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .popover(isPresented: $showInfo, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Pet Mode", systemImage: "pawprint.fill")
                                    .font(.headline)
                                Text("Turns your Mac into a quiet housemate: every now and then it makes a little sound on its own — at a random moment, not on a schedule.")
                                Text("How often, roughly, is set in Settings → Pet Mode. Sounds come from the selected pack (or your own, via the source menu).")
                                Text("It stays silent during quiet hours, with headphones muted, and when the master switch is off.")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            .padding(16)
                            .frame(width: 320)
                        }
                    }
                }
                Text(sourceLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            sourceMenu

            Button {
                player.preview(event: event, settings: store.settings)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .help(hasSound ? "Preview this event's sound"
                           : "No sound assigned yet — you'll hear a placeholder knock")

            Slider(value: eventBinding.volume, in: 0...1)
                .frame(width: 120)
                .disabled(!eventBinding.enabled.wrappedValue)

            Toggle("", isOn: eventBinding.enabled)
                .toggleStyle(.switch)
                .labelsHidden()
        }
        .padding(.vertical, 2)
        .opacity(eventBinding.enabled.wrappedValue ? 1 : 0.55)
        .sheet(isPresented: $showRecorder) {
            RecordSheet(event: event)
        }
    }

    // MARK: - Source menu (the mixer)

    private var sourceMenu: some View {
        Menu {
            Button {
                store.settings[event].source = .pack
            } label: {
                menuItemLabel("Selected pack", checked: store.settings[event].source == .pack)
            }

            Section("Packs (random variant)") {
                ForEach(SoundPack.builtin) { pack in
                    if SoundPlayer.packHasSound(for: event, packID: pack.id) {
                        Button {
                            store.settings[event].source = .packSpecific(pack.id)
                        } label: {
                            menuItemLabel(pack.name,
                                          checked: store.settings[event].source == .packSpecific(pack.id))
                        }
                    }
                }
            }
            // Picking one specific variant lives in Sounds → Browse sounds.

            let library = SoundLibrary.files()
            if !library.isEmpty {
                Section("My Sounds") {
                    ForEach(library, id: \.path) { file in
                        Button {
                            store.settings[event].source = .custom(file.path)
                        } label: {
                            menuItemLabel(SoundLibrary.displayName(file),
                                          checked: store.settings[event].source == .custom(file.path))
                        }
                    }
                }
            }

            Divider()
            Button {
                showRecorder = true
            } label: {
                Label("Record new…", systemImage: "mic.fill")
            }
            Button {
                importFile()
            } label: {
                Label("Import file…", systemImage: "folder")
            }
        } label: {
            Image(systemName: sourceIcon)
                .font(.title3)
                .foregroundStyle(sourceIsCustom ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Where this event's sound comes from")
    }

    private func menuItemLabel(_ title: String, checked: Bool) -> some View {
        HStack {
            if checked { Image(systemName: "checkmark") }
            Text(title)
        }
    }

    private var sourceIsCustom: Bool {
        if case .custom = store.settings[event].source { return true }
        return false
    }

    private var sourceIcon: String {
        switch store.settings[event].source {
        case .pack:         return "square.stack"
        case .packSpecific: return "pin"
        case .packFile:     return "pin.fill"
        case .custom:       return "person.wave.2.fill"
        }
    }

    private var sourceLabel: String {
        switch store.settings[event].source {
        case .pack:
            let name = SoundPack.byID(store.settings.selectedPackID)?.name ?? "?"
            return "Pack: \(name)"
        case .packSpecific(let id):
            return "Pinned: \(SoundPack.byID(id)?.name ?? id) (random)"
        case .packFile(let id, let file):
            let variants = SoundPlayer.sortedPackFiles(for: event, packID: id)
            let n = (variants.firstIndex { $0.lastPathComponent == file } ?? 0) + 1
            return "\(SoundPack.byID(id)?.name ?? id) · variant \(n)"
        case .custom(let path):
            return "Mine: \(SoundLibrary.displayName(URL(fileURLWithPath: path)))"
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an audio file for “\(event.title)”"
        if panel.runModal() == .OK, let src = panel.url,
           let stored = SoundLibrary.importFile(from: src) {
            store.settings[event].source = .custom(stored.path)
        }
    }
}
