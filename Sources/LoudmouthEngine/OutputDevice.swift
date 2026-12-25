import CoreAudio
import Foundation

public struct OutputDevice: Equatable {
    public let id: AudioObjectID
    public let uid: String
    public let name: String
    public let sampleRate: Double
    /// Output channels for left and right, counted from 0. Equal on a mono device.
    let left: UInt32
    let right: UInt32
    /// The devices to play through. More than one for a Multi-Output or aggregate device, which
    /// cannot itself go inside the private device we build.
    let parts: [String]
    let mirrored: Bool

    /// Our own private devices start with this.
    static let ownPrefix = "loudmouth."

    init?(_ id: AudioObjectID) {
        let channels = id.channelCount(kAudioObjectPropertyScopeOutput)
        guard channels > 0,
              let uid = try? id.readString(kAudioDevicePropertyDeviceUID), !uid.isEmpty, !uid.hasPrefix(Self.ownPrefix),
              let rate = try? id.read(kAudioDevicePropertyNominalSampleRate, initial: Float64(0)), rate > 0
        else { return nil }
        self.id = id
        self.uid = uid
        self.name = (try? id.readString(kAudioObjectPropertyName)) ?? uid
        self.sampleRate = rate
        let own = Self.composition(of: id)
        parts = own?.parts ?? [uid]
        mirrored = own?.mirrored ?? false
        let pair = (try? id.readArray(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput, of: UInt32(0))) ?? []
        if channels == 1 {
            left = 0
            right = 0
        } else if pair.count == 2, pair.allSatisfy({ (1...UInt32(channels)).contains($0) }) {
            left = pair[0] - 1
            right = pair[1] - 1
        } else {
            left = 0
            right = 1
        }
    }

    private static func composition(of id: AudioObjectID) -> (parts: [String], mirrored: Bool)? {
        guard let kind = try? id.read(kAudioDevicePropertyTransportType, initial: UInt32(0)), kind == kAudioDeviceTransportTypeAggregate,
              let raw = try? id.read(kAudioAggregateDevicePropertyComposition, initial: Unmanaged<CFDictionary>?.none),
              let layout = raw.takeRetainedValue() as? [String: Any] else { return nil }
        let list = layout[kAudioAggregateDeviceSubDeviceListKey] as? [[String: Any]] ?? []
        let parts = list.compactMap { $0[kAudioSubDeviceUIDKey] as? String }
        guard !parts.isEmpty else { return nil }
        return (parts, (layout[kAudioAggregateDeviceIsStackedKey] as? NSNumber)?.boolValue ?? false)
    }

    public static func all() -> [OutputDevice] {
        let ids = (try? AudioObjectID.system.readArray(kAudioHardwarePropertyDevices, of: AudioObjectID(0))) ?? []
        return ids.compactMap { OutputDevice($0) }
    }

    public static func defaultUID() -> String? {
        guard let id = try? AudioObjectID.system.read(kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(0)), id != 0
        else { return nil }
        return try? id.readString(kAudioDevicePropertyDeviceUID)
    }
}
