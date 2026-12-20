import AppKit

/// cacheDisplay omits some layers. Only target the current test process's own
/// synthetic fixture windows, only on a disposable GitHub-hosted runner.
/// No display capture and no changes to macOS privacy settings.
@MainActor
func captureTestWindow(_ window: NSWindow, name: String) throws {
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true",
          ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
          window.windowNumber > 0, window.isVisible, window.contentView != nil,
          ["rules", "rules-dark", "panel", "panel-conflict", "panel-private", "preferences-dark",
           "preferences", "export", "editor", "journal", "compact", "rules-solid",
           "live", "live-conflict", "live-editor", "audit", "audit-conflict", "restore",
           "guard-reminder", "guard-masked", "guard-auto", "guard-bound", "guard-check",
           "guard-failed", "no-match"].contains(name) else { return }
    let dir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Artifacts/Views")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("window-" + name + ".png")
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
    try capture.run()
    capture.waitUntilExit()
    print("Synthetic test window \(name) compositor status \(capture.terminationStatus)")
}
