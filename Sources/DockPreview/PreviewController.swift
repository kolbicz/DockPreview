import AppKit


private func r(_ f: CGRect) -> String { "(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)))" }

/// Ties Dock hover events to the preview panel. Everything here runs on the main thread.
final class PreviewController {
    private let dock = DockObserver()
    private let model = PreviewModel()
    private lazy var panel = PreviewPanel(model: model)
    private lazy var peek = PeekPanel()
    private var peekToken = 0
    private var showToken = 0        // changes whenever the popup's content changes or it hides

    // Drag and drop: the Dock reports no hovering while something is being dragged,
    // so during a drag the icon under the pointer is found by hit-testing instead.
    private var dragPasteboardCount = NSPasteboard(name: .drag).changeCount
    private var dragging = false
    private var dragItemURL: URL?
    private var lastDragCheck = Date.distantPast

    private var shown: DockItem?
    private var windows: [CGWindowID: WindowInfo] = [:]
    private var cache: [CGWindowID: NSImage] = [:]
    private var generation = 0
    private var pollTimer: Timer?
    private var outsideTicks = 0
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        model.onSelect = { [weak self] id in
            guard let self, let window = self.windows[id] else { return }
            self.hide("selected")
            WindowManager.focus(window)
        }
        model.onClose = { [weak self] id in self?.close(id) }
        model.onHover = { [weak self] id, inside in self?.thumbnailHover(id, inside) }
        // SwiftUI lays the previews out a moment after the model changes; follow its real size.
        model.onResize = { [weak self] size in
            guard let self, let shown = self.shown else { return }
            self.panel.place(next: shown, contentSize: size)
        }
        dock.onChange = { [weak self] item in self?.hoverChanged(item) }
        dock.start()
        // A click anywhere outside the panel (including on the Dock icon itself) dismisses it.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self else { return }
            self.dragPasteboardCount = NSPasteboard(name: .drag).changeCount
            guard self.panel.isVisible else { return }
            self.hide("click outside")
        }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in self?.mouseDragged() }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            guard let self else { return }
            self.dragging = false
            self.dragItemURL = nil
            self.model.dragging = false
        }
    }

    /// Whether the pointer is physically on `item`'s Dock icon right now.
    /// The Dock only reports which icon was hovered last: it sends nothing when the
    /// mouse leaves it, so its "selected" icon must always be checked against the pointer.
    private func mouseIsOn(_ item: DockItem) -> DockItem? {
        let mouse = NSEvent.mouseLocation
        if panel.isVisible && panel.frame.contains(mouse) { return nil }
        if dragging {
            let hit = dock.item(at: mouse)
            return hit?.url == item.url ? hit : nil
        }
        guard let live = dock.currentItem(), live.url == item.url else { return nil }
        // The Dock's own hover area is larger than the icon's reported frame: it includes
        // the gaps between icons and everything out to the screen edge. Be as generous.
        var area = live.frame.insetBy(dx: -14, dy: -14)
        switch live.edge {
        case .bottom: area = area.union(CGRect(x: area.minX, y: live.frame.minY - 40, width: area.width, height: 40))
        case .left:   area = area.union(CGRect(x: live.frame.minX - 40, y: area.minY, width: 40, height: area.height))
        case .right:  area = area.union(CGRect(x: live.frame.maxX, y: area.minY, width: 40, height: area.height))
        }
        return area.contains(mouse) ? live : nil
    }

    /// Called for every mouse-dragged event anywhere on screen.
    private func mouseDragged() {
        guard Settings.dragAndDrop else { return }
        if !dragging {
            // The drag pasteboard changes when a real drag session (files, text, images)
            // starts; moving a window or selecting text does not touch it.
            guard NSPasteboard(name: .drag).changeCount != dragPasteboardCount else { return }
            dragging = true
            model.dragging = true
        }
        guard Date().timeIntervalSince(lastDragCheck) > 0.06 else { return }
        lastDragCheck = Date()
        let item = dock.item(at: NSEvent.mouseLocation)
        guard item?.url != dragItemURL else { return }
        dragItemURL = item?.url
        hoverChanged(item)
    }

    private func hoverChanged(_ item: DockItem?) {
        guard let item else { return }   // leaving the Dock is handled by the poll timer
        if item.url == shown?.url {
            // Same icon again. Magnification makes the icon grow and shrink as the mouse
            // moves; the panel only ever moves further away from the Dock (so it never
            // overlaps a grown icon) and otherwise stays exactly where it is.
            if let old = shown?.frame {
                let grew: Bool
                switch item.edge {
                case .bottom: grew = item.frame.maxY > old.maxY + 3
                case .left:   grew = item.frame.maxX > old.maxX + 3
                case .right:  grew = item.frame.minX < old.minX - 3
                }
                if grew {
                    shown = item
                    panel.place(next: item, contentSize: nil)
                }
            }
            return
        }

        generation += 1
        let gen = generation
        // While a preview is open the mouse often crosses neighbouring icons on its
        // way up to a thumbnail, so only switch after it has rested on another icon.
        let delay = panel.isVisible ? max(0.3, Settings.hoverDelay) : Settings.hoverDelay
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            // Re-check against the live pointer; also picks up the icon's magnified frame.
            guard gen == self.generation else { return }
            guard let item = self.mouseIsOn(item) else {
                let m = NSEvent.mouseLocation
                Diagnostics.log("skipped \(item.name): pointer \(Int(m.x)),\(Int(m.y)) not on icon \(Int(item.frame.minX)),\(Int(item.frame.minY)) \(Int(item.frame.width))x\(Int(item.frame.height))")
                return
            }
            let found = await WindowManager.windows(for: item)
            guard gen == self.generation else { return }
            guard !found.isEmpty else {
                Diagnostics.log("skipped \(item.name): no windows found")
                self.hide("no windows for \(item.name)")
                return
            }
            self.show(item, found)

            let limit = self.layout(count: found.count, item: item).limit
            await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                for window in found {
                    group.addTask { (window.id, await WindowManager.capture(window, maxPoints: limit)) }
                }
                for await (id, image) in group {
                    guard gen == self.generation, let image else { continue }
                    self.cache[id] = image
                    if let index = self.model.items.firstIndex(where: { $0.id == id }) {
                        self.model.items[index].image = image
                    }
                }
            }
        }
    }

    /// How the previews are arranged: the thumbnail bounding box and how many
    /// previews go on one line (a row for a bottom Dock, a column for a side Dock).
    /// Previews wrap onto up to `Settings.maxRows` lines and only then shrink.
    private func layout(count: Int, item: DockItem) -> (limit: CGSize, perLine: Int) {
        let screen = (NSScreen.screens.first { $0.frame.intersects(item.frame) } ?? NSScreen.main)?.frame.size
            ?? CGSize(width: 1440, height: 900)
        let full = Settings.maxThumb
        let extra = CGSize(width: 20, height: 41)          // padding, spacing and title around a thumbnail
        let n = max(count, 1)
        let horizontal = item.edge == .bottom

        // Space along the Dock (previews flow this way) and away from it (lines stack this way).
        let along = (horizontal ? screen.width : screen.height) * 0.9
        let across = (horizontal ? screen.height : screen.width) * 0.75
        let cellAlong = horizontal ? full.width + extra.width : full.height + extra.height
        let extraAlong = horizontal ? extra.width : extra.height
        let extraAcross = horizontal ? extra.height : extra.width

        // Start a new line once a line would be wider than about two thirds of the
        // screen; the full 90% is only used when the allowed lines are exhausted.
        let fitting = max(1, Int(along * 0.7 / cellAlong))
        let lines = min(Settings.maxRows, Int((Double(n) / Double(fitting)).rounded(.up)))
        let perLine = Int((Double(n) / Double(lines)).rounded(.up))

        let maxAlong = along / CGFloat(perLine) - extraAlong
        let maxAcross = across / CGFloat(lines) - extraAcross
        let scale = min(1, maxAlong / (horizontal ? full.width : full.height),
                        maxAcross / (horizontal ? full.height : full.width))
        let limit = CGSize(width: max(60, (full.width * scale).rounded()),
                           height: max(38, (full.height * scale).rounded()))
        return (limit, perLine)
    }

    private func show(_ item: DockItem, _ found: [WindowInfo]) {
        Diagnostics.log("show \(item.name): \(found.count) windows, icon \(r(item.frame))")
        if cache.count > 80 { cache.removeAll() }
        let (limit, perLine) = layout(count: found.count, item: item)
        windows = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        model.appIcon = NSWorkspace.shared.icon(forFile: item.url.path)
        model.vertical = item.edge != .bottom
        model.perLine = perLine
        model.items = found.map { window in
            let scale = min(limit.width / window.size.width, limit.height / window.size.height, 1)
            let size = CGSize(width: max(60, (window.size.width * scale).rounded()),
                              height: max(30, (window.size.height * scale).rounded()))
            return PreviewItem(id: window.id, title: window.title, thumbSize: size,
                               minimized: window.minimized, canClose: window.ax != nil,
                               image: cache[window.id])
        }
        shown = item
        panel.place(next: item, contentSize: nil)
        startLiveRefresh(found, limit: limit)
        // One run-loop turn lets SwiftUI lay out the new previews before the panel appears.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.shown?.url == item.url else { return }
            self.panel.orderFrontRegardless()
        }
        startPolling()
    }

    /// Live thumbnails: re-capture the shown windows about once a second for as
    /// long as this content stays on screen.
    private func startLiveRefresh(_ found: [WindowInfo], limit: CGSize) {
        showToken += 1
        let token = showToken
        Task { @MainActor in
            while true {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard token == self.showToken else { return }
                guard Settings.liveThumbnails else { continue }
                let current = found.filter { self.windows[$0.id] != nil }   // minus windows closed meanwhile
                await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                    for window in current {
                        group.addTask { (window.id, await WindowManager.capture(window, maxPoints: limit)) }
                    }
                    for await (id, image) in group {
                        guard token == self.showToken, let image else { continue }
                        self.cache[id] = image
                        if let index = self.model.items.firstIndex(where: { $0.id == id }) {
                            self.model.items[index].image = image
                        }
                    }
                }
            }
        }
    }

    private func hide(_ reason: String) {
        if panel.isVisible { Diagnostics.log("hide: \(reason)") }
        generation += 1
        showToken += 1
        shown = nil
        peekToken += 1
        peek.dismiss()
        pollTimer?.invalidate()
        pollTimer = nil
        panel.orderOut(nil)
    }

    private func close(_ id: CGWindowID) {
        guard let window = windows[id], let item = shown else { return }
        peekToken += 1
        peek.dismiss()
        WindowManager.close(window)
        windows[id] = nil
        cache[id] = nil
        model.items.removeAll { $0.id == id }
        if model.items.isEmpty { hide("last window closed") } else { panel.place(next: item, contentSize: nil) }
    }

    /// Hovering a preview shows that window full-size at its real position. This is
    /// only a picture: the app is not activated and the window order is untouched.
    private func thumbnailHover(_ id: CGWindowID, _ inside: Bool) {
        peekToken += 1
        let token = peekToken
        guard inside else {
            // Brief grace period so moving to the next preview swaps instead of flickering.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, token == self.peekToken else { return }
                self.peek.dismiss()
            }
            return
        }
        guard Settings.peekOnHover, let window = windows[id], let primary = NSScreen.screens.first else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard token == self.peekToken else { return }
            guard let image = await WindowManager.capture(window, maxPoints: window.size),
                  token == self.peekToken, self.shown != nil else { return }
            let frame = CGRect(x: window.frame.minX, y: primary.frame.height - window.frame.maxY,
                               width: window.frame.width, height: window.frame.height)
            self.peek.show(image, frame: frame)
        }
    }

    /// While the panel is visible, hide it once the mouse is neither over the
    /// Dock icon, the panel, nor the strip between them.
    private func startPolling() {
        outsideTicks = 0
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func poll() {
        guard let shown else { return }
        let mouse = NSEvent.mouseLocation
        // Safe area: the panel, the icon, and the whole strip of Dock underneath the
        // panel, so a diagonal path from the icon to any thumbnail never leaves it.
        var strip = panel.frame
        switch shown.edge {
        case .bottom: strip.origin.y = min(shown.frame.minY, strip.minY); strip.size.height = panel.frame.maxY - strip.minY
        case .left:   strip.origin.x = min(shown.frame.minX, strip.minX); strip.size.width = panel.frame.maxX - strip.minX
        case .right:  strip.size.width = max(shown.frame.maxX, strip.maxX) - strip.minX
        }
        let zone = strip.union(shown.frame).insetBy(dx: -8, dy: -8)
        if zone.contains(mouse) || mouseIsOn(shown) != nil {
            outsideTicks = 0
        } else {
            outsideTicks += 1
            // Still along the Dock (heading for another icon): wait a little longer than
            // the switch delay, so the previews swap instead of hiding and re-showing.
            // Anywhere else the pointer has left for another app: hide right away.
            let inDock: Bool
            switch shown.edge {
            case .bottom: inDock = mouse.y <= shown.frame.maxY + 8
            case .left:   inDock = mouse.x <= shown.frame.maxX + 8
            case .right:  inDock = mouse.x >= shown.frame.minX - 8
            }
            if !inDock || outsideTicks >= 8 { hide("mouse left zone \(r(zone))") }
        }
    }
}
