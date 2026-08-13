import Foundation

// File locations. Sessions live in Application Support (not a loose dir),
// dir is created 0700 so the prompt/command text we cache isn't world-readable.
enum Paths {
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrafficLight", isDirectory: true)
    }
    static var sessions: URL { support.appendingPathComponent("sessions", isDirectory: true) }
    static var settings: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json")
    }

    @discardableResult
    static func ensureSessionsDir() -> URL {
        let fm = FileManager.default
        try? fm.createDirectory(at: support, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        try? fm.createDirectory(at: sessions, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        return sessions
    }
}

func isAlive(_ pid: pid_t) -> Bool {
    if pid <= 1 { return true }
    if kill(pid, 0) == 0 { return true }
    return errno != ESRCH   // EPERM means it exists but we can't signal it
}

// Serialize the concurrent hook processes for one session. Hooks are async and
// each does variable-latency work (the ps scan in terminalInfo) before writing,
// so without this their writes can land out of order. The lock file is hidden
// (leading dot) so the GUI's session scan skips it.
private func withSessionLock(_ sid: String, _ body: () -> Void) {
    let lock = Paths.sessions.appendingPathComponent(".\(sid).lock")
    let fd = open(lock.path, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { body(); return }   // best effort: proceed unlocked
    flock(fd, LOCK_EX)
    defer { flock(fd, LOCK_UN); close(fd) }
    body()
}

private func runProcess(_ launch: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launch)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

// Find the terminal tab the session runs in: walk up the process tree from the
// hook's parent (Claude Code) to the controlling tty, and grab a long-lived
// owner pid (the claude/node process) for liveness checks.
private func terminalInfo() -> (tty: String, pid: Int) {
    let parent = getppid()

    var tree: [pid_t: (ppid: pid_t, comm: String)] = [:]
    for line in runProcess("/bin/ps", ["-axo", "pid=,ppid=,comm="]).split(separator: "\n") {
        let toks = line.split(whereSeparator: { $0 == " " }).map(String.init)
        guard toks.count >= 2, let pid = pid_t(toks[0]), let ppid = pid_t(toks[1]) else { continue }
        tree[pid] = (ppid, toks.count >= 3 ? toks[2...].joined(separator: " ") : "")
    }

    var chain: [pid_t] = []
    var cur = parent, hops = 0
    while cur > 1, hops < 16 {
        chain.append(cur)
        guard let ppid = tree[cur]?.ppid else { break }
        cur = ppid; hops += 1
    }

    func first(_ needle: String) -> pid_t? {
        chain.first { (tree[$0]?.comm ?? "").lowercased().contains(needle) }
    }
    let owner = first("claude") ?? first("node") ?? parent

    func ttyOf(_ pid: pid_t) -> String {
        let t = runProcess("/bin/ps", ["-o", "tty=", "-p", "\(pid)"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t == "??" || t == "?" { return "" }
        return t.hasPrefix("/dev/") ? t : "/dev/\(t)"
    }
    var tty = ttyOf(owner)
    if tty.isEmpty { for p in chain { tty = ttyOf(p); if !tty.isEmpty { break } } }

    return (tty, Int(owner))
}

// Entry point for `TrafficLight hook <color>` — invoked by Claude Code hooks.
func runHook(color: String) {
    // Stamp the event time now, before the slow ps work below — the spawn order
    // of async hooks matches event order, but their completion order does not.
    let eventTime = Date().timeIntervalSince1970
    let dir = Paths.ensureSessionsDir()
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    let sid = (obj["session_id"] as? String) ?? "unknown"
    let file = dir.appendingPathComponent(sid)

    if color == "end" {
        withSessionLock(sid) { try? FileManager.default.removeItem(at: file) }
        return
    }

    let event = obj["hook_event_name"] as? String ?? ""
    let message = obj["message"] as? String
    let context = Logic.context(
        event: event,
        tool: obj["tool_name"] as? String ?? "",
        toolInput: obj["tool_input"] as? [String: Any] ?? [:],
        prompt: (obj["prompt"] as? String) ?? (obj["user_prompt"] as? String),
        message: message
    )

    // An idle "still waiting for your input" Notification isn't a real block —
    // the session has already finished its turn — so resolve it to ready, not red.
    let state = Logic.effectiveColor(requested: color, event: event, message: message)

    let env = ProcessInfo.processInfo.environment
    let itermRaw = env["ITERM_SESSION_ID"] ?? ""
    let iterm = itermRaw.contains(":") ? String(itermRaw.split(separator: ":").last ?? "") : itermRaw
    let (tty, ownerPid) = terminalInfo()

    let out: [String: Any] = [
        "state": state,
        "cwd": obj["cwd"] as? String ?? "",
        "context": context,
        "term": env["TERM_PROGRAM"] ?? "",
        "tty": tty,
        "iterm": iterm,
        "pid": ownerPid,
        "ts": eventTime,
    ]

    // Let the latest *event* win, not the latest writer. Under the lock, skip
    // the write if a newer event already recorded this session — otherwise a
    // late "red" (Notification) can clobber a newer "green"/"yellow" and the
    // light sticks on red with nothing actually waiting.
    withSessionLock(sid) {
        if let existing = FileManager.default.contents(atPath: file.path),
           let eo = try? JSONSerialization.jsonObject(with: existing) as? [String: Any],
           let prev = eo["ts"] as? Double, prev > eventTime {
            return
        }
        if let json = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .withoutEscapingSlashes]) {
            try? json.write(to: file, options: .atomic)   // atomic: temp file + rename
        }
    }
}
