import AppKit

/// Shows a full-size picture of a window at the window's own position, above all
/// other windows, without activating the app or changing the real window order.
/// It ignores the mouse entirely, so nothing changes until a preview is clicked.
final class PeekPanel: NSPanel {
    private let imageView = NSImageView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        level = .floating                    // above normal windows, below the Dock and the preview panel
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        contentView = imageView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// `frame` is the window's frame in Cocoa screen coordinates.
    func show(_ image: NSImage, frame: CGRect) {
        imageView.image = image
        let appearing = !isVisible
        setFrame(frame, display: true)
        invalidateShadow()
        if appearing {
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                animator().alphaValue = 1
            }
        }
    }

    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        imageView.image = nil
    }
}
