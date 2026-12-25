import CoreAudio
import Foundation
import LoudmouthDSP

/// One app's audio path: a tap on the app, inside a private device that plays to the real output.
///
/// Everything it creates in Core Audio is private to this process. If Loudmouth goes away for any
/// reason, macOS removes the tap and the app is heard as usual.
final class AppTap {
    enum Purpose {
        /// Listens without silencing the app or playing anything, to see whether macOS lets us hear it.
        case checkAccess
        /// Listens in the same way, until an app that has been silent for a long time is heard again.
        case wait
        /// Listens in the same way, only to show the level while the panel is open.
        case meter
        case play
    }

    private(set) var path: Planner.Path
    let purpose: Purpose
    let started = ProcessInfo.processInfo.systemUptime
    /// Seconds of silence from the start before the engine takes a look.
    let patience: TimeInterval

    private let description: CATapDescription
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var dsp: OpaquePointer?
    private var io: OpaquePointer?

    init(path: Planner.Path, output: OutputDevice, settings: AppSettings, purpose: Purpose, patience: TimeInterval,
         queue: DispatchQueue, heard: @escaping () -> Void, silent: @escaping () -> Void) throws {
        self.path = path
        self.purpose = purpose
        self.patience = patience
        description = CATapDescription(stereoMixdownOfProcesses: path.processes)
        description.uuid = UUID()
        description.name = "Loudmouth"
        description.isPrivate = true
        description.muteBehavior = purpose == .play ? .mutedWhenTapped : .unmuted
        do {
            try build(output: output, settings: settings, queue: queue, heard: heard, silent: silent)
        } catch {
            stop()
            throw error
        }
    }

    deinit { stop() }

    private func build(output: OutputDevice, settings: AppSettings, queue: DispatchQueue,
                       heard: @escaping () -> Void, silent: @escaping () -> Void) throws {
        try check(AudioHardwareCreateProcessTap(description, &tap), "Creating the tap")

        let format = try tap.read(kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32
        else { throw HALError(status: kAudioDeviceUnsupportedFormatError, what: "Reading the tap's format") }

        let tapUID = description.uuid.uuidString
        let layout: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Loudmouth",
            kAudioAggregateDeviceUIDKey: OutputDevice.ownPrefix + tapUID,
            kAudioAggregateDeviceMainSubDeviceKey: output.parts[0],
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: output.mirrored,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: output.parts.enumerated().map { index, uid in
                [kAudioSubDeviceUIDKey: uid, kAudioSubDeviceDriftCompensationKey: index > 0] as [String: Any]
            },
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check(AudioHardwareCreateAggregateDevice(layout as CFDictionary, &device), "Creating the private device")
        try waitUntilReady()

        let rate = try device.read(kAudioDevicePropertyNominalSampleRate, initial: Float64(0))
        var params = settings.params
        guard let dsp = lm_dsp_create(rate, &params) else {
            throw HALError(status: kAudioDeviceUnsupportedFormatError, what: "Starting at \(rate) Hz")
        }
        self.dsp = dsp
        guard let io = lm_io_create(dsp, output.left, output.right, purpose == .play, rate, patience, queue, heard, silent) else {
            throw HALError(status: kAudioHardwareUnspecifiedError, what: "Preparing the audio callback")
        }
        self.io = io
        try check(lm_io_attach(io, device, &proc), "Adding the audio callback")
        guard let proc else { throw HALError(status: kAudioHardwareUnspecifiedError, what: "Adding the audio callback") }
        try check(lm_io_use_only_tap(device, proc), "Leaving the microphone off")
        try check(AudioDeviceStart(device, proc), "Starting")
    }

    /// A new private device can take a moment before its streams appear.
    private func waitUntilReady() throws {
        for _ in 0..<50 {
            if device.channelCount(kAudioObjectPropertyScopeInput) > 0, device.channelCount(kAudioObjectPropertyScopeOutput) > 0 { return }
            usleep(10_000)
        }
        throw HALError(status: kAudioHardwareNotReadyError, what: "Waiting for the private device")
    }

    func apply(_ settings: AppSettings) {
        guard let dsp else { return }
        var params = settings.params
        lm_dsp_set(dsp, &params)
    }

    /// Follows helpers that come and go, without rebuilding anything.
    func follow(_ path: Planner.Path) throws {
        description.processes = path.processes
        var address = AudioObjectPropertyAddress(kAudioTapPropertyDescription)
        var value = Unmanaged.passUnretained(description)
        try check(AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value),
                  "Updating the tap")
        self.path = path
    }

    func readStats() -> lm_stats {
        guard let dsp else { return lm_stats() }
        return lm_dsp_read_stats(dsp)
    }

    var isRunning: Bool { dsp.map { lm_dsp_frames($0) > 0 } ?? false }

    var hasHeardSound: Bool { io.map { lm_io_has_heard($0) } ?? false }
    var isSilent: Bool { io.map { lm_io_is_silent($0) } ?? false }

    func stop() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        device = AudioObjectID(kAudioObjectUnknown)
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        tap = AudioObjectID(kAudioObjectUnknown)
        lm_io_destroy(io)
        io = nil
        lm_dsp_destroy(dsp)
        dsp = nil
    }

    /// For when coreaudiod restarted. The old numbers may now belong to other objects, so none are
    /// touched. The callback's few kilobytes are left behind in case it is still running.
    func abandon() {
        proc = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        io = nil
        dsp = nil
    }
}
