import Foundation

// Pure logic, no AppKit — shared by the GUI, the hook writer, and the tests.
enum Logic {
    static func normalize(_ s: String) -> String {
        switch s.lowercased() {
        case "yellow", "working": return "yellow"
        case "red", "waiting": return "red"
        default: return "green"
        }
    }

    /// A Notification fired by the idle-input timeout ("Claude is waiting for
    /// your input") just nudges you back to an already-finished session — it's
    /// not a real block. A permission prompt ("needs your permission…") is.
    /// Match the idle phrase narrowly; anything we don't recognize stays a block
    /// so we never hide a genuine permission request.
    static func isIdleNotification(_ message: String?) -> Bool {
        let m = (message ?? "").lowercased()
        return m.contains("waiting for your input") || m.contains("waiting for input")
    }

    /// Map a hook's requested color to the effective state. An idle Notification
    /// resolves to green (ready) rather than red, so the light doesn't stick on
    /// red when nothing actually needs you.
    static func effectiveColor(requested: String, event: String, message: String?) -> String {
        if requested == "red", event == "Notification", isIdleNotification(message) {
            return "green"
        }
        return requested
    }

    // Aggregate across sessions: most urgent wins.
    static func aggregate(_ states: [String]) -> String {
        if states.contains("red") { return "red" }
        if states.contains("yellow") { return "yellow" }
        return "green"
    }

    static func abbreviate(_ path: String, home: String) -> String {
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    static func truncate(_ s: String, _ n: Int) -> String {
        s.count > n ? String(s.prefix(n)) + "…" : s
    }

    static func base(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }

    /// Human description of what a session is doing, derived from the hook event.
    static func context(event: String, tool: String, toolInput: [String: Any],
                        prompt: String?, message: String?) -> String {
        switch event {
        case "UserPromptSubmit":
            return "Prompt: " + truncate(prompt ?? "", 48)
        case "SessionStart":
            return "Session started"
        case "Notification":
            return truncate(message ?? "Waiting for your input", 60)
        case "Stop":
            return "Ready for next prompt"
        case "PreToolUse", "PostToolUse":
            let pre = event == "PreToolUse"
            switch tool {
            case "Bash":
                let cmd = toolInput["command"] as? String ?? ""
                return (pre ? "Running: " : "Ran: ") + truncate(cmd, 48)
            case "Edit", "Write", "MultiEdit", "NotebookEdit":
                let f = (toolInput["file_path"] as? String) ?? (toolInput["notebook_path"] as? String) ?? "file"
                return (pre ? "Editing " : "Edited ") + base(f)
            case "Read":
                let f = toolInput["file_path"] as? String ?? "file"
                return (pre ? "Reading " : "Read ") + base(f)
            case "Grep", "Glob":
                return pre ? "Searching files" : "Searched files"
            default:
                if tool.hasPrefix("mcp__") {
                    let name = tool.replacingOccurrences(of: "mcp__", with: "")
                                   .replacingOccurrences(of: "__", with: ".")
                    return (pre ? "Calling " : "Called ") + name
                }
                return (pre ? "Using " : "Used ") + (tool.isEmpty ? "tool" : tool)
            }
        default:
            return ""
        }
    }
}
