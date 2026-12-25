import CoreAudio
import Foundation
import LoudmouthDSP

/// Keeps the audio paths in line with the user's settings and with what is playing.
///
/// It has no timers that repeat. It wakes up when macOS reports a change, compares what should
/// exist with what does, and touches only the difference. With no adjusted apps it does not even
/// listen for changes.
public final class AudioEngine {
    public enum Event: Equatable {
        case started(app: String, device: String)
        case stopped(app: String)
        /// The app plays unprocessed until the user changes something or asks to try again.
        case suspended(app: String, reason: String)
        /// Sound came through, so macOS lets us hear other apps.
        case allowed
        /// The app is playing but nothing can be heard from it. Permission may be missing.
        case nothingHeard(app: String)
        /// macOS had stopped passing the app's sound on, and a new tap brought it back.
        case recovered(app: String)
        /// The app has played silence for over a minute. It is heard directly until it makes a sound.
        case waitingForSound(app: String)
        /// macOS is asking the user for permission. Core Audio holds our call until they answer.
        case waitingForPermission
        case coreAudioRestarted
        case coreAudioNotAnswering
        case coreAudioAnsweringAgain
    }

    public struct PathReport {
        public let app: String
        public let device: String
        /// The loudest sample since the last report, 0 to 1.
        public let peak: Float
        /// 1 when the limiter is idle.
        public let limiterGain: Float
        public let frames: UInt64
    }

    static let settleTime: TimeInterval = 0.1
    static let lingerTime: TimeInterval = 20
    static let answerTime: TimeInterval = 3
    private static let meterReason = "meter"

    let queue = DispatchQueue(label: "loudmouth.audio", qos: .userInitiated)
    private let watch = DispatchQueue(label: "loudmouth.watch", qos: .utility)
    private let onEvent: (Event) -> Void

    // Everything below is used on `queue` only.
    private var running = false
    private var settings: [String: AppSettings] = [:]
    private var paths: [String: AppTap] = [:]
    private var quietSince: [String: TimeInterval] = [:]
    private var suspended: Set<String> = []
    private var metered: Set<String> = []
    private var rebuilds = RebuildGuard()
    private var hasAccess = false
    private var reconcilePending = false
    private let processes = ProcessList()
    private var restartListener: Listener?
    private var systemListeners: [Listener] = []
    private var processListeners: [AudioObjectID: Listener] = [:]
    private var deviceListeners: [AudioObjectID: Listener] = [:]

