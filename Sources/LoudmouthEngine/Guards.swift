import Foundation

/// Stops an app's audio path from being rebuilt over and over.
///
/// Each rebuild makes coreaudiod work, and a rebuild can itself cause the notification that asks
/// for the next one. Past the limit the app is left alone and plays unprocessed.
struct RebuildGuard {
    var limit = 3
    var window: TimeInterval = 30
    private var builds: [String: [String: [TimeInterval]]] = [:]

    init(limit: Int = 3, window: TimeInterval = 30) {
        self.limit = limit
        self.window = window
    }

    /// Records a build at `now` and says whether it may go ahead.
    ///
    /// Each reason has its own count. The device is one, so a user who goes back and forth between
    /// two outputs is not taken for a loop.
    mutating func allow(_ app: String, for reason: String, now: TimeInterval) -> Bool {
        let recent = (builds[app]?[reason] ?? []).filter { now - $0 < window }
        guard recent.count < limit else {
            builds[app]?[reason] = recent
            return false
        }
        builds[app, default: [:]][reason] = recent + [now]
        return true
    }

    mutating func reset(_ app: String) { builds[app] = nil }
    mutating func reset(_ app: String, for reason: String) { builds[app]?[reason] = nil }
}

/// Decides what to do when an app plays but its tap delivers only zeros.
///
/// macOS sometimes stops filling a tap while the app plays on. The app is then silent for good, and
/// only a new tap brings it back. From here that looks the same as an app that plays silence, so a
/// new tap is tried a few times, further and further apart. After that the app is heard directly
/// until it makes a sound, because then nothing can keep it silent.
enum SilencePlan: Equatable {
    case newTap(patience: TimeInterval)
    case listen

    static let first: TimeInterval = 1
    static let last: TimeInterval = 64

    /// - Parameter patience: how long the current tap was given, if it has heard nothing yet.
    static func next(hasHeardSound: Bool, patience: TimeInterval) -> SilencePlan {
        if hasHeardSound { return .newTap(patience: first * 4) }
        return patience >= last ? .listen : .newTap(patience: patience * 4)
    }
}

/// Notices when Loudmouth did not quit properly, and keeps processing off after repeated crashes.
///
/// It never starts the app again. Nothing in Loudmouth does.
public struct CrashGuard {
    public enum Start: Equatable {
        case normal
        case afterCrash
        /// Two crashes within ten minutes: leave every app's sound alone until the user says so.
        case safeMode
    }

    struct Session: Codable, Equatable {
        var started: Date
        var bootTime: Date
        var clean: Bool
    }

    static let window: TimeInterval = 600

    private let file: URL
    private var sessions: [Session] = []

    public init(directory: URL) {
        file = directory.appendingPathComponent("sessions.json")
    }

    /// Call once at launch, before any audio work.
    public mutating func begin(now: Date = Date(), bootTime: Date = CrashGuard.systemBootTime()) -> Start {
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Session].self, from: data) {
            sessions = saved
        }
        let start = Self.judge(sessions, now: now, bootTime: bootTime)
        sessions = Array(sessions.suffix(4)) + [Session(started: now, bootTime: bootTime, clean: false)]
        save()
        return start
    }

    /// Call when quitting, also on SIGTERM.
    public mutating func end() {
        guard !sessions.isEmpty else { return }
        sessions[sessions.count - 1].clean = true
        save()
    }

    static func judge(_ sessions: [Session], now: Date, bootTime: Date) -> Start {
        // A session cut off by a restart or a power cut is not a crash.
        let crashed = sessions.filter { !$0.clean && abs($0.bootTime.timeIntervalSince(bootTime)) < 5 }
        if crashed.filter({ now.timeIntervalSince($0.started) < window }).count >= 2 { return .safeMode }
        if let last = sessions.last, crashed.contains(last) { return .afterCrash }
        return .normal
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(sessions).write(to: file, options: .atomic)
    }

    public static func systemBootTime() -> Date {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        var name = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&name, 2, &time, &size, nil, 0) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }
}
