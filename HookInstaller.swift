import Foundation

// Installs/removes the traffic-light hooks in ~/.claude/settings.json, pointing
// them at this app's own bundled binary. Idempotent: only writes on change, and
// only ever touches hook entries it recognizes as its own.
enum HookInstaller {
    // event -> (state color, tool matcher)
    static let spec: [(event: String, color: String, matcher: String?)] = [
        ("SessionStart", "green", nil),
        ("UserPromptSubmit", "yellow", nil),
        ("PreToolUse", "yellow", "*"),
        ("PostToolUse", "yellow", "*"),
        ("Notification", "red", nil),
        ("Stop", "green", nil),
        ("SessionEnd", "end", nil),
    ]

    static func currentBinary() -> String {
        Bundle.main.executablePath ?? CommandLine.arguments[0]
    }

    static func command(binary: String, color: String) -> String {
        "\"\(binary)\" hook \(color)"
    }

    // We tag our hooks by the marker "trafficlight" appearing in the command —
    // matches both the bundled binary path and any older set-state.sh install.
    static func isOurs(_ entry: [String: Any]) -> Bool {
        guard let inner = entry["hooks"] as? [[String: Any]] else { return false }
        return inner.contains { ($0["command"] as? String ?? "").lowercased().contains("trafficlight") }
    }

    static func loadSettings() -> [String: Any] {
        guard let data = try? Data(contentsOf: Paths.settings),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }

    /// True when settings already contain exactly our current hooks (no write needed).
    static func isCurrent() -> Bool {
        let bin = currentBinary()
        let hooks = loadSettings()["hooks"] as? [String: Any] ?? [:]
        for s in spec {
            let arr = hooks[s.event] as? [[String: Any]] ?? []
            let ours = arr.filter { isOurs($0) }
            guard ours.count == 1 else { return false }
            let cmds = (ours[0]["hooks"] as? [[String: Any]])?.compactMap { $0["command"] as? String } ?? []
            if cmds != [command(binary: bin, color: s.color)] { return false }
        }
        return true
    }

    @discardableResult
    static func install() -> Bool {
        let bin = currentBinary()
        var settings = loadSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for s in spec {
            var arr = (hooks[s.event] as? [[String: Any]]) ?? []
            arr.removeAll { isOurs($0) }   // drop stale/duplicate copies of ours
            var entry: [String: Any] = ["hooks": [[
                "type": "command",
                "command": command(binary: bin, color: s.color),
                "async": true,   // never block the Claude session on status updates
            ]]]
            if let m = s.matcher { entry["matcher"] = m }
            arr.append(entry)
            hooks[s.event] = arr
        }
        settings["hooks"] = hooks
        return write(settings)
    }

    @discardableResult
    static func uninstall() -> Bool {
        var settings = loadSettings()
        guard var hooks = settings["hooks"] as? [String: Any] else { return true }
        for s in spec {
            guard var arr = hooks[s.event] as? [[String: Any]] else { continue }
            arr.removeAll { isOurs($0) }
            if arr.isEmpty { hooks.removeValue(forKey: s.event) } else { hooks[s.event] = arr }
        }
        if hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = hooks }
        return write(settings)
    }

    private static func write(_ settings: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(
            withJSONObject: settings, options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }
        do {
            try FileManager.default.createDirectory(
                at: Paths.settings.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: Paths.settings, options: .atomic)
            return true
        } catch { return false }
    }
}
