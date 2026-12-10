import AppKit
import ApplicationServices

enum DockEdge { case bottom, left, right }

struct DockItem {
    let url: URL          // bundle URL of the application
    let name: String
    let frame: CGRect     // icon frame in Cocoa screen coordinates (origin bottom-left)
    let edge: DockEdge
}

/// Watches the Dock through the Accessibility API and reports which
/// application icon the mouse is currently over.
final class DockObserver {
    var onChange: ((DockItem?) -> Void)?

    private var observer: AXObserver?
    private var list: AXUIElement?
    private var dockElement: AXUIElement?
    private var launchToken: NSObjectProtocol?

    func start() {
        attach()
        // The Dock gets a new process when it is restarted (e.g. `killall Dock`).
        launchToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.dock" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.attach() }
        }
    }

    private func attach() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        list = nil
        dockElement = nil

        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        guard let children: [AXUIElement] = axValue(dockElement, kAXChildrenAttribute),
              let list = children.first(where: { (axValue($0, kAXRoleAttribute) as String?) == kAXListRole })
        else { return }

        var newObserver: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let me = Unmanaged<DockObserver>.fromOpaque(refcon).takeUnretainedValue()
            me.onChange?(me.currentItem())
        }
        guard AXObserverCreate(dock.processIdentifier, callback, &newObserver) == .success, let newObserver else { return }
        AXObserverAddNotification(newObserver, list, kAXSelectedChildrenChangedNotification as CFString,
                                  Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .defaultMode)
        self.observer = newObserver
        self.list = list
        self.dockElement = dockElement
    }

    /// The application icon the Dock last reported as hovered, if any.
    func currentItem() -> DockItem? {
        guard let list,
              let selected: [AXUIElement] = axValue(list, kAXSelectedChildrenAttribute),
              let element = selected.first else { return nil }
        return makeItem(element)
    }

    /// The application icon at a screen point (Cocoa coordinates). Unlike `currentItem`
    /// this also works during a drag, when the Dock does not report hovering.
    func item(at point: CGPoint) -> DockItem? {
        guard let dockElement, let primary = NSScreen.screens.first else { return nil }
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(dockElement, Float(point.x), Float(primary.frame.height - point.y),
                                               &element) == .success, let element else { return nil }
        return makeItem(element)
    }

    private func makeItem(_ element: AXUIElement) -> DockItem? {
        guard let list,
              (axValue(element, kAXSubroleAttribute) as String?) == "AXApplicationDockItem",
              let url: URL = axValue(element, kAXURLAttribute),
              let axRect = axFrame(element),
              let primary = NSScreen.screens.first
        else { return nil }

        let frame = CGRect(x: axRect.minX, y: primary.frame.height - axRect.maxY,
                           width: axRect.width, height: axRect.height)
        let orientation: String? = axValue(list, kAXOrientationAttribute)
        var edge = DockEdge.bottom
        if orientation == kAXVerticalOrientationValue {
            let screen = NSScreen.screens.first { $0.frame.intersects(frame) } ?? primary
            edge = frame.midX < screen.frame.midX ? .left : .right
        }
        let name: String = axValue(element, kAXTitleAttribute) ?? url.deletingPathExtension().lastPathComponent
        return DockItem(url: url.standardizedFileURL, name: name, frame: frame, edge: edge)
    }
}
