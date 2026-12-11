import AppKit
import os

/// Optional diagnostic log for support requests. Off by default; when on, events go to the
/// unified log and to a small in-memory buffer that Settings can copy to the clipboard.
/// It records app names, window counts and pointer positions, never window titles or contents.
enum Diagnostics {
    private static let logger = Logger(subsystem: "local.dockpreview.DockPreview", category: "preview")
    private static let lock = NSLock()
    private static var lines: [String] = []
    private static let limit = 500
    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// The message is only built when logging is enabled.
    static func log(_ message: @autoclosure () -> String) {
        guard Settings.diagnostics else { return }
        let text = message()
        logger.notice("\(text, privacy: .public)")
        lock.lock()
        defer { lock.unlock() }
        lines.append("\(stamp.string(from: Date())) \(text)")
        if lines.count > limit { lines.removeFirst(lines.count - limit) }
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        lines.removeAll()
    }

    /// Everything a support request needs: versions, permissions, screens and the recent events.
    static func report() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let dock = UserDefaults(suiteName: "com.apple.dock")
        var header = [
            "DockPreview \(version) (\(build))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Accessibility: \(AXIsProcessTrusted() ? "granted" : "missing"), Screen Recording: \(CGPreflightScreenCaptureAccess() ? "granted" : "missing")",
            "Dock: \(dock?.string(forKey: "orientation") ?? "bottom"), autohide \(dock?.bool(forKey: "autohide") ?? false), magnification \(dock?.bool(forKey: "magnification") ?? false)",
            "Settings: delay \(Settings.hoverDelay), thumb \(Int(Settings.maxThumb.width)), rows \(Settings.maxRows), peek \(Settings.peekOnHover), drag \(Settings.dragAndDrop), live \(Settings.liveThumbnails)",
        ]
        for (index, screen) in NSScreen.screens.enumerated() {
            let f = screen.frame
            header.append("Screen \(index): \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) @\(screen.backingScaleFactor)x")
        }
        lock.lock()
        let events = lines
        lock.unlock()
        return (header + ["", events.isEmpty ? "(no events recorded)" : events.joined(separator: "\n")]).joined(separator: "\n")
    }
}
