import SwiftUI
import AppKit

/// Sound pack picker. Pack audio files arrive at stage 8;
/// selection and persistence already work.
struct SoundsTab: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var player: SoundPlayer
    @State private var libraryFiles: [URL] = []

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(SoundPack.builtin) { pack in
                    PackCard(pack: pack,
                             isSelected: store.settings.selectedPackID == pack.id)
                        .onTapGesture {
                            store.settings.selectedPackID = pack.id
                        }
                }
            }
            .padding()

            Text("A pack is the theme for all events at once. Any single event can pick its own source in Events.")
                .font(.caption)
                .foregroundStyle(.secondary)

            GroupBox {
                if libraryFiles.isEmpty {
                    Text("Nothing yet. Record via the mixer menu in Events, or import any audio file there.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(libraryFiles, id: \.path) { file in
                            HStack {
                                Image(systemName: "person.wave.2.fill")
                                    .foregroundStyle(.red)
                                Text(SoundLibrary.displayName(file))
                                Spacer()
                                Button {
                                    player.play(url: file, volume: store.settings.masterVolume)
                                } label: {
                                    Image(systemName: "play.circle")
                                }
                                .buttonStyle(.borderless)
                                Button(role: .destructive) {
                                    SoundLibrary.delete(file)
                                    refresh()
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 6)
                            if file != libraryFiles.last { Divider() }
                        }
                    }
                }
            } label: {
                Label("My Sounds", systemImage: "waveform.badge.mic")
            }
            .padding([.horizontal, .bottom])
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        libraryFiles = SoundLibrary.files()
    }
}

private struct PackCard: View {
    let pack: SoundPack
    let isSelected: Bool

    private var locked: Bool { pack.tier == .pro && !Licensing.isPro() }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: pack.sfSymbol)
                .font(.system(size: 30))
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))

            Text(pack.name)
                .font(.headline)

            Text(pack.blurb)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if locked {
                Label("Pro", systemImage: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 120)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                              lineWidth: isSelected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}
