import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PreviewItem: Identifiable {
    let id: CGWindowID
    let title: String
    let thumbSize: CGSize
    let minimized: Bool
    let canClose: Bool
    var image: NSImage?
}

final class PreviewModel: ObservableObject {
    @Published var items: [PreviewItem] = []
    @Published var vertical = false
    @Published var perLine = Int.max
    /// True while the user is dragging something; previews then act as spring-loaded targets.
    @Published var dragging = false
    var appIcon: NSImage?
    var onSelect: (CGWindowID) -> Void = { _ in }
    var onClose: (CGWindowID) -> Void = { _ in }
    var onResize: (CGSize) -> Void = { _ in }
    var onHover: (CGWindowID, Bool) -> Void = { _, _ in }
}

/// Tracks a drag hovering over a preview. The drop itself is never accepted here:
/// pausing brings the real window forward, and the user drops into that.
private struct SpringLoadDelegate: DropDelegate {
    let entered: () -> Void
    let exited: () -> Void

    func validateDrop(info: DropInfo) -> Bool { true }
    func dropEntered(info: DropInfo) { entered() }
    func dropExited(info: DropInfo) { exited() }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .cancel) }
    func performDrop(info: DropInfo) -> Bool { exited(); return false }
}

private struct ThumbnailView: View {
    let item: PreviewItem
    let model: PreviewModel
    @State private var hovering = false
    @State private var springToken = 0

    var body: some View {
        VStack(spacing: 6) {
            Text(item.title)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.85))
                .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: 15)

            ZStack {
                if let image = item.image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                } else {
                    Rectangle().fill(Color.white.opacity(0.08))
                    if let icon = model.appIcon {
                        Image(nsImage: icon).resizable().frame(width: 40, height: 40)
                    }
                }
            }
            .frame(width: item.thumbSize.width, height: item.thumbSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(item.minimized ? 0.6 : 1)
            .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
            .overlay(alignment: .topLeading) {
                if item.canClose {
                    Button { model.onClose(item.id) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(Color.black.opacity(0.75)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .offset(x: -6, y: -6)
                    .opacity(hovering ? 1 : 0)
                    .help("Close window")
                }
            }
        }
        .frame(width: item.thumbSize.width)
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.16 : 0))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering ? 0.22 : 0), lineWidth: 1))
        )
        .animation(.easeOut(duration: 0.12), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0; model.onHover(item.id, $0) }
        .onDrop(of: [.item, .data, .text, .url, .fileURL], delegate: SpringLoadDelegate(
            entered: {
                hovering = true
                model.onHover(item.id, true)
                springToken += 1
                let token = springToken
                // Pausing on a preview while dragging switches to that window.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    if token == springToken && hovering { model.onSelect(item.id) }
                }
            },
            exited: {
                springToken += 1
                hovering = false
                model.onHover(item.id, false)
            }))
        .onTapGesture { model.onSelect(item.id) }
    }
}

private struct PreviewView: View {
    @ObservedObject var model: PreviewModel

    /// Items split into lines: rows for a bottom Dock, columns for a side Dock.
    private var lines: [[PreviewItem]] {
        let size = max(1, min(model.perLine, max(model.items.count, 1)))
        return stride(from: 0, to: model.items.count, by: size).map {
            Array(model.items[$0..<min($0 + size, model.items.count)])
        }
    }

    var body: some View {
        let outer = model.vertical ? AnyLayout(HStackLayout(alignment: .center, spacing: 4)) : AnyLayout(VStackLayout(spacing: 4))
        let inner = model.vertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        outer {
            ForEach(lines, id: \.first?.id) { line in
                inner {
                    ForEach(line) { ThumbnailView(item: $0, model: model) }
                }
            }
        }
        .padding(6)
        .fixedSize()
        .background(GeometryReader { proxy in
            Color.clear
                .onAppear { model.onResize(proxy.size) }
                .onChange(of: proxy.size) { _, size in model.onResize(size) }
        })
    }
}

