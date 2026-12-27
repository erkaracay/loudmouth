import AppKit
import LoudmouthDSP
import LoudmouthEngine
import SwiftUI

/// `Loudmouth --preview <folder>` draws the panel and the settings with made-up apps and saves them
/// as pictures. It touches no audio and no saved settings.
enum Preview {
    static func run(_ folder: String) {
        let folder = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        save(panel(sample { $0.editing = "music" }), .darkAqua, folder, "panel-dark")
        let edited = sample { model in
            model.editing = "safari"
            for (band, value) in [4: -3.3, 9: 10.4] as [Int: Float] {
                model.setBand(band, value, of: model.rows.first { $0.id == "safari" }!)
            }
        }
        save(panel(edited), .aqua, folder, "panel-light")
        save(panel(sample { model in
            var state = model.state
            state.outputs.removeAll { $0.id != "mac" }
            state.output = "mac"
            state.effects = "mac"
            model.update(state)
        }), .aqua, folder, "panel-disconnected")
        save(panel(Model(store: SavedStore(nil), live: false).with { model in
            var state = Self.state
            state.apps = []
            model.update(state)
            model.setAlertVolume(0.45, done: false)
        }), .darkAqua, folder, "panel-quiet")
        save(panel(sample { $0.updates.pretend(.available("0.2")) }), .darkAqua, folder, "panel-update-dark")
        save(panel(sample { $0.updates.pretend(.available("0.2")) }), .aqua, folder, "panel-update-light")
        save(panel(sample { $0.updates.pretend(.downloading(40)) }), .aqua, folder, "panel-updating")
        save(SettingsView(model: sample { $0.updates.pretend(.idle) }), .darkAqua, folder, "settings-dark")
        save(SettingsView(model: sample { $0.updates.pretend(.available("0.2")) }), .aqua, folder, "settings-light")
    }

    /// `Loudmouth --meters <seconds>` shows the sample panel with moving levels and prints what that costs.
    static func meters(_ seconds: Double) {
        let host = NSHostingView(rootView: panel(sample { _ in }))
        let window = NSPanel(contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: host.fittingSize),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        let model = host.rootView.model
        for moving in [false, true] {
            let timer = Timer(timeInterval: 1 / 30, repeats: true) { _ in
                let levels = ["music", "safari", "facetime", Meters.device("xm6"), Meters.device("mac")].map { ($0, Float.random(in: 0.01...1)) }
                if moving { model.meters.show(Dictionary(uniqueKeysWithValues: levels)) }
            }
            RunLoop.main.add(timer, forMode: .common)
            let before = lm_own_usage().cpu_seconds
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            timer.invalidate()
            print(String(format: "levels %@: %.2f%% of a core", moving ? "moving" : "still", (lm_own_usage().cpu_seconds - before) / seconds * 100))
        }
    }

    /// `Loudmouth --motion` opens and closes the EQ in the real window, so that it can be filmed.
    static func motion() {
        Motion.always = true
        let model = sample { _ in }
        let panel = Panel(model: model) {}
        panel.setFrameTopLeftPoint(NSPoint(x: 100, y: (NSScreen.main?.visibleFrame.maxY ?? 700) - 20))
        panel.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        for app in ["music", nil, "safari", "music", nil] {
            model.openEQ(of: app)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        }
    }

    private static func panel(_ model: Model) -> PanelView { PanelView(model: model) {} }

    private static let state: SoundState = {
        var state = SoundState()
        state.apps = [
            .init(id: "music", name: "Music", path: "/System/Applications/Music.app", playing: true),
            .init(id: "safari", name: "Safari", path: "/Applications/Safari.app", playing: true),
            .init(id: "podcasts", name: "Podcasts", path: "/System/Applications/Podcasts.app", playing: false),
            .init(id: "facetime", name: "FaceTime", path: "/System/Applications/FaceTime.app", playing: true),
        ]
        state.outputs = [
            .init(id: "xm6", name: "WH-1000XM6", kind: "Bluetooth", volume: 0.62, muted: false),
            .init(id: "mac", name: "MacBook Pro Speakers", kind: "Built-in", volume: 0.4, muted: false),
            .init(id: "display", name: "LG HDR QHD", kind: "Display"),
        ]
        state.inputs = [
            .init(id: "mic", name: "MacBook Pro Microphone", kind: "Built-in", volume: 0.7, muted: false),
            .init(id: "xm6", name: "WH-1000XM6", kind: "Bluetooth", volume: 0.5, muted: false),
        ]
        state.output = "xm6"
        state.input = "mic"
        state.effects = "xm6"
        return state
    }()

    private static func sample(_ change: (Model) -> Void) -> Model {
        let store = SavedStore(nil)
        store.set(Saved(accessWorked: true))
        return Model(store: store, live: false).with { model in
            model.update(state)
            model.setAlertVolume(0.45, done: false)
            for row in model.rows {
                model.edit(row) { app in
                    switch row.id {
                    case "music": (app.volume, app.preset, app.boost) = (2.6, "Electronic", true)
                    case "safari": (app.volume, app.preset) = (0.7, "Rock")
                    default: (app.volume, app.preset, app.device) = (0.88, "Vocal", "mac")
                    }
                }
            }
            var saved = SavedApp(name: "Podcasts", path: "/System/Applications/Podcasts.app")
            saved.volume = 0.9
            model.edit(.init(id: "podcasts", name: saved.name, path: saved.path, playing: false, saved: saved)) { $0.volume = 0.9 }
            model.meters.show(["music": 0.8, "safari": 0.12, "facetime": 0.3, Meters.device("xm6"): 0.8, Meters.device("mac"): 0.3])
            change(model)
        }
    }

    private static func save(_ view: some View, _ appearance: NSAppearance.Name, _ folder: URL, _ name: String) {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.setContentSize(host.fittingSize)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let size = host.bounds.size
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        print(name, Int(size.width), Int(size.height))
    }
}

private extension Model {
    func with(_ change: (Model) -> Void) -> Model {
        change(self)
        return self
    }
}
