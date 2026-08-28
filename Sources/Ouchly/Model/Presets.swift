import AppKit
import UniformTypeIdentifiers

/// Export/import of the whole configuration as a single shareable file:
/// a zip holding settings.json plus the user's custom sounds. On import,
/// custom-sound paths are remapped to this Mac's library so a preset made
/// on another machine still works.
enum Presets {

    static func export(settings: AppSettings) -> String? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Ouchly Preset.zip"
        panel.message = "Save your Ouchly setup (settings + your sounds) as one file"
        guard panel.runModal() == .OK, let dest = panel.url else { return nil }

        do {
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent("OuchlyPreset-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: staging) }

            // Strip absolute paths before writing: they contain the macOS
            // account name (often a real surname) and are useless to the
            // recipient anyway — import matches sounds by filename.
            var portable = settings
            for event in AppEvent.allCases {
                if case .custom(let path) = portable[event].source {
                    portable[event].source = .custom(URL(fileURLWithPath: path).lastPathComponent)
                }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(portable).write(to: staging.appendingPathComponent("settings.json"))

            // Ship ONLY sounds actually assigned to an event. Copying the
            // whole library would hand over every recording ever made —
            // including ones the user long since unassigned and forgot about.
            var wanted = Set<String>()
            for event in AppEvent.allCases {
                if case .custom(let path) = settings[event].source {
                    wanted.insert(URL(fileURLWithPath: path).lastPathComponent)
                }
            }
            let customOut = staging.appendingPathComponent("Custom")
            try FileManager.default.createDirectory(at: customOut, withIntermediateDirectories: true)
            var shipped = 0
            for file in SoundLibrary.files()
            where wanted.contains(file.lastPathComponent) && !file.lastPathComponent.hasPrefix(".") {
                try? FileManager.default.copyItem(
                    at: file, to: customOut.appendingPathComponent(file.lastPathComponent))
                shipped += 1
            }

            try? FileManager.default.removeItem(at: dest)
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            zip.arguments = ["-c", "-k", "--sequesterRsrc", staging.path, dest.path]
            try zip.run()
            zip.waitUntilExit()
            guard zip.terminationStatus == 0 else { return "Archiving failed" }
            return shipped > 0
                ? "Preset saved with \(shipped) of your sounds"
                : "Preset saved (settings only)"
        } catch {
            return "Export failed: \(error.localizedDescription)"
        }
    }

    static func importPreset(into store: SettingsStore) -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Ouchly preset file"
        guard panel.runModal() == .OK, let src = panel.url else { return nil }

        do {
            let staging = FileManager.default.temporaryDirectory
                .appendingPathComponent("OuchlyImport-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: staging) }

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", src.path, staging.path]
            try unzip.run()
            unzip.waitUntilExit()
            guard unzip.terminationStatus == 0 else { return "Cannot open this file" }

            let settingsURL = staging.appendingPathComponent("settings.json")
            guard let data = try? Data(contentsOf: settingsURL),
                  var imported = try? JSONDecoder().decode(AppSettings.self, from: data) else {
                return "No valid settings inside this file"
            }

            // Bring the sounds in (unique names, nothing overwritten) and
            // remember where each file landed by its original basename.
            var landed: [String: String] = [:]
            let customDir = staging.appendingPathComponent("Custom")
            if let files = try? FileManager.default.contentsOfDirectory(
                at: customDir, includingPropertiesForKeys: nil) {
                for file in files where SoundLibrary.audioExtensions.contains(file.pathExtension.lowercased()) {
                    if let stored = SoundLibrary.importFile(from: file) {
                        landed[file.lastPathComponent] = stored.path
                    }
                }
            }

            // Reject pack references that try to walk out of the bundle:
            // packID/fileName come from someone else's JSON.
            for event in AppEvent.allCases {
                if case .packFile(let packID, let fileName) = imported[event].source {
                    let sane = SoundPack.byID(packID) != nil
                        && !fileName.contains("/") && !fileName.contains("..")
                    if !sane { imported[event].source = .pack }
                }
            }

            // Remap custom sources: the preset's absolute paths belong to
            // the machine it was exported on.
            for event in AppEvent.allCases {
                if case .custom(let oldPath) = imported[event].source {
                    let base = URL(fileURLWithPath: oldPath).lastPathComponent
                    if let newPath = landed[base] {
                        imported[event].source = .custom(newPath)
                    } else if FileManager.default.fileExists(atPath: oldPath) {
                        // same machine, file already in place — keep it
                    } else {
                        imported[event].source = .pack
                    }
                }
            }

            store.settings = imported
            let count = landed.count
            return count > 0 ? "Preset applied, \(count) sounds imported"
                             : "Preset applied"
        } catch {
            return "Import failed: \(error.localizedDescription)"
        }
    }
}
