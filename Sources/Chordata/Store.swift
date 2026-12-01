import Foundation
import ChordataCore

/// Files under ~/.config/chordata: config.json (yours to edit), state.json (menu toggles),
/// log.csv (every chord you land), scripts/.
final class Store {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/chordata")
    var configURL: URL { dir.appendingPathComponent("config.json") }
    var stateURL: URL { dir.appendingPathComponent("state.json") }
    var logURL: URL { dir.appendingPathComponent("log.csv") }

    private(set) var config = Config.defaults
    private(set) var configError: String?
    private(set) var schedule = Config.defaults.makeSchedule()
    var state = AppState() { didSet { saveState() } }
    private var configMTime: Date?

    func bootstrap() {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: configURL.path) {
            // The weekly key schedule starts the day you install.
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            let text = Config.defaultText.replacingOccurrences(of: Config.startDatePlaceholder, with: f.string(from: Date()))
            try? text.write(to: configURL, atomically: true, encoding: .utf8)
        }
        let daily = dir.appendingPathComponent("scripts/daily-note.sh")
        if !fm.fileExists(atPath: daily.path) {
            try? Self.dailyNoteScript.write(to: daily, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: daily.path)
        }
        if !fm.fileExists(atPath: logURL.path) {
            try? "time,key,chord,degree,inversion,ms,wrong_notes,action\n".write(to: logURL, atomically: true, encoding: .utf8)
        }
        if let data = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(AppState.self, from: data) {
            state = s
        }
        loadConfig()
    }

    /// Returns true when the file changed on disk (whether or not it parsed).
    @discardableResult
    func loadConfig() -> Bool {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: configURL.path))?[.modificationDate] as? Date
        guard mtime != configMTime else { return false }
        configMTime = mtime
        do {
            config = try Config.decode(Data(contentsOf: configURL))
            schedule = config.makeSchedule()
            configError = nil
        } catch let DecodingError.keyNotFound(key, _) {
            configError = "missing \"\(key.stringValue)\""
        } catch let DecodingError.dataCorrupted(ctx) {
            configError = (ctx.underlyingError as NSError?)?.userInfo["NSDebugDescription"] as? String ?? "invalid JSON"
        } catch {
            configError = "\(error)"
        }
        return true
    }

    private func saveState() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(state).write(to: stateURL)
    }

    func currentKey(_ date: Date = Date()) -> Key {
        if let locked = state.lockedKey, let k = Key(name: locked) { return k }
        return schedule.position(on: date).key
    }

    func log(_ fields: [String]) {
        let line = fields.map { f in
            f.contains(",") || f.contains("\"") ? "\"" + f.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : f
        }.joined(separator: ",") + "\n"
        guard let h = try? FileHandle(forWritingTo: logURL) else { return }
        h.seekToEndOfFile()
        h.write(Data(line.utf8))
        try? h.close()
    }

    static let dailyNoteScript = #"""
#!/bin/bash
# Opens today's daily note using Obsidian's built-in obsidian://daily link
# (creates it with your Daily notes settings if it doesn't exist yet).
# Leave VAULT empty to use the vault Obsidian last had open, or set it to your
# vault's name, e.g. VAULT="My Vault".
VAULT=""

if [ -n "$VAULT" ]; then
  ENCODED=$(osascript -l JavaScript \
    -e 'function run(argv) { return encodeURIComponent(argv[0]).replace(/'"'"'/g, "%27") }' "$VAULT")
  open "obsidian://daily?vault=$ENCODED"
else
  open "obsidian://daily"
fi
"""#
}

enum Shell {
    static func run(_ command: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", command]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { NSLog("Chordata: failed to run \(command): \(error)") }
    }
}
