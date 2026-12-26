import AppKit
import SwiftUI

/// The window of the panel. It has no title bar and can still take the keyboard.
final class Panel: NSPanel {
    /// Escape or Command-W.
    var onClose: () -> Void = {}
    /// What the content needs.
    private var size = CGSize(width: Column.panel, height: 300)
    private var fitting: DispatchWorkItem?
    private var shadowLink: CADisplayLink?

    init(model: Model, openSettings: @escaping () -> Void) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Column.panel, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let view = PanelView(model: model, openSettings: openSettings)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in self?.fit(size) }
            // The window may be taller than the panel for a moment. The rows stay at the top.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = host
        size = host.fittingSize
        setContentSize(size)
        model.makeRoom = { [weak self] in self?.makeRoom() }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onClose() }
    override func performClose(_ sender: Any?) { onClose() }

    /// SwiftUI moves the content to its new size bit by bit, and a window that grows meanwhile pushes it
    /// around. So the window has room before anything moves and gives it back when all is still. What it
    /// has too much of is transparent.
    private func makeRoom() {
        guard isVisible else { return }
        setTop(CGSize(width: frame.width, height: size.height + Self.room))
        contentView?.layoutSubtreeIfNeeded()
        fitLater()
        followWithShadow()
    }

    /// More than the EQ is tall.
    private static let room: CGFloat = 300

    private func fit(_ size: CGSize) {
        guard size.height > 0 else { return }
        self.size = size
        if size.height > frame.height || !isVisible { setTop(size) } else { fitLater() }
    }

    private func fitLater() {
        fitting?.cancel()
        let work = DispatchWorkItem { [weak self] in self.map { $0.setTop($0.size) } }
        fitting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.time + 0.15, execute: work)
    }

    private func setTop(_ size: CGSize) {
        guard frame.size != size else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
        invalidateShadow()
    }

    /// macOS keeps the old shadow until it is told, so it is told at each frame while the panel moves.
    private func followWithShadow() {
        shadowLink?.invalidate()
        let link = displayLink(target: self, selector: #selector(moved))
        link.add(to: .main, forMode: .common)
        shadowLink = link
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.time + 0.15) { [weak self, weak link] in
            link?.invalidate()
            if self?.shadowLink === link { self?.shadowLink = nil }
        }
    }

    @objc private func moved() { invalidateShadow() }
}

/// How the EQ opens and closes.
enum Motion {
    static let time = 0.22
    /// For the film, because build machines ask for less motion.
    static var always = false

    static func animate(_ change: () -> Void) {
        let still = !always && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? nil : .smooth(duration: time), change)
    }
}
