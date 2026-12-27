import AppKit
import LoudmouthEngine
import Observation

/// What the panel and the settings show, and what happens when a control is used. Main thread only.
@Observable
final class Model {
    enum Access { case unknown, waiting, allowed, blocked }

    struct Row: Identifiable, Equatable {
        var id: String
        var name: String
        var path: String?
        var playing: Bool
        var saved: SavedApp
    }

    struct Group: Identifiable, Equatable {
        var device: SoundState.Device
        var rows: [Row]
        var id: String { device.id }
    }

    private(set) var state = SoundState()
    private(set) var saved: Saved
    private(set) var limiting: Set<String> = []
    private(set) var suspended: [String: String] = [:]
    private(set) var access = Access.unknown
    private(set) var notAnswering = false
    private(set) var alertVolume: Float?
    private(set) var alertsMuted = false
    var notice: String?
    /// The app whose EQ is open. It stays open the next time.
    var editing: String? {
        get { saved.openApp }
        set { change { $0.openApp = newValue } }
    }
    /// Processing is off because Loudmouth crashed twice in a short time.
    private(set) var safeMode = false

    /// Called before the panel changes its height with a movement.
    @ObservationIgnored var makeRoom: () -> Void = {}

    @ObservationIgnored private let store: SavedStore
    @ObservationIgnored private var engine: AudioEngine?
    @ObservationIgnored private var board: SoundBoard?
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored let meters = Meters()
    @ObservationIgnored let updates = Updates()
    @ObservationIgnored private var meterTimer: Timer?
    @ObservationIgnored private var metered: Set<String> = []
    @ObservationIgnored private var waitingForReport = false
    @ObservationIgnored private var limited: [String: Date] = [:]
    /// Volumes moved here a moment ago. macOS reports them back late, which would make the handle jump.
    @ObservationIgnored private var moved: [String: (volume: Float, at: Date)] = [:]
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var accessChecked = false
    @ObservationIgnored private var lastAnswer: Permission?
    @ObservationIgnored private let live: Bool

    init(store: SavedStore, live: Bool = true) {
        self.store = store
        self.live = live
        saved = store.value
        if saved.accessWorked { access = .allowed }
    }

    // MARK: - Running

    func start(safeMode: Bool) {
        self.safeMode = safeMode
        let engine = AudioEngine { [weak self] event in DispatchQueue.main.async { self?.handle(event) } }
        self.engine = engine
        board = SoundBoard(engine: engine)
        if !safeMode { startProcessing() }
    }

    func startProcessing() {
        safeMode = false
        engine?.start()
        for (id, app) in saved.apps { engine?.set(saved.engineSettings(for: app), for: id) }
    }

    /// False when Core Audio did not answer in time.
    @discardableResult
    func stop() -> Bool {
        store.flush()
        return engine?.stop() ?? true
    }

    private func handle(_ event: AudioEngine.Event) {
        Log.write("\(event)")
        switch event {
        case .started(let app, _):
            suspended[app] = nil
        case .stopped, .recovered, .waitingForSound, .coreAudioRestarted:
            break
        case .suspended(let app, let reason):
            suspended[app] = reason
        case .nothingHeard:
            checkAccess { [weak self] in
                guard let self else { return }
                // Without an answer from macOS, an app that has never been heard is the best sign there is.
                if !saved.accessWorked { access = .blocked }
            }
        case .waitingForPermission:
            access = .waiting
        case .allowed:
            access = .allowed
            change { $0.accessWorked = true }
            chooseMeters()
        case .coreAudioNotAnswering:
            notAnswering = true
        case .coreAudioAnsweringAgain:
            notAnswering = false
        }
    }

