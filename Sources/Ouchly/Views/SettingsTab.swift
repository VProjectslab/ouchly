import SwiftUI
import ServiceManagement

struct SettingsTab: View {
    @EnvironmentObject var store: SettingsStore
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var player: SoundPlayer
    @State private var loginItemError: String?
    @State private var presetMessage: String?

    /// Minutes-since-midnight ↔ Date for the hour-and-minute pickers.
    private func timeBinding(_ keyPath: WritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: {
                let m = store.settings[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60,
                                             second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                store.settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $store.settings.appearance) {
                    ForEach(Appearance.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Volume") {
                HStack {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(value: $store.settings.masterVolume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundStyle(.secondary)
                }
                Text("Master volume, applied on top of each event's own level.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Slap detection") {
                HStack {
                    Text("Calm")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $store.settings.slapSensitivity, in: 0...1)
                    Text("Jumpy")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("Higher sensitivity reacts to lighter taps — and to more false alarms, like typing or a cup landing on the desk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Silence") {
                Toggle("Mute when headphones are connected", isOn: $store.settings.muteWithHeadphones)
                Toggle("Quiet hours", isOn: $store.settings.quietHoursEnabled)
                if store.settings.quietHoursEnabled {
                    HStack {
                        DatePicker("From", selection: timeBinding(\.quietStartMinutes),
                                   displayedComponents: .hourAndMinute)
                        DatePicker("Until", selection: timeBinding(\.quietEndMinutes),
                                   displayedComponents: .hourAndMinute)
                    }
                }
                if let reason = engine.silenceReason {
                    Label("Silent right now: \(reason)", systemImage: "speaker.slash.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Label("Sounds active", systemImage: "speaker.wave.2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Trackpad") {
                Toggle("Purr under your fingers", isOn: $store.settings.hapticPurr)
                HStack {
                    Button {
                        engine.testHaptics()
                    } label: {
                        Label("Test for 2 seconds", systemImage: "hand.point.up.left")
                    }
                    Text("Put a finger on the trackpad first")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("While you move the lid, the trackpad vibrates at 25 pulses per second — the rate of a real cat's purr. Needs a Force Touch trackpad (2015 and later).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Pet Mode") {
                HStack {
                    Text("Often")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $store.settings.petIntervalMinutes, in: 5...60, step: 5)
                        .disabled(!store.settings[.petIdle].enabled)
                    Text("Rarely")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if store.settings[.petIdle].enabled {
                    Text("A spontaneous sound roughly every \(Int(store.settings.petIntervalMinutes)) minutes, at a random moment.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Pet Mode is off — enable it in Events to bring your Mac to life.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Presets") {
                HStack {
                    Button {
                        presetMessage = Presets.export(settings: store.settings)
                    } label: {
                        Label("Export…", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        presetMessage = Presets.importPreset(into: store)
                    } label: {
                        Label("Import…", systemImage: "square.and.arrow.down")
                    }
                }
                Text("One file with your settings plus only the sounds you actually assigned. Share it or move it to another Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let presetMessage {
                    Text(presetMessage)
                        .font(.caption)
                        .foregroundStyle(.tint)
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { store.settings.launchAtLogin },
                    set: { enable in
                        do {
                            if enable {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                            store.settings.launchAtLogin = enable
                            loginItemError = nil
                        } catch {
                            loginItemError = error.localizedDescription
                        }
                    }
                ))
                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Diagnostics") {
                DiagnosticsRow(
                    name: "Lid angle sensor",
                    available: engine.lid.available,
                    detail: engine.lid.available
                        ? String(format: "%.0f° right now", engine.lid.angle)
                        : "Not available on this Mac"
                )
                DiagnosticsRow(
                    name: "Power monitor",
                    available: true,
                    detail: engine.power.onAC ? "On AC power" : "On battery"
                )
                DiagnosticsRow(
                    name: "Accelerometer",
                    available: engine.motion.available,
                    detail: engine.motion.available
                        ? String(format: "±%.3f g now", engine.motion.currentDeviation)
                        : "not working"
                )
                // Full status, wrapped and selectable: on failure the helper
                // reports WHY plus every device it saw — truncating that to
                // one line throws away the only useful diagnostic.
                Text(engine.motion.statusText)
                    .font(.caption)
                    .foregroundStyle(engine.motion.available ? AnyShapeStyle(.secondary)
                                                             : AnyShapeStyle(.orange))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if engine.motion.needsSetup {
                    SlapSetupButton(mode: .install)
                } else if FileManager.default.fileExists(atPath: MotionSensor.helperPath) {
                    SlapSetupButton(mode: .remove)
                }
                DiagnosticsRow(
                    name: "Audio players",
                    available: !player.loopRunning && player.activeCount == 0,
                    detail: player.loopRunning
                        ? "loop RUNNING + \(player.activeCount) one-shot"
                        : "\(player.activeCount) playing"
                )
                DiagnosticsRow(
                    name: "Audio output",
                    available: true,
                    detail: engine.output.isHeadphones
                        ? "\(engine.output.deviceName) (headphones)"
                        : engine.output.deviceName
                )
                if engine.motion.available {
                    Text(engine.motion.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Collapsed and dull on purpose, so nobody expands it idly
                DisclosureGroup("Activity") {
                    if engine.log.isEmpty {
                        Text("Nothing yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(engine.log) { entry in
                            HStack {
                                Text(entry.time, style: .time)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Text(entry.title)
                                Spacer()
                                if let note = entry.note {
                                    Text(note)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .font(.caption)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct DiagnosticsRow: View {
    let name: String
    let available: Bool
    let detail: String

    var body: some View {
        HStack {
            Image(systemName: available ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(available ? .green : .red)
            Text(name)
            Spacer()
            Text(detail)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
