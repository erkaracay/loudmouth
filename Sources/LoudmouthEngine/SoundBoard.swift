import AudioToolbox
import CoreAudio
import Foundation

/// Everything the panel shows about the Mac's sound.
public struct SoundState: Equatable {
    public struct App: Equatable, Identifiable {
        public var id: String
        public var name: String
        public var path: String?
        public var playing: Bool

        public init(id: String, name: String, path: String? = nil, playing: Bool) {
            self.id = id
            self.name = name
            self.path = path
            self.playing = playing
        }
    }

    public struct Device: Equatable, Identifiable {
        public var id: String
        public var name: String
        public var kind: String
        /// Nil when the device has no volume of its own, as with many displays.
        public var volume: Float?
        public var muted: Bool?

        public init(id: String, name: String, kind: String, volume: Float? = nil, muted: Bool? = nil) {
            self.id = id
            self.name = name
            self.kind = kind
            self.volume = volume
            self.muted = muted
        }
    }

    public var apps: [App] = []
    public var outputs: [Device] = []
    public var inputs: [Device] = []
    public var output: String?
    public var input: String?
    public var effects: String?

    public init() {}
}

/// Reads and changes the Mac's own sound settings for the panel.
///
/// It listens only between `open` and `close`, so a closed panel costs nothing.
public final class SoundBoard {
    public enum Direction { case output, input }
    public enum Role { case output, input, effects }

    private let queue: DispatchQueue

    // Everything below is used on `queue` only.
    private let processes = ProcessList()
    private var onChange: ((SoundState) -> Void)?
    private var systemListeners: [Listener] = []
    private var processListeners: [AudioObjectID: Listener] = [:]
    private var deviceListeners: [AudioObjectID: [Listener]] = [:]
    private var pending = false

    public init(engine: AudioEngine) { queue = engine.queue }

    /// - Parameter onChange: called on a background queue, first with the current state.
    public func open(_ onChange: @escaping (SoundState) -> Void) {
        queue.async { [self] in
            self.onChange = onChange
            listen()
            report()
        }
    }

    public func close() {
        queue.async { [self] in
            onChange = nil
            systemListeners = []
            processListeners = [:]
            deviceListeners = [:]
        }
    }

    /// Reads once, without listening.
    public func read(_ completion: @escaping (SoundState) -> Void) {
        queue.async { [self] in completion(current()) }
    }

    public func setVolume(_ volume: Float, of uid: String, _ direction: Direction) {
        queue.async {
            guard let id = Self.device(uid) else { return }
            try? id.write(Self.volume, direction.scope, to: min(max(volume, 0), 1))
        }
    }

    public func setMuted(_ muted: Bool, of uid: String, _ direction: Direction) {
        queue.async {
            guard let id = Self.device(uid) else { return }
            try? id.write(kAudioDevicePropertyMute, direction.scope, to: UInt32(muted ? 1 : 0))
        }
    }

    public func choose(_ uid: String, for role: Role) {
        queue.async {
            guard let id = Self.device(uid) else { return }
            try? AudioObjectID.system.write(role.selector, to: id)
        }
    }

    // MARK: - Reading

