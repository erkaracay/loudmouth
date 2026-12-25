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
    }

    enum Change: Equatable {
        case stop(String)
        case start(Path)
        /// Same device and format, so the tap only learns about the new processes.
        case update(Path)
    }

    /// - Parameter lingering: apps that have a path and went quiet a moment ago.
    static func paths(apps: [App], settings: [String: AppSettings], devices: [Device],
                      defaultUID: String?, lingering: Set<String>, suspended: Set<String>) -> [Path] {
        apps.compactMap { app in
            guard !app.processes.isEmpty, !suspended.contains(app.id) else { return nil }
            let chosen = settings[app.id] ?? AppSettings()
            let own = devices.first { $0.uid == chosen.deviceUID }
            guard let device = own ?? devices.first(where: { $0.uid == defaultUID }) else { return nil }
            let needed = !chosen.leavesSoundAlone || device.uid != defaultUID
            guard (needed && app.playing) || lingering.contains(app.id) else { return nil }
            return Path(app: app.id, processes: app.processes.sorted(), device: device)
        }
    }

    static func changes(from current: [Path], to wanted: [Path]) -> [Change] {
        var changes: [Change] = []
        for old in current where !wanted.contains(where: { $0.app == old.app && $0.device == old.device }) {
            changes.append(.stop(old.app))
        }
        for new in wanted {
            guard let old = current.first(where: { $0.app == new.app && $0.device == new.device }) else {
                changes.append(.start(new))
                continue
            }
            if old.processes != new.processes { changes.append(.update(new)) }
        }
        return changes
    }
}