/// Lets clicks through on the first mouse-down although the panel never becomes key.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class PreviewPanel: NSPanel {
    static let cornerRadius: CGFloat = 12
    static let arrowLength: CGFloat = 9
    static let arrowWidth: CGFloat = 22

    private let hosting: NSHostingView<PreviewView>
    private let effect = NSVisualEffectView()
    private let border = CAShapeLayer()
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    private var bottom: NSLayoutConstraint!

    init(model: PreviewModel) {
        hosting = FirstMouseHostingView(rootView: PreviewView(model: model))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        appearance = NSAppearance(named: .vibrantDark)   // always the dark HUD look

        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true

        // Extra darkening so the bubble reads as near-black glass.
        let tint = NSView()
        tint.wantsLayer = true
        tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        tint.autoresizingMask = [.width, .height]
        effect.addSubview(tint)

        hosting.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(hosting)
        leading = hosting.leadingAnchor.constraint(equalTo: effect.leadingAnchor)
        trailing = hosting.trailingAnchor.constraint(equalTo: effect.trailingAnchor)
        bottom = hosting.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
        NSLayoutConstraint.activate([leading, trailing, bottom,
                                     hosting.topAnchor.constraint(equalTo: effect.topAnchor)])

        border.fillColor = nil
        border.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        border.lineWidth = 1
        effect.layer?.addSublayer(border)
        contentView = effect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Sizes the panel to its content and places it next to the Dock icon,
    /// with a pointer aimed at the icon.
    func place(next item: DockItem, contentSize: CGSize?) {
        let arrow = Self.arrowLength
        leading.constant = item.edge == .left ? arrow : 0
        trailing.constant = item.edge == .right ? -arrow : 0
        bottom.constant = item.edge == .bottom ? -arrow : 0
        hosting.layoutSubtreeIfNeeded()

        var size = contentSize ?? hosting.fittingSize
        if item.edge == .bottom { size.height += arrow } else { size.width += arrow }

        let screen = (NSScreen.screens.first { $0.frame.intersects(item.frame) } ?? NSScreen.main)?.frame
            ?? CGRect(origin: .zero, size: size)
        let gap: CGFloat = 2
        var origin: CGPoint
        switch item.edge {
        case .bottom: origin = CGPoint(x: item.frame.midX - size.width / 2, y: item.frame.maxY + gap)
        case .left:   origin = CGPoint(x: item.frame.maxX + gap, y: item.frame.midY - size.height / 2)
        case .right:  origin = CGPoint(x: item.frame.minX - gap - size.width, y: item.frame.midY - size.height / 2)
        }
        origin.x = min(max(origin.x, screen.minX + 8), max(screen.minX + 8, screen.maxX - size.width - 8))
        origin.y = min(max(origin.y, screen.minY + 8), max(screen.minY + 8, screen.maxY - size.height - 8))
        setFrame(CGRect(origin: origin, size: size), display: true)

        // Where the pointer tip sits along the Dock-side edge, in panel coordinates.
        let margin = Self.cornerRadius + Self.arrowWidth / 2 + 2
        let tip: CGFloat = item.edge == .bottom
            ? min(max(item.frame.midX - origin.x, margin), max(margin, size.width - margin))
            : min(max(item.frame.midY - origin.y, margin), max(margin, size.height - margin))
        let path = Self.bubblePath(size: size, edge: item.edge, tip: tip)

        // A layer corner radius does not clip behind-window blur; a mask image does.
        effect.maskImage = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            path.fill()
            return true
        }
        border.frame = CGRect(origin: .zero, size: size)
        border.path = Self.bubblePath(size: size, edge: item.edge, tip: tip, inset: 0.5).cgPath
        invalidateShadow()
    }

    /// Rounded rectangle with a triangular pointer on the side facing the Dock.
    private static func bubblePath(size: CGSize, edge: DockEdge, tip: CGFloat, inset: CGFloat = 0) -> NSBezierPath {
        let a = arrowLength, half = arrowWidth / 2, r = cornerRadius
        var body = CGRect(origin: .zero, size: size)
        switch edge {
        case .bottom: body.origin.y += a; body.size.height -= a
        case .left:   body.origin.x += a; body.size.width -= a
        case .right:  body.size.width -= a
        }
        body = body.insetBy(dx: inset, dy: inset)
        let path = NSBezierPath(roundedRect: body, xRadius: r - inset, yRadius: r - inset)
        let arrow = NSBezierPath()
        switch edge {
        case .bottom:
            arrow.move(to: CGPoint(x: tip - half, y: body.minY))
            arrow.line(to: CGPoint(x: tip, y: inset))
            arrow.line(to: CGPoint(x: tip + half, y: body.minY))
        case .left:
            arrow.move(to: CGPoint(x: body.minX, y: tip + half))
            arrow.line(to: CGPoint(x: inset, y: tip))
            arrow.line(to: CGPoint(x: body.minX, y: tip - half))
        case .right:
            arrow.move(to: CGPoint(x: body.maxX, y: tip - half))
            arrow.line(to: CGPoint(x: size.width - inset, y: tip))
            arrow.line(to: CGPoint(x: body.maxX, y: tip + half))
        }
        arrow.close()
        path.append(arrow)
        path.windingRule = .nonZero
        return path
    }
}