    /// The permission can be gone although it worked before, such as after an update that is signed differently.
    private func checkAccess(otherwise: @escaping () -> Void = {}) {
        guard live else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Permission.read()
            DispatchQueue.main.async {
                guard let self else { return }
                if let found, found != self.lastAnswer {
                    self.lastAnswer = found
                    Log.write("audio permission: \(found)")
                }
                switch found {
                case .allowed: self.access = .allowed
                case .denied: self.access = .blocked
                case .notAsked: if self.access != .waiting { self.access = .unknown }
                case nil: otherwise()
                }
                self.accessChecked = true
                self.chooseMeters()
            }
        }
    }

    // MARK: - The panel

    func panelOpened() {
        isOpen = true
        notice = nil
        order = []
        accessChecked = false
        checkAccess()
        board?.open { [weak self] state in DispatchQueue.main.async { self?.update(state) } }
        AlertVolume.read { [weak self] in self?.alertVolume = $0 }
        // Only while the panel is open, for the levels and the word "Limiting".
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.readLevels() }
        meterTimer?.tolerance = 0.01
    }

    func panelClosed() {
        isOpen = false
        board?.close()
        meterTimer?.invalidate()
        meterTimer = nil
        chooseMeters()
        meters.clear()
        limited = [:]
        limiting = []
        if let output { change { $0.lastOutput = .init(id: output.id, name: output.name) } }
        // Apps that were only looked at do not need a place in the settings.
        change { saved in saved.apps = saved.apps.filter { !$0.value.isUntouched } }
    }

    /// Asks for levels only once macOS has let Loudmouth hear an app, so opening the panel never brings up the question.
    private func chooseMeters() {
        let wanted = isOpen && accessChecked && access == .allowed ? Set(rows.filter(\.playing).map(\.id)) : []
        guard wanted != metered else { return }
        metered = wanted
        engine?.meter(wanted)
    }

    private func readLevels() {
        guard !waitingForReport, !metered.isEmpty || !meters.areEmpty else { return }
        waitingForReport = true
        engine?.report { [weak self] reports in
            DispatchQueue.main.async { self?.show(reports) }
        }
    }

    private func show(_ reports: [AudioEngine.PathReport]) {
        waitingForReport = false
        guard isOpen else { return }
        var levels: [String: Float] = [:]
        let now = Date()
        for report in reports {
            levels[report.app] = report.peak
            levels[Meters.device(report.device)] = max(levels[Meters.device(report.device)] ?? 0, report.peak)
            if report.limiterGain < 0.9 { limited[report.app] = now }
        }
        meters.show(levels)
        // A word that came and went with each beat would be hard to read.
        limited = limited.filter { now.timeIntervalSince($0.value) < 1 }
        let words = Set(limited.keys)
        if words != limiting { limiting = words }
    }

    func update(_ new: SoundState) {
        var new = new
        func keepMoved(_ devices: inout [SoundState.Device], _ side: String) {
            for i in devices.indices {
                if let move = moved[side + devices[i].id], move.at.timeIntervalSinceNow > -0.4 { devices[i].volume = move.volume }
            }
        }
        keepMoved(&new.outputs, "out ")
        keepMoved(&new.inputs, "in ")
        let before = state.outputs.first { $0.id == state.output }.map { Saved.SoundName(id: $0.id, name: $0.name) } ?? saved.lastOutput
        if let before, !new.outputs.contains(where: { $0.id == before.id }),
           let now = new.outputs.first(where: { $0.id == new.output }) {
            notice = "\(before.name) disconnected. Output moved to \(now.name)."
            change { $0.lastOutput = .init(id: now.id, name: now.name) }
        }
        for app in new.apps.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) where !order.contains(app.id) {
            order.append(app.id)
        }
        if new != state { state = new }
        chooseMeters()
    }

    var output: SoundState.Device? { state.outputs.first { $0.id == state.output } }
    var input: SoundState.Device? { state.inputs.first { $0.id == state.input } }
    var effectsFollowOutput: Bool { state.effects == state.output }
    var effectsDevice: SoundState.Device? { state.outputs.first { $0.id == state.effects } }

    /// Apps that are playing, and apps the user adjusted that are open.
    var rows: [Row] {
        let known = Dictionary(uniqueKeysWithValues: state.apps.map { ($0.id, $0) })
        let ids = order + saved.apps.keys.filter { !order.contains($0) }.sorted()
        return ids.compactMap { id in
            let app = known[id]
            guard let entry = saved.apps[id] ?? app.map({ SavedApp(name: $0.name, path: $0.path) }), !entry.hidden else { return nil }
            guard app?.playing == true || (app != nil && !entry.isUntouched) else { return nil }
            return Row(id: id, name: app?.name ?? entry.name, path: app?.path ?? entry.path, playing: app?.playing ?? false, saved: entry)
        }
    }

    var groups: [Group] {
        guard let output else { return [] }
        let rows = rows
        func home(of row: Row) -> String {
            guard let own = row.saved.device, state.outputs.contains(where: { $0.id == own }) else { return output.id }
            return own
        }
        return ([output] + state.outputs.filter { $0.id != output.id }).compactMap { device in
            let mine = rows.filter { home(of: $0) == device.id }
            return mine.isEmpty ? nil : Group(device: device, rows: mine)
        }
    }

    // MARK: - System rows

    func setVolume(_ volume: Float, of device: SoundState.Device, _ direction: SoundBoard.Direction) {
        moved[(direction == .output ? "out " : "in ") + device.id] = (volume, Date())
        let list = direction == .output ? \SoundState.outputs : \SoundState.inputs
        if let i = state[keyPath: list].firstIndex(where: { $0.id == device.id }) {
            state[keyPath: list][i].volume = volume
            if state[keyPath: list][i].muted == true, volume > 0 { setMuted(false, of: device, direction) }
        }
        board?.setVolume(volume, of: device.id, direction)
    }

    func setMuted(_ muted: Bool, of device: SoundState.Device, _ direction: SoundBoard.Direction) {
        let list = direction == .output ? \SoundState.outputs : \SoundState.inputs
        if let i = state[keyPath: list].firstIndex(where: { $0.id == device.id }) { state[keyPath: list][i].muted = muted }
        board?.setMuted(muted, of: device.id, direction)
    }

    func choose(_ uid: String, for role: SoundBoard.Role) {
        switch role {
        case .output:
            // Alerts that played on the old output move with it.
            if effectsFollowOutput { choose(uid, for: .effects) }
            state.output = uid
            notice = nil
        case .input: state.input = uid
        case .effects: state.effects = uid
        }
        board?.choose(uid, for: role)
    }

    /// - Parameter done: the slider was let go. Only then is it worth a script.
    func setAlertVolume(_ volume: Float, done: Bool) {
        alertVolume = volume
        alertsMuted = false
        if done, live { AlertVolume.set(volume) }
    }

    func toggleAlerts() {
        alertsMuted.toggle()
        if live { AlertVolume.set(alertsMuted ? 0 : alertVolume ?? 1) }
    }

    // MARK: - Apps

    func edit(_ row: Row, _ change: (inout SavedApp) -> Void) {
        var app = saved.apps[row.id] ?? SavedApp(name: row.name, path: row.path)
        change(&app)
        app.name = row.name
        app.path = row.path
        guard app != saved.apps[row.id] else { return }
        self.change { $0.apps[row.id] = app }
        suspended[row.id] = nil  // the engine tries again after a change
        engine?.set(saved.engineSettings(for: app), for: row.id)
    }

    /// - Parameter app: nil closes the one that is open.
    func openEQ(of app: String?) {
        makeRoom()
        Motion.animate { editing = app }
    }

    func retry(_ id: String) {
        suspended[id] = nil
        engine?.retry(id)
    }

    func bands(of row: Row) -> [Float] { row.saved.bands ?? saved.presets.bands(row.saved.preset) }

    /// Tenths of a decibel, within the range of the EQ.
    static func step(_ value: Float) -> Float { min(max((value * 10).rounded() / 10, -12), 12) }

    func setBand(_ index: Int, _ value: Float, of row: Row) {
        let value = Self.step(value)
        var bands = bands(of: row)
        guard bands[index] != value else { return }
        bands[index] = value
        let preset = saved.presets.bands(row.saved.preset)
        edit(row) {
            $0.bands = bands == preset ? nil : bands
            $0.eqOn = true
        }
    }

    func choosePreset(_ name: String, for row: Row) {
        edit(row) {
            $0.preset = name
            $0.bands = nil
            $0.eqOn = true
        }
    }

    func savePreset(_ name: String, for row: Row) {
        let bands = bands(of: row)
        change { $0.presets.save(name, bands) }
        choosePreset(name, for: row)
        applyAll()
    }

    func restorePreset(_ name: String) {
        change { $0.presets.restore(name) }
        applyAll()
    }

    func renamePreset(_ name: String, to new: String) {
        change { saved in
            saved.presets.rename(name, to: new)
            for id in saved.apps.keys where saved.apps[id]?.preset == name { saved.apps[id]?.preset = new }
        }
    }

    /// Apps that used it go back to Flat.
    func deletePreset(_ name: String) {
        change { saved in
            saved.presets.delete(name)
            for id in saved.apps.keys where saved.apps[id]?.preset == name {
                saved.apps[id]?.preset = "Flat"
                saved.apps[id]?.bands = nil
            }
        }
        applyAll()
    }

    // MARK: - Settings

    var savedApps: [(id: String, app: SavedApp)] {
        saved.apps.map { ($0.key, $0.value) }.sorted { $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending }
    }

    func summary(of app: SavedApp) -> String {
        var parts: [String] = []
        if app.muted { parts.append("Muted") } else if app.volume != 1 { parts.append(VolumeScale.text(Double(app.volume))) }
        if app.boost { parts.append("Boost") }
        if app.eqOn, app.bands != nil || app.preset != "Flat" { parts.append(app.bands == nil ? app.preset : app.preset + ", edited") }
        if let device = app.device { parts.append(state.outputs.first { $0.id == device }?.name ?? "Another device") }
        return parts.joined(separator: ", ")
    }

    func setHidden(_ hidden: Bool, _ id: String) { change { $0.apps[id]?.hidden = hidden } }

    func reset(_ id: String) {
        guard let app = saved.apps[id] else { return }
        change { $0.apps[id] = app.hidden ? SavedApp(name: app.name, path: app.path, hidden: true) : nil }
        engine?.set(AppSettings(), for: id)
    }

    func setAppearance(_ appearance: Appearance) { change { $0.appearance = appearance } }
    func setShortcut(_ shortcut: Shortcut?) { change { $0.shortcut = shortcut } }

    func setMaximumBoost(_ maximum: Float) {
        change { $0.maximumBoost = maximum }
        applyAll()
    }

    /// For the settings window, which may be open while the panel is not.
    func refresh() { board?.read { [weak self] state in DispatchQueue.main.async { self?.update(state) } } }

    private func change(_ edit: (inout Saved) -> Void) {
        var new = saved
        edit(&new)
        guard new != saved else { return }
        saved = new
        store.set(new)
    }

    private func applyAll() {
        for (id, app) in saved.apps { engine?.set(saved.engineSettings(for: app), for: id) }
    }
}
