import Foundation

/// The user's own sounds: recordings and imported files.
/// Lives in Application Support/Ouchly/Custom/, filename = display name.
/// Nothing here is ever overwritten silently — saves get unique names.
enum SoundLibrary {

    static let audioExtensions = ["m4a", "wav", "mp3", "aiff", "aif", "caf"]

    static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Ouchly/Custom")
    }

    /// Create the library folder with the app as its only reader.
    ///
    /// Voice recordings are the user's own voice; there is no reason for other
    /// accounts on the machine to read them, and default 0755 says otherwise.
    @discardableResult
    static func ensureDir() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: dir, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            return true
        } catch {
            NSLog("Ouchly: cannot create sound library: \(error)")
            return false
        }
    }

    /// 0600 on the file itself — same reasoning as the folder.
    ///
    /// Symlinks are skipped deliberately: setAttributes follows them, so a
    /// preset from someone else containing a link named "purr.wav" would have
    /// us change the permissions of whatever it points at — on every launch,
    /// since lockDownExisting() runs at startup.
    static func lockDown(_ url: URL) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard (attrs?[.type] as? FileAttributeType) != .typeSymbolicLink else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: url.path)
    }

    /// Tighten permissions on recordings made before this was enforced.
    /// Runs at launch: a fix that only applies to new files leaves the user's
    /// existing voice recordings readable by every account on the machine.
    static func lockDownExisting() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700],
                                               ofItemAtPath: dir.path)
        for url in files() { lockDown(url) }
    }

    /// Strip anything that could make a "name" leave the folder.
    /// appendingPathComponent does NOT escape slashes for file URLs, so a
    /// name like "../../Library/LaunchAgents/x" would write outside the
    /// library. Leading dots are dropped too — a hidden file the user cannot
    /// see in the list is just a support request waiting to happen.
    private static func safeName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for bad in ["/", "\\", ":"] { s = s.replacingOccurrences(of: bad, with: "-") }
        while s.hasPrefix(".") { s.removeFirst() }
        s = String(s.prefix(60))
        return s.isEmpty ? "sound" : s
    }

    static func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        return all
            .filter { !$0.lastPathComponent.hasPrefix(".") }   // unfinished takes
            .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func displayName(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    /// "scream" → Custom/scream.m4a, or scream 2.m4a if taken, etc.
    static func uniqueURL(name: String, ext: String) -> URL {
        let base = safeName(name)
        var candidate = dir.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    /// Copy an external file in (so the sound survives the original moving).
    /// Only real files: a preset from a stranger may carry symlinks pointing
    /// at the user's own documents, and copyItem would reproduce the link
    /// rather than the sound.
    static func importFile(from source: URL) -> URL? {
        let type = (try? FileManager.default.attributesOfItem(atPath: source.path))?[.type]
        guard (type as? FileAttributeType) == .typeRegular else {
            NSLog("Ouchly: skipped \(source.lastPathComponent) — not a regular file")
            return nil
        }
        do {
            ensureDir()
            let dest = uniqueURL(name: source.deletingPathExtension().lastPathComponent,
                                 ext: source.pathExtension.lowercased())
            try FileManager.default.copyItem(at: source, to: dest)
            lockDown(dest)
            return dest
        } catch {
            NSLog("Ouchly: import failed: \(error)")
            return nil
        }
    }

    static func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
