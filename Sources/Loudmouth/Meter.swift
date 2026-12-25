import AppKit
import SwiftUI

/// The levels on screen. They change thirty times a second, so they go straight to the small views
/// that draw them and SwiftUI does not lay out the panel again.
final class Meters {
    private var levels: [String: Double] = [:]
    private let views = NSHashTable<MeterBar>.weakObjects()

    static func device(_ uid: String) -> String { "device " + uid }

    var areEmpty: Bool { levels.isEmpty }

    /// - Parameter peaks: the loudest sample since the last call, 0 to 1. Bars rise at once and fall slowly.
    func show(_ peaks: [String: Float]) {
        var new: [String: Double] = [:]
        for key in Set(levels.keys).union(peaks.keys) {
            let level = max(Self.height(of: peaks[key] ?? 0), (levels[key] ?? 0) - 0.04)
            if level > 0 { new[key] = level }
        }
        levels = new
        for view in views.allObjects { view.level = new[view.key] ?? 0 }
    }

    func clear() {
        levels = [:]
        for view in views.allObjects { view.level = 0 }
    }

    /// The bar covers 48 dB.
    static func height(of peak: Float) -> Double {
        peak > 0 ? min(max(1 + 20 * log10(Double(peak)) / 48, 0), 1) : 0
    }

    fileprivate func add(_ view: MeterBar) {
        views.add(view)
        view.level = levels[view.key] ?? 0
    }
}

/// A narrow upright bar with the level of one app or device.
struct MeterView: NSViewRepresentable {
    static let size = CGSize(width: 5, height: 22)

    let meters: Meters
    let key: String
    @Environment(\.palette) private var palette

    func makeNSView(context: Context) -> MeterBar { MeterBar() }

    func updateNSView(_ view: MeterBar, context: Context) {
        view.key = key
        view.track = NSColor(palette.track)
        view.fill = NSColor(palette.fill)
        view.needsDisplay = true
        meters.add(view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MeterBar, context: Context) -> CGSize? { Self.size }
}

final class MeterBar: NSView {
    var key = ""
    var track = NSColor.clear
    var fill = NSColor.clear
    /// 0 to 1.
    var level = 0.0 {
        didSet { if abs(level - drawn) > 0.01 || (level == 0 && drawn != 0) { needsDisplay = true } }
    }
    private var drawn = 0.0

    override func draw(_ dirty: NSRect) {
        drawn = level
        NSBezierPath(roundedRect: bounds, xRadius: 1, yRadius: 1).addClip()
        track.setFill()
        bounds.fill()
        fill.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height * level).fill()
    }

    override func isAccessibilityElement() -> Bool { false }
}
