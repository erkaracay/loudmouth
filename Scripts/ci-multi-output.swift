// Makes a Multi-Output device from every real output, as Audio MIDI Setup would.
import CoreAudio
import Foundation

var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                         mElement: kAudioObjectPropertyElementMain)
var size: UInt32 = 0
AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
var ids = [AudioObjectID](repeating: 0, count: Int(size) / 4)
AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids)
let uids: [String] = ids.compactMap { id in
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value?.takeRetainedValue() as String? : nil
}
let layout: [String: Any] = [
    kAudioAggregateDeviceNameKey: "Test Multi-Output",
    kAudioAggregateDeviceUIDKey: "loudmouth-test-multi",
    kAudioAggregateDeviceIsStackedKey: true,
    kAudioAggregateDeviceMainSubDeviceKey: uids[0],
    kAudioAggregateDeviceSubDeviceListKey: uids.map { [kAudioSubDeviceUIDKey: $0] },
]
var device = AudioObjectID(0)
let status = AudioHardwareCreateAggregateDevice(layout as CFDictionary, &device)
print("Multi-Output from \(uids): \(status)")
exit(status == noErr ? 0 : 1)