    /// - Parameter onEvent: called on a background queue.
    public init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
    }

    public func start() {
        queue.async { [self] in
            running = true
            reconcile()
        }
    }

    /// Puts every app back the way it was, then returns.
    ///
    /// False means that Core Audio did not answer in time. Quitting is still safe then, because
    /// macOS removes everything that belonged to this process.
    @discardableResult
    public func stop(waitingAtMost seconds: TimeInterval = 3) -> Bool {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            running = false
            removeListeners()
            for app in Array(paths.keys) { remove(app) }
            done.signal()
        }
        return done.wait(timeout: .now() + seconds) == .success
    }

    public func set(_ new: AppSettings, for app: String) {
        queue.async { [self] in
            let old = settings[app] ?? AppSettings()
            guard new != old else { return }
            settings[app] = new.isDefault ? nil : new
            paths[app]?.apply(new)
            // The user moved it, so this is not a loop.
            if new.deviceUID != old.deviceUID { rebuilds.reset(app) }
            resume(app)
            // Silence was not looked into while the volume was zero.
            if old.isSilent, !new.isSilent, paths[app]?.isSilent == true { wentSilent(app) }
            // While a slider moves there is nothing to set up again.
            let onlyTheSoundChanged = paths[app]?.purpose == .play && !old.isDefault && !new.isDefault && new.deviceUID == old.deviceUID
            if !onlyTheSoundChanged { scheduleReconcile() }
        }
    }

    /// The user asked to process this app again after it was suspended.
    public func retry(_ app: String) {
        queue.async { [self] in
            resume(app)
            scheduleReconcile()
        }
    }

    /// The apps whose level is on screen. The ones nobody adjusted are listened to for as long as
    /// they are in this set, and are not changed.
    public func meter(_ apps: Set<String>) {
        queue.async { [self] in
            guard apps != metered else { return }
            // The user opened the panel, so this is not a loop.
            for app in apps.subtracting(metered) { rebuilds.reset(app, for: Self.meterReason) }
            metered = apps
            scheduleReconcile()
        }
    }

    public func report(_ completion: @escaping ([PathReport]) -> Void) {
        queue.async { [self] in
            completion(paths.values.map { tap in
                let stats = tap.readStats()
                return PathReport(app: tap.path.app, device: tap.path.device.uid, peak: stats.peak,
                                  limiterGain: stats.reduction, frames: stats.frames)
            })
        }
    }

    /// Every app Core Audio knows about, playing or not. Reads once and does not subscribe.
    public static func apps() -> [AudioProcess] { ProcessList().read() }

    // MARK: - Reconciling

    private func scheduleReconcile() {
        // One change often arrives as several notifications.
        guard running, !reconcilePending else { return }
        reconcilePending = true
        queue.asyncAfter(deadline: .now() + Self.settleTime) { [weak self] in
            guard let self else { return }
            reconcilePending = false
            reconcile()
        }
    }

    private func reconcile() {
        guard running else { return }
        guard !settings.isEmpty || !paths.isEmpty || !metered.isEmpty else {
            removeListeners()
            return
        }
        timed { [self] in
            addSystemListeners()
            let outputs = OutputDevice.all()
            let apps = readApps()
            listen(to: apps, outputs)

            let now = ProcessInfo.processInfo.systemUptime
            let wanted = Planner.paths(
                apps: apps, settings: settings,
                devices: outputs.map { .init(uid: $0.uid, sampleRate: $0.sampleRate) },
                defaultUID: OutputDevice.defaultUID(),
                lingering: lingering(apps, now: now), suspended: suspended, metered: metered)

            for change in Planner.changes(from: paths.values.map(\.path), to: wanted) {
                switch change {
                case .stop(let app):
                    remove(app)
                case .start(let path):
                    if let output = outputs.first(where: { $0.uid == path.device.uid }) { add(path, output, now) }
                case .update(let path):
                    do { try paths[path.app]?.follow(path) } catch {
                        remove(path.app)
                        if let output = outputs.first(where: { $0.uid == path.device.uid }) { add(path, output, now) }
                    }
                }
            }
        }
    }

    private func readApps() -> [Planner.App] {
        var apps: [String: Planner.App] = [:]
        for process in processes.read() {
            let id = process.owner.id
            apps[id, default: .init(id: id, processes: [], playing: false)].processes.append(process.id)
            if process.playing { apps[id]?.playing = true }
        }
        return apps.values.sorted { $0.id < $1.id }
    }

    /// Paths outlive a short pause, so a track change does not tear everything down and up again.
    private func lingering(_ apps: [Planner.App], now: TimeInterval) -> Set<String> {
        var result: Set<String> = []
        for (app, tap) in paths where !tap.path.meterOnly {
            let playing = apps.first { $0.id == app }?.playing ?? false
            if playing, let chosen = settings[app], !chosen.isDefault {
                quietSince[app] = nil
                continue
            }
            let since = quietSince[app] ?? now
            if quietSince[app] == nil {
                quietSince[app] = now
                queue.asyncAfter(deadline: .now() + Self.lingerTime + 0.1) { [weak self] in self?.scheduleReconcile() }
            }
            if now - since < Self.lingerTime { result.insert(app) }
        }
        return result
    }

    private func add(_ path: Planner.Path, _ output: OutputDevice, _ now: TimeInterval) {
        if path.meterOnly {
            guard rebuilds.allow(path.app, for: Self.meterReason, now: now) else { return }
            _ = build(path, output, .meter, patience: SilencePlan.last)
            return
        }
        guard rebuilds.allow(path.app, for: path.device.uid, now: now) else {
            suspend(path.app, "Its audio had to be set up too many times in a short while.")
            return
        }
        // Silencing an app that we are not allowed to hear would leave it mute. So the first path
        // after launch only listens, and the real one follows once sound has come through.
        let purpose: AppTap.Purpose = hasAccess ? .play : .checkAccess
        guard build(path, output, purpose, patience: SilencePlan.first) else { return }
        if purpose == .play {
            onEvent(.started(app: path.app, device: output.name))
        } else {
            queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, let tap = paths[path.app], tap.purpose == .checkAccess else { return }
                onEvent(.nothingHeard(app: path.app))
            }
        }
    }

    /// Callers ask `rebuilds` first.
    private func build(_ path: Planner.Path, _ output: OutputDevice, _ purpose: AppTap.Purpose, patience: TimeInterval) -> Bool {
        let app = path.app
        do {
            paths[app] = try AppTap(
                path: path, output: output, settings: settings[app] ?? AppSettings(),
                purpose: purpose, patience: patience, queue: queue,
                heard: { [weak self] in self?.heard(app) }, silent: { [weak self] in self?.wentSilent(app) })
        } catch {
            // Without a meter the app still plays as it should.
            if purpose != .meter { suspend(app, String(describing: error)) }
            return false
        }
        if purpose == .play {
            // An app stays silent while its tap is set up but not running. Look once, and step aside if so.
            queue.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, let tap = paths[app], !tap.isRunning, isPlaying(app) else { return }
                remove(app)
                suspend(app, "Its sound could not be started on \(output.name).")
            }
        }
        return true
    }

    private func isPlaying(_ app: String) -> Bool {
        readApps().contains { $0.id == app && $0.playing }
    }

    private func heard(_ app: String) {
        guard running, let tap = paths[app] else { return }
        switch tap.purpose {
        case .checkAccess, .meter:
            guard !hasAccess else { return }
            hasAccess = true
            onEvent(.allowed)
            for (id, tap) in paths where tap.purpose == .checkAccess {
                tap.stop()
                paths[id] = nil
                rebuilds.reset(id)
            }
            reconcile()
        case .wait:
            tap.stop()
            paths[app] = nil
            reconcile()
        case .play:
            // Sound right after a new tap means that the app had been playing all along.
            let now = ProcessInfo.processInfo.systemUptime
            if tap.patience > SilencePlan.first, now - tap.started < 1 { onEvent(.recovered(app: app)) }
        }
    }

    /// The app's tap has delivered nothing but zeros for a while.
    private func wentSilent(_ app: String) {
        guard running, let tap = paths[app], tap.purpose == .play,
              settings[app]?.isSilent != true, isPlaying(app),
              let output = OutputDevice.all().first(where: { $0.uid == tap.path.device.uid }) else { return }
        // When refused, the tap reports again once the silence has doubled.
        guard rebuilds.allow(app, for: "silence", now: ProcessInfo.processInfo.systemUptime) else { return }
        let plan = SilencePlan.next(hasHeardSound: tap.hasHeardSound, patience: tap.patience)
        let path = tap.path
        tap.stop()
        paths[app] = nil
        timed { [self] in
            switch plan {
            case .newTap(let patience):
                _ = build(path, output, .play, patience: patience)
            case .listen:
                if build(path, output, .wait, patience: SilencePlan.last) { onEvent(.waitingForSound(app: app)) }
            }
        }
    }

    private func remove(_ app: String) {
        quietSince[app] = nil
        guard let tap = paths.removeValue(forKey: app) else { return }
        tap.stop()
        if tap.purpose == .play || tap.purpose == .wait { onEvent(.stopped(app: app)) }
    }

    private func suspend(_ app: String, _ reason: String) {
        suspended.insert(app)
        onEvent(.suspended(app: app, reason: reason))
    }

    private func resume(_ app: String) {
        if suspended.remove(app) != nil { rebuilds.reset(app) }
    }

    // MARK: - Listening

    private func addSystemListeners() {
        guard systemListeners.isEmpty else { return }
        restartListener = Listener(.system, kAudioHardwarePropertyServiceRestarted, on: queue) { [weak self] in self?.serviceRestarted() }
        systemListeners = [
            kAudioHardwarePropertyProcessObjectList,
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
        ].map { selector in
            Listener(.system, selector, on: queue) { [weak self] in self?.scheduleReconcile() }
        }
    }

    private func listen(to apps: [Planner.App], _ outputs: [OutputDevice]) {
        let watched = Set(apps.filter { settings[$0.id] != nil || paths[$0.id] != nil }.flatMap(\.processes))
        processListeners = processListeners.filter { watched.contains($0.key) }
        for id in watched where processListeners[id] == nil {
            // On macOS 26 IsRunningOutput changes without a notification, but IsRunning does notify.
            processListeners[id] = Listener(id, kAudioProcessPropertyIsRunning, on: queue) { [weak self] in self?.scheduleReconcile() }
        }
        let present = Set(outputs.map(\.id))
        deviceListeners = deviceListeners.filter { present.contains($0.key) }
        for id in present where deviceListeners[id] == nil {
            deviceListeners[id] = Listener(id, kAudioDevicePropertyNominalSampleRate, on: queue) { [weak self] in self?.scheduleReconcile() }
        }
    }

    private func removeListeners() {
        restartListener = nil
        systemListeners = []
        processListeners = [:]
        deviceListeners = [:]
    }

    /// coreaudiod went away and came back. Every object it gave us is gone.
    private func serviceRestarted() {
        guard running else { return }
        onEvent(.coreAudioRestarted)
        for listener in Array(processListeners.values) + Array(deviceListeners.values) { listener.forget() }
        processListeners = [:]
        deviceListeners = [:]
        for tap in paths.values { tap.abandon() }
        paths = [:]
        quietSince = [:]
        processes.forget()
        // Give it a moment. The rebuild guard stops us if it keeps restarting.
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.scheduleReconcile() }
    }

    /// Core Audio calls can hang when coreaudiod does. They run here, never on the main thread, and
    /// the interface is told if they take too long.
    private func timed(_ work: () -> Void) {
        let late = Late()
        let mayAsk = !hasAccess
        let alarm = DispatchWorkItem { [onEvent] in
            late.mark()
            onEvent(mayAsk ? .waitingForPermission : .coreAudioNotAnswering)
        }
        watch.asyncAfter(deadline: .now() + Self.answerTime, execute: alarm)
        work()
        alarm.cancel()
        if late.isMarked, !mayAsk { onEvent(.coreAudioAnsweringAgain) }
    }

    private final class Late {
        private let lock = NSLock()
        private var marked = false
        func mark() { lock.withLock { marked = true } }
        var isMarked: Bool { lock.withLock { marked } }
    }
}
