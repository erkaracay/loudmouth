/// Works out which audio paths should exist. It only reads values, so it can be tested without Core Audio.
enum Planner {
    struct App: Equatable {
        var id: String
        var processes: [UInt32]
        var playing: Bool
    }

    struct Device: Equatable {
        var uid: String
        var sampleRate: Double
    }

    struct Path: Equatable {
        var app: String
        var processes: [UInt32]
        var device: Device
        /// Only for the level in the panel. The app itself is not touched.
        var meterOnly = false

        func isSamePath(as other: Path) -> Bool { app == other.app && device == other.device && meterOnly == other.meterOnly }
    }

    enum Change: Equatable {
        case stop(String)
        case start(Path)
        /// Same device and format, so the tap only learns about the new processes.
        case update(Path)
    }

    /// - Parameter lingering: apps that have a path and went quiet a moment ago.
    /// - Parameter metered: apps whose level the panel shows.
    static func paths(apps: [App], settings: [String: AppSettings], devices: [Device],
                      defaultUID: String?, lingering: Set<String>, suspended: Set<String>, metered: Set<String> = []) -> [Path] {
        apps.compactMap { app in
            guard !app.processes.isEmpty, !suspended.contains(app.id) else { return nil }
            let chosen = settings[app.id] ?? AppSettings()
            let own = devices.first { $0.uid == chosen.deviceUID }
            guard let device = own ?? devices.first(where: { $0.uid == defaultUID }) else { return nil }
            let needed = !chosen.leavesSoundAlone || device.uid != defaultUID
            let changed = (needed && app.playing) || lingering.contains(app.id)
            guard changed || (app.playing && metered.contains(app.id)) else { return nil }
            return Path(app: app.id, processes: app.processes.sorted(), device: device, meterOnly: !changed)
        }
    }

    static func changes(from current: [Path], to wanted: [Path]) -> [Change] {
        var changes: [Change] = []
        for old in current where !wanted.contains(where: old.isSamePath) {
            changes.append(.stop(old.app))
        }
        for new in wanted {
            guard let old = current.first(where: new.isSamePath) else {
                changes.append(.start(new))
                continue
            }
            if old.processes != new.processes { changes.append(.update(new)) }
        }
        return changes
    }
}
