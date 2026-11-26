import Foundation

/// The "Enable slaps" / "Remove" buttons: runs install_slaps.sh or
/// uninstall_slaps.sh (shipped inside the app bundle) through the standard
/// macOS administrator password dialog, so nobody has to open Terminal.
///
/// Nothing new is granted here: it is exactly the same script, with the same
/// checks, that `bash install_slaps.sh` runs from the repository.
enum SlapSetup {

    enum Outcome {
        case done
        case cancelled
        case failed(String)
    }

    static func install(completion: @escaping (Outcome) -> Void) {
        let helper = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/ouchly-sensord").path
        run(script: "install_slaps", arguments: [helper, NSUserName()],
            prompt: "Ouchly needs your password once to set up slap detection.",
            completion: completion)
    }

    static func uninstall(completion: @escaping (Outcome) -> Void) {
        run(script: "uninstall_slaps", arguments: [],
            prompt: "Ouchly needs your password to remove the slap helper.",
            completion: completion)
    }

    // MARK: -

    private static func run(script name: String, arguments: [String], prompt: String,
                            completion: @escaping (Outcome) -> Void) {
        guard let script = Bundle.main.url(forResource: name, withExtension: "sh") else {
            completion(.failed("\(name).sh is missing from the app. Rebuild with build.sh."))
            return
        }

        // Every value goes in as an AppleScript string literal and then through
        // `quoted form of`, so a path with spaces or quotes stays one argument
        // and can never turn into extra shell commands.
        let shellParts = ([ "/bin/bash", script.path ] + arguments)
            .map { "quoted form of \(appleScriptLiteral($0))" }
            .joined(separator: " & \" \" & ")
        // All script output goes to stderr: on failure that is what AppleScript
        // puts in the error message, so the script's own "ABORTED: why" reaches us.
        let source = "do shell script (\(shellParts) & \" 1>&2\") with prompt \(appleScriptLiteral(prompt)) with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = Pipe()
        process.terminationHandler = { proc in
            let text = String(data: errors.fileHandleForReading.readDataToEndOfFile(),
                              encoding: .utf8) ?? ""
            let outcome: Outcome
            if proc.terminationStatus == 0 {
                outcome = .done
            } else if text.contains("-128") {          // user pressed Cancel
                outcome = .cancelled
            } else {
                outcome = .failed(lastMeaningfulLine(text))
            }
            DispatchQueue.main.async { completion(outcome) }
        }
        do {
            try process.run()
        } catch {
            completion(.failed(error.localizedDescription))
        }
    }

    private static func appleScriptLiteral(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// osascript wraps the script's output in "execution error: … (1)";
    /// the useful part is the script's own last message.
    private static func lastMeaningfulLine(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var line = lines.last(where: { $0.contains("ABORTED") }) ?? lines.last ?? "Setup failed"
        // "0:222: execution error: Helper not found. (1)" → "Helper not found."
        if let r = line.range(of: "execution error: ") { line = String(line[r.upperBound...]) }
        if let r = line.range(of: #"\s*\(-?\d+\)$"#, options: .regularExpression) {
            line.removeSubrange(r)
        }
        return line
    }
}
