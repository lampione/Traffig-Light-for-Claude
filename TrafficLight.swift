import Cocoa
import ServiceManagement

let staleInterval: TimeInterval = 12 * 60 * 60  // prune sessions untouched for 12h

struct Session {
    let id: String
    let state: String
    let cwd: String
    let context: String
    let term: String
    let tty: String
    let iterm: String
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var statusItem: NSStatusItem!
    var menu: NSMenu!
    var watchSource: DispatchSourceFileSystemObject?
    var watchFD: CInt = -1
    var fallbackTimer: Timer?
    var lastAggregate = ""
    var initialized = false
    var soundEnabled = true
    var blinkEnabled = true
    var currentSessions: [Session] = []

    let sounds = ["green": "Glass", "yellow": "Tink", "red": "Sosumi"]

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance: if another copy is already running, bow out.
        let me = NSRunningApplication.current
        let dupes = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == me.bundleIdentifier && $0.processIdentifier != me.processIdentifier
        }
        if !dupes.isEmpty { NSApp.terminate(nil); return }

        // The hooks point at this app's path, so it must live in a stable
        // location. If launched from a DMG / Downloads / a translocated path,
        // offer to move it to /Applications and relaunch from there.
        if relocateToApplicationsIfNeeded() { return }

        soundEnabled = UserDefaults.standard.object(forKey: "soundEnabled") as? Bool ?? true
        blinkEnabled = UserDefaults.standard.object(forKey: "blinkEnabled") as? Bool ?? true
        Paths.ensureSessionsDir()

        // Only manage hooks if Claude Code is installed; otherwise show a
        // one-time friendly notice and leave ~/.claude untouched.
        if verifyClaudeOrNotify(), !HookInstaller.isCurrent() {
            HookInstaller.install()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        startWatching()
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()   // safety net + stale pruning
        }
        refresh()
    }

    // MARK: - Claude Code detection

    /// True if Claude Code looks installed. If not, shows a one-time notice and
    /// returns false so we skip hook management.
    func verifyClaudeOrNotify() -> Bool {
        if FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude") { return true }

        if !UserDefaults.standard.bool(forKey: "claudeNoticeShown") {
            UserDefaults.standard.set(true, forKey: "claudeNoticeShown")
            let panel = NSAlert()
            panel.messageText = "Claude Code not found"
            panel.informativeText = "Traffic Light shows the status of your Claude Code sessions, but it looks like Claude Code isn’t installed yet.\n\nInstall Claude Code, then quit and reopen Traffic Light to finish setup."
            panel.addButton(withTitle: "Get Claude Code")
            panel.addButton(withTitle: "Continue")
            NSApp.activate(ignoringOtherApps: true)
            if panel.runModal() == .alertFirstButtonReturn,
               let url = URL(string: "https://claude.com/claude-code") {
                NSWorkspace.shared.open(url)
            }
        }
        return false
    }

    // MARK: - Relocation

    /// Returns true if a move was started (and the app is quitting to relaunch).
    func relocateToApplicationsIfNeeded() -> Bool {
        let path = Bundle.main.bundlePath
        // Already in a stable Applications folder → nothing to do.
        if path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/") {
            return false
        }

        let panel = NSAlert()
        panel.messageText = "Move Traffic Light to Applications?"
        panel.informativeText = "Traffic Light works best from your Applications folder. Running it from a disk image or your Downloads folder can stop its Claude Code hooks from working once it moves or the disk image is ejected."
        panel.addButton(withTitle: "Move to Applications")
        panel.addButton(withTitle: "Don’t Move")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .alertFirstButtonReturn else { return false }

        let fm = FileManager.default
        let dest = "/Applications/Traffic Light.app"
        do {
            if fm.fileExists(atPath: dest) { try fm.removeItem(atPath: dest) }
            try fm.copyItem(atPath: path, toPath: dest)
        } catch {
            alert("Couldn’t move automatically",
                  "Please drag Traffic Light into your Applications folder manually, then open it from there.")
            return false
        }

        // Relaunch the copy in /Applications once this (soon-dead) instance exits,
        // so the single-instance guard doesn't reject the new one.
        let pid = ProcessInfo.processInfo.processIdentifier
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; open \"\(dest)\""]
        try? task.run()
        NSApp.terminate(nil)
        return true
    }

    // Event-driven refresh: the sessions dir changes (atomic renames) wake us.
    func startWatching() {
        watchFD = open(Paths.sessions.path, O_EVTONLY)
        guard watchFD >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: watchFD,
            eventMask: [.write, .delete, .rename, .attrib, .extend],
            queue: .main)
        src.setEventHandler { [weak self] in self?.refresh() }
        src.setCancelHandler { [weak self] in if let fd = self?.watchFD, fd >= 0 { close(fd) } }
        watchSource = src
        src.resume()
    }

    // MARK: - State

    func emoji(for state: String) -> String {
        switch state {
        case "yellow": return "🟡"
        case "red": return "🔴"
        default: return "🟢"
        }
    }

    func loadSessions() -> [Session] {
        let fm = FileManager.default
        let dir = Paths.sessions.path
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var result: [Session] = []
        let now = Date()
        for name in names {
            if name.hasPrefix(".") { continue }
            let path = (dir as NSString).appendingPathComponent(name)
            if let attrs = try? fm.attributesOfItem(atPath: path),
               let mtime = attrs[.modificationDate] as? Date,
               now.timeIntervalSince(mtime) > staleInterval {
                try? fm.removeItem(atPath: path); continue
            }
            guard let data = fm.contents(atPath: path),
                  let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let pid = o["pid"] as? Int, pid > 1, !isAlive(pid_t(pid)) {
                try? fm.removeItem(atPath: path); continue   // session crashed
            }
            result.append(Session(
                id: name,
                state: Logic.normalize(o["state"] as? String ?? "green"),
                cwd: o["cwd"] as? String ?? "",
                context: o["context"] as? String ?? "",
                term: o["term"] as? String ?? "",
                tty: o["tty"] as? String ?? "",
                iterm: o["iterm"] as? String ?? ""))
        }
        return result
    }

    func refresh() {
        currentSessions = loadSessions()
        let agg = Logic.aggregate(currentSessions.map { $0.state })

        var title = emoji(for: agg)
        if currentSessions.count > 1 { title += " \(currentSessions.count)" }
        statusItem.button?.title = title

        // Blink the indicator while a session is waiting for input (red), so it
        // pulls the eye even when buried in a crowded menu bar.
        if blinkEnabled && agg == "red" { startBlinking() } else { stopBlinking() }

        if agg != lastAggregate {
            if initialized && soundEnabled, let name = sounds[agg] {
                NSSound(named: NSSound.Name(name))?.play()
            }
            lastAggregate = agg
            initialized = true
        }
    }

    // MARK: - Blink

    /// Pulse the status item's opacity to grab attention. Driven by Core
    /// Animation so it costs no timer and pauses automatically when offscreen.
    func startBlinking() {
        guard let button = statusItem.button else { return }
        button.wantsLayer = true
        if button.layer?.animation(forKey: "blink") != nil { return }   // already pulsing
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.2
        pulse.duration = 1.4
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        button.layer?.add(pulse, forKey: "blink")
    }

    func stopBlinking() {
        guard let layer = statusItem.button?.layer else { return }
        if layer.animation(forKey: "blink") != nil {
            layer.removeAnimation(forKey: "blink")
        }
    }

    // MARK: - Menu

    func row(emoji: String, folder: String, context: String) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 2; para.paragraphSpacing = 2
        let result = NSMutableAttributedString(
            string: "\(emoji)  \(folder)",
            attributes: [.font: NSFont.menuFont(ofSize: 0),
                         .foregroundColor: NSColor.labelColor, .paragraphStyle: para])
        if !context.isEmpty {
            result.append(NSAttributedString(
                string: "\n        \(context)",
                attributes: [.font: NSFont.systemFont(ofSize: 11),
                             .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: para]))
        }
        return result
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if currentSessions.isEmpty {
            menu.addItem(NSMenuItem(title: "No active Claude sessions", action: nil, keyEquivalent: ""))
        } else {
            let rank = ["red": 0, "yellow": 1, "green": 2]
            for s in currentSessions.sorted(by: { (rank[$0.state] ?? 3) < (rank[$1.state] ?? 3) }) {
                let folder = s.cwd.isEmpty ? "session \(s.id.prefix(8))" : Logic.abbreviate(s.cwd, home: NSHomeDirectory())
                let item = NSMenuItem()
                item.attributedTitle = row(emoji: emoji(for: s.state), folder: folder, context: s.context)
                let sub = NSMenu()
                if !s.term.isEmpty {
                    let focus = NSMenuItem(title: "Focus Terminal", action: #selector(focusTerminal(_:)), keyEquivalent: "")
                    focus.target = self; focus.representedObject = s; sub.addItem(focus)
                }
                if !s.cwd.isEmpty {
                    let reveal = NSMenuItem(title: "Reveal in Finder", action: #selector(revealInFinder(_:)), keyEquivalent: "")
                    reveal.target = self; reveal.representedObject = s; sub.addItem(reveal)
                }
                if sub.numberOfItems > 0 { item.submenu = sub }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        addToggle(menu, "Sound", #selector(toggleSound(_:)), on: soundEnabled)
        addToggle(menu, "Blink When Input Needed", #selector(toggleBlink(_:)), on: blinkEnabled)
        if #available(macOS 13.0, *) {
            addToggle(menu, "Start at Login", #selector(toggleLogin(_:)), on: SMAppService.mainApp.status == .enabled)
        }

        menu.addItem(.separator())
        addItem(menu, "Reinstall Claude Hooks", #selector(reinstallHooks))
        addItem(menu, "Remove Claude Hooks", #selector(removeHooks))

        menu.addItem(.separator())
        addItem(menu, "About Traffic Light", #selector(showAbout))
        addItem(menu, "Quit Traffic Light", #selector(quit), key: "q")
    }

    @discardableResult
    func addItem(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self; menu.addItem(item); return item
    }
    func addToggle(_ menu: NSMenu, _ title: String, _ action: Selector, on: Bool) {
        addItem(menu, title, action).state = on ? .on : .off
    }

    // MARK: - Actions

    @objc func toggleSound(_ sender: NSMenuItem) {
        soundEnabled.toggle()
        UserDefaults.standard.set(soundEnabled, forKey: "soundEnabled")
        sender.state = soundEnabled ? .on : .off
    }

    @objc func toggleBlink(_ sender: NSMenuItem) {
        blinkEnabled.toggle()
        UserDefaults.standard.set(blinkEnabled, forKey: "blinkEnabled")
        sender.state = blinkEnabled ? .on : .off
        refresh()   // start/stop the pulse to match the new setting
    }

    @available(macOS 13.0, *)
    @objc func toggleLogin(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            alert("Couldn’t update “Start at Login”", error.localizedDescription)
        }
        if SMAppService.mainApp.status == .requiresApproval {
            alert("Approval needed", "Enable Traffic Light under System Settings ▸ General ▸ Login Items.")
        }
        sender.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    @objc func reinstallHooks() {
        alert(HookInstaller.install() ? "Hooks installed" : "Failed to write settings",
              "Open a new Claude Code session for changes to take effect.")
    }
    @objc func removeHooks() {
        alert(HookInstaller.uninstall() ? "Hooks removed" : "Failed to write settings",
              "Existing sessions keep their hooks until they restart.")
    }

    @objc func revealInFinder(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? Session, !s.cwd.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: s.cwd))
    }

    @objc func focusTerminal(_ sender: NSMenuItem) {
        guard let s = sender.representedObject as? Session else { return }
        let source = terminalFocusScript(for: s)
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&err)
        }
    }

    func appName(for term: String) -> String {
        switch term {
        case "Apple_Terminal": return "Terminal"
        case "iTerm.app":      return "iTerm"
        case "vscode":         return "Visual Studio Code"
        case "ghostty":        return "Ghostty"
        case "WezTerm":        return "WezTerm"
        case "Hyper":          return "Hyper"
        case "Tabby":          return "Tabby"
        case "rio":            return "Rio"
        default:               return term.isEmpty ? "Terminal" : term
        }
    }

    func terminalFocusScript(for s: Session) -> String {
        let ttyOK = s.tty.range(of: "^/dev/tty[a-z0-9]+$", options: .regularExpression) != nil
        let uuidOK = s.iterm.range(of: "^[0-9A-Fa-f-]{8,}$", options: .regularExpression) != nil
        if s.term == "Apple_Terminal" && ttyOK {
            return """
            tell application "Terminal"
                activate
                repeat with w in windows
                    repeat with t in tabs of w
                        try
                            if (tty of t) is "\(s.tty)" then
                                set selected of t to true
                                set frontmost of w to true
                                return
                            end if
                        end try
                    end repeat
                end repeat
            end tell
            """
        }
        if s.term == "iTerm.app" && uuidOK {
            return """
            tell application "iTerm"
                activate
                repeat with w in windows
                    repeat with tb in tabs of w
                        repeat with ss in sessions of tb
                            if (id of ss) is "\(s.iterm)" then
                                select w
                                tell tb to select
                                select ss
                                return
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            """
        }
        return "tell application \"\(appName(for: s.term))\" to activate"
    }

    @objc func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let center = NSMutableParagraphStyle(); center.alignment = .center
        let credits = NSMutableAttributedString(
            string: "Shows Claude Code session status in your menu bar.\n🟢 ready   🟡 working   🔴 waiting for input\n\n© 2026 Matteo Miceli — squaredem.com",
            attributes: [.font: NSFont.systemFont(ofSize: 11),
                         .foregroundColor: NSColor.labelColor, .paragraphStyle: center])
        credits.addAttribute(.link, value: "https://squaredem.com",
                              range: (credits.string as NSString).range(of: "squaredem.com"))
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Traffic Light",
            .credits: credits,
        ])
    }

    @objc func quit() { NSApplication.shared.terminate(nil) }

    func alert(_ title: String, _ info: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert(); a.messageText = title; a.informativeText = info; a.runModal()
    }
}