    /// The one macOS shows in the menu bar. It works for devices with separate left and right volumes too.
    private static let volume = AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)

    private func listen() {
        guard systemListeners.isEmpty else { return }
        systemListeners = [
            kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDevices,
            Role.output.selector, Role.input.selector, Role.effects.selector,
        ].map { Listener(.system, $0, on: queue) { [weak self] in self?.changed() } }
    }

    private func changed() {
        guard onChange != nil, !pending else { return }
        pending = true
        queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.pending = false
            self?.report()
        }
    }

    private func report() {
        guard let onChange else { return }
        let ids = (try? AudioObjectID.system.readArray(kAudioHardwarePropertyDevices, of: AudioObjectID(0))) ?? []
        let known = processes.read()
        let watched = Set(known.map(\.id))
        processListeners = processListeners.filter { watched.contains($0.key) }
        for id in watched where processListeners[id] == nil {
            processListeners[id] = Listener(id, kAudioProcessPropertyIsRunning, on: queue) { [weak self] in self?.changed() }
        }
        deviceListeners = deviceListeners.filter { ids.contains($0.key) }
        for id in ids where deviceListeners[id] == nil {
            deviceListeners[id] = [Direction.output, .input].filter { id.channelCount($0.scope) > 0 }.flatMap { direction in
                [Self.volume, kAudioDevicePropertyMute].map { selector in
                    Listener(id, selector, direction.scope, on: queue) { [weak self] in self?.changed() }
                }
            }
        }
        onChange(current(known, ids))
    }

    private func current() -> SoundState {
        current(processes.read(), (try? AudioObjectID.system.readArray(kAudioHardwarePropertyDevices, of: AudioObjectID(0))) ?? [])
    }

    private func current(_ known: [AudioProcess], _ ids: [AudioObjectID]) -> SoundState {
        var state = SoundState()
        for process in known where !process.owner.isSystemService {
            if let i = state.apps.firstIndex(where: { $0.id == process.owner.id }) {
                state.apps[i].playing = state.apps[i].playing || process.playing
            } else {
                state.apps.append(.init(id: process.owner.id, name: process.owner.name, path: process.owner.appPath, playing: process.playing))
            }
        }
        state.outputs = ids.compactMap { Self.describe($0, .output) }
        state.inputs = ids.compactMap { Self.describe($0, .input) }
        state.output = Self.uid(of: .output)
        state.input = Self.uid(of: .input)
        state.effects = Self.uid(of: .effects)
        return state
    }

    private static func uid(of role: Role) -> String? {
        guard let id = try? AudioObjectID.system.read(role.selector, initial: AudioObjectID(0)), id != 0 else { return nil }
        return try? id.readString(kAudioDevicePropertyDeviceUID)
    }

    private static func device(_ uid: String) -> AudioObjectID? {
        let ids = (try? AudioObjectID.system.readArray(kAudioHardwarePropertyDevices, of: AudioObjectID(0))) ?? []
        return ids.first { (try? $0.readString(kAudioDevicePropertyDeviceUID)) == uid }
    }

    private static func describe(_ id: AudioObjectID, _ direction: Direction) -> SoundState.Device? {
        guard id.channelCount(direction.scope) > 0,
              let uid = try? id.readString(kAudioDevicePropertyDeviceUID), !uid.isEmpty, !uid.hasPrefix(OutputDevice.ownPrefix),
              ((try? id.read(kAudioDevicePropertyIsHidden, initial: UInt32(0))) ?? 0) == 0 else { return nil }
        var device = SoundState.Device(id: uid, name: (try? id.readString(kAudioObjectPropertyName)) ?? uid,
                                       kind: kind((try? id.read(kAudioDevicePropertyTransportType, initial: UInt32(0))) ?? 0))
        if id.canSet(volume, direction.scope) { device.volume = try? id.read(volume, direction.scope, initial: Float32(0)) }
        if id.canSet(kAudioDevicePropertyMute, direction.scope) {
            device.muted = (try? id.read(kAudioDevicePropertyMute, direction.scope, initial: UInt32(0))).map { $0 != 0 }
        }
        return device
    }

    private static func kind(_ transport: UInt32) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: "Built-in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth"
        case kAudioDeviceTransportTypeUSB: "USB"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "Display"
        case kAudioDeviceTransportTypeThunderbolt: "Thunderbolt"
        case kAudioDeviceTransportTypeAirPlay: "AirPlay"
        case kAudioDeviceTransportTypeAggregate: "Combined"
        case kAudioDeviceTransportTypeVirtual: "Virtual"
        default: ""
        }
    }
}

extension SoundBoard.Direction {
    var scope: AudioObjectPropertyScope { self == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput }
}

extension SoundBoard.Role {
    var selector: AudioObjectPropertySelector {
        switch self {
        case .output: kAudioHardwarePropertyDefaultOutputDevice
        case .input: kAudioHardwarePropertyDefaultInputDevice
        case .effects: kAudioHardwarePropertyDefaultSystemOutputDevice
        }
    }
}
