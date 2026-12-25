import Foundation
import LoudmouthEngine

/// What is kept for one app.
struct SavedApp: Codable, Equatable {
    var name: String
    var path: String?
    /// 1 is 100%.
    var volume: Float = 1
    var muted = false
    var eqOn = true
    var preset = "Flat"
    /// Set while the curve differs from the preset.
    var bands: [Float]?
    var boost = false
    var device: String?
    var hidden = false

    /// True when nothing but the name is worth keeping.
    var isUntouched: Bool {
        self == SavedApp(name: name, path: path) || self == SavedApp(name: name, path: path, eqOn: false)
    }
}

extension SavedApp {
    /// Settings from an earlier version lack what was added since.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try saved.decode(String.self, forKey: .name))
        path = try saved.decodeIfPresent(String.self, forKey: .path)
        volume = try saved.decodeIfPresent(Float.self, forKey: .volume) ?? volume
        muted = try saved.decodeIfPresent(Bool.self, forKey: .muted) ?? muted
        eqOn = try saved.decodeIfPresent(Bool.self, forKey: .eqOn) ?? eqOn
        preset = try saved.decodeIfPresent(String.self, forKey: .preset) ?? preset
        bands = try saved.decodeIfPresent([Float].self, forKey: .bands)
        boost = try saved.decodeIfPresent(Bool.self, forKey: .boost) ?? boost
        device = try saved.decodeIfPresent(String.self, forKey: .device)
        hidden = try saved.decodeIfPresent(Bool.self, forKey: .hidden) ?? hidden
    }
}

enum Appearance: String, Codable, CaseIterable { case system = "System", light = "Light", dark = "Dark" }

struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var text: String
}

struct Saved: Codable, Equatable {
    var apps: [String: SavedApp] = [:]
    var presets = Presets()
    var appearance = Appearance.system
    var shortcut: Shortcut?
    var maximumBoost: Float = 4
    /// Sound has come through at least once, so the panel does not have to explain the permission.
    var accessWorked = false
    /// The output when the panel was last open, to say what happened if it is gone the next time.
    var lastOutput: SoundName?

    /// The app whose EQ is open in the panel.
    var openApp: String?

    struct SoundName: Codable, Equatable {
        var id: String
        var name: String
    }

    func engineSettings(for app: SavedApp) -> AppSettings {
        AppSettings(volume: min(app.volume, maximumBoost), muted: app.muted, eqOn: app.eqOn,
                    bands: app.bands ?? presets.bands(app.preset), boost: app.boost, deviceUID: app.device)
    }
}

/// Keeps `Saved` in the user defaults. Writes shortly after the last change, not at every step of a slider.
final class SavedStore {
    private let defaults: UserDefaults?
    private var waiting: DispatchWorkItem?
    private(set) var value: Saved

    /// - Parameter defaults: nil keeps everything in memory.
    init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        value = defaults?.data(forKey: "saved").flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    func set(_ new: Saved) {
        guard new != value else { return }
        value = new
        waiting?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func flush() {
        waiting?.cancel()
        waiting = nil
        if let data = try? JSONEncoder().encode(value) { defaults?.set(data, forKey: "saved") }
    }
}

/// The slider's scale: 0 to 100% takes the first 64%, and boost takes the rest.
struct VolumeScale {
    static let full = 0.64
    var maximum: Double

    func position(of volume: Double) -> Double {
        volume <= 1 ? max(volume, 0) * Self.full : min(Self.full + (volume - 1) / (maximum - 1) * (1 - Self.full), 1)
    }

    /// Sticks at 100%, so nobody boosts by accident.
    func volume(at position: Double) -> Double {
        if abs(position - Self.full) < 0.016 { return 1 }
        if position < Self.full { return max(position, 0) / Self.full }
        return 1 + (min(position, 1) - Self.full) / (1 - Self.full) * (maximum - 1)
    }

    static func text(_ volume: Double) -> String {
        volume > 1.004 ? String(format: "%.1fx", max(volume, 1.1)) : "\(Int((volume * 100).rounded()))%"
    }
}
