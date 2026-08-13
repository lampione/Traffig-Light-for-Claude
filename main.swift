import Cocoa

// The same binary acts as the menu-bar app and as the hook writer:
//   TrafficLight                 -> run the menu bar app
//   TrafficLight hook <color>    -> write this session's state (called by hooks)
//   TrafficLight install-hooks   -> (re)install hooks into ~/.claude/settings.json
//   TrafficLight uninstall-hooks -> remove them
func appVersion() -> String {
    (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "dev"
}

let args = CommandLine.arguments
if args.count >= 2, ["--version", "-v", "version"].contains(args[1]) {
    print(appVersion()); exit(0)
}
if args.count >= 3, args[1] == "hook" {
    runHook(color: args[2]); exit(0)
}
if args.count >= 2, args[1] == "install-hooks" {
    exit(HookInstaller.install() ? 0 : 1)
}
if args.count >= 2, args[1] == "uninstall-hooks" {
    exit(HookInstaller.uninstall() ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
