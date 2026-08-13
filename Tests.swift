import Foundation

// Lightweight test runner for the pure logic. Compile with Logic.swift:
//   swiftc Logic.swift Tests.swift -o build/tests && ./build/tests

var failures = 0
func check(_ cond: Bool, _ name: String) {
    print(cond ? "  ok   \(name)" : "  FAIL \(name)")
    if !cond { failures += 1 }
}
func eq(_ a: String, _ b: String, _ name: String) {
    check(a == b, "\(name)  (got “\(a)”, want “\(b)”)")
}

@main
struct TestMain {
    static func main() {
        // normalize
        eq(Logic.normalize("working"), "yellow", "normalize working")
        eq(Logic.normalize("WAITING"), "red", "normalize waiting")
        eq(Logic.normalize("green"), "green", "normalize green")
        eq(Logic.normalize("nonsense"), "green", "normalize fallback")

        // aggregate
        eq(Logic.aggregate([]), "green", "aggregate empty")
        eq(Logic.aggregate(["green", "green"]), "green", "aggregate all green")
        eq(Logic.aggregate(["green", "yellow"]), "yellow", "aggregate yellow wins green")
        eq(Logic.aggregate(["yellow", "red", "green"]), "red", "aggregate red wins all")

        // effectiveColor — idle notifications resolve to green, real blocks stay red
        eq(Logic.effectiveColor(requested: "red", event: "Notification", message: "Claude is waiting for your input"),
           "green", "effective idle notification -> green")
        eq(Logic.effectiveColor(requested: "red", event: "Notification", message: "Claude needs your permission to use Bash"),
           "red", "effective permission notification stays red")
        eq(Logic.effectiveColor(requested: "red", event: "Notification", message: nil),
           "red", "effective unknown notification stays red")
        eq(Logic.effectiveColor(requested: "yellow", event: "PreToolUse", message: nil),
           "yellow", "effective non-notification untouched")

        // abbreviate
        eq(Logic.abbreviate("/Users/me/x", home: "/Users/me"), "~/x", "abbreviate home")
        eq(Logic.abbreviate("/Users/me", home: "/Users/me"), "~", "abbreviate exact home")
        eq(Logic.abbreviate("/opt/x", home: "/Users/me"), "/opt/x", "abbreviate non-home")

        // context
        eq(Logic.context(event: "PreToolUse", tool: "Edit", toolInput: ["file_path": "/a/b/App.swift"], prompt: nil, message: nil),
           "Editing App.swift", "context edit")
        eq(Logic.context(event: "PostToolUse", tool: "Bash", toolInput: ["command": "ls -la"], prompt: nil, message: nil),
           "Ran: ls -la", "context bash post")
        eq(Logic.context(event: "PreToolUse", tool: "mcp__claude_ai_Atlassian__getJiraIssue", toolInput: [:], prompt: nil, message: nil),
           "Calling claude_ai_Atlassian.getJiraIssue", "context mcp")
        eq(Logic.context(event: "Notification", tool: "", toolInput: [:], prompt: nil, message: "Allow push?"),
           "Allow push?", "context notification")
        eq(Logic.context(event: "Stop", tool: "", toolInput: [:], prompt: nil, message: nil),
           "Ready for next prompt", "context stop")
        check(Logic.context(event: "UserPromptSubmit", tool: "", toolInput: [:],
                            prompt: String(repeating: "x", count: 100), message: nil).hasSuffix("…"),
              "context long prompt truncated")

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }
}
