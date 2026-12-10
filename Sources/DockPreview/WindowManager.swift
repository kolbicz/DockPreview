import AppKit
import ApplicationServices
import ScreenCaptureKit

struct WindowInfo {
    let id: CGWindowID
    let pid: pid_t
    let title: String
    let size: CGSize
    let frame: CGRect         // CoreGraphics coordinates (origin top-left of the primary display)
    let scWindow: SCWindow
    let ax: AXUIElement?      // nil for windows on other Spaces
    let minimized: Bool
}

enum WindowManager {
    /// All real windows of the application at `url`, front to back, including
    /// minimized windows and windows on other Spaces.
    static func windows(for item: DockItem) async -> [WindowInfo] {
        let bundleID = Bundle(url: item.url)?.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL == item.url || (bundleID != nil && $0.bundleIdentifier == bundleID)
        }
        guard !apps.isEmpty else { return [] }
        let pids = Set(apps.map(\.processIdentifier))

        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else {
            return []
        }

        // Accessibility view of the same windows: tells us which are real
        // (standard windows / dialogs), which are minimized, and lets us raise/close them.
        var axByID: [CGWindowID: (element: AXUIElement, minimized: Bool, title: String?)] = [:]
        var axUnavailable = Set<pid_t>()
        for pid in pids {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, 1.0)
            guard let axWindows: [AXUIElement] = axValue(appElement, kAXWindowsAttribute) else {
                // The app did not answer (busy or slow). Fall back to the window server's view below.
                axUnavailable.insert(pid)
                continue
            }
            for window in axWindows {
                let subrole: String? = axValue(window, kAXSubroleAttribute)
                guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
                var wid: CGWindowID = 0
                guard _AXUIElementGetWindow(window, &wid) == .success, wid != 0 else { continue }
                let minimized: Bool = axValue(window, kAXMinimizedAttribute) ?? false
                axByID[wid] = (window, minimized, axValue(window, kAXTitleAttribute))
            }
        }

        var result: [WindowInfo] = []
        for window in content.windows {
            guard let owner = window.owningApplication, pids.contains(owner.processID),
                  window.windowLayer == 0,
                  window.frame.width >= 100, window.frame.height >= 60
            else { continue }
            let ax = axByID[window.windowID]
            let scTitle = window.title ?? ""
            // Windows unknown to accessibility are either on another Space (keep,
            // if they look like real windows) or helper surfaces (skip).
            if ax == nil {
                if scTitle.isEmpty { continue }
                // Without an accessibility answer, titled on-screen windows are the best guess.
                if window.isOnScreen && !axUnavailable.contains(owner.processID) { continue }
            }
            // Windows the app has ordered out are on no Space at all. Minimized windows
            // and windows of a hidden app are legitimately off every Space, so keep those.
            let appHidden = NSRunningApplication(processIdentifier: owner.processID)?.isHidden ?? false
            if !window.isOnScreen, !(ax?.minimized ?? false), !appHidden,
               !windowIsOnSomeSpace(window.windowID) { continue }
            let title = [scTitle, ax?.title ?? "", item.name].first { !$0.isEmpty } ?? ""
            result.append(WindowInfo(id: window.windowID, pid: owner.processID, title: title,
                                     size: window.frame.size, frame: window.frame, scWindow: window,
                                     ax: ax?.element, minimized: ax?.minimized ?? false))
        }
        return result
    }

    static func capture(_ window: WindowInfo, maxPoints: CGSize) async -> NSImage? {
        let scale = min(maxPoints.width / window.size.width, maxPoints.height / window.size.height, 1) * 2
        let config = SCStreamConfiguration()
        config.width = max(1, Int(window.size.width * scale))
        config.height = max(1, Int(window.size.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else {
            return nil
        }
        return NSImage(cgImage: image, size: NSSize(width: image.width / 2, height: image.height / 2))
    }

    static func focus(_ window: WindowInfo) {
        NSRunningApplication(processIdentifier: window.pid)?.unhide()
        if let ax = window.ax, window.minimized {
            AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        var psn = ProcessSerialNumber()
        GetProcessForPID(window.pid, &psn)
        _SLPSSetFrontProcessWithOptions(&psn, window.id, 0x200)
        makeKeyWindow(&psn, window.id)
        if let ax = window.ax {
            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
        }
    }

    static func close(_ window: WindowInfo) {
        guard let ax = window.ax,
              let button: AXUIElement = axValue(ax, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
    }
}
