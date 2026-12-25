import CoreAudio
import Foundation

struct HALError: Error, CustomStringConvertible {
    let status: OSStatus
    let what: String

    var description: String {
        let bytes = withUnsafeBytes(of: status.bigEndian) { Array($0) }
        let code = bytes.allSatisfy { (32..<127).contains($0) } ? "'" + String(decoding: bytes, as: UTF8.self) + "'" : "\(status)"
        return "\(what) failed (\(code))"
    }
}

func check(_ status: OSStatus, _ what: String) throws {
    guard status == noErr else { throw HALError(status: status, what: what) }
}

extension AudioObjectPropertyAddress {
    init(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        self.init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    /// For plain values such as numbers and format structs.
    func read<T>(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                 initial: T) throws -> T {
        var address = AudioObjectPropertyAddress(selector, scope)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        try check(withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, $0)
        }, "Reading property \(selector)")
        return value
    }

    func write<T>(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                  to value: T) throws {
        var address = AudioObjectPropertyAddress(selector, scope)
        try check(withUnsafePointer(to: value) {
            AudioObjectSetPropertyData(self, &address, 0, nil, UInt32(MemoryLayout<T>.size), $0)
        }, "Setting property \(selector)")
    }

    func canSet(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Bool {
        var address = AudioObjectPropertyAddress(selector, scope)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(self, &address)
            && AudioObjectIsPropertySettable(self, &address, &settable) == noErr && settable.boolValue
    }

    func readArray<T>(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                      of filler: T) throws -> [T] {
        var address = AudioObjectPropertyAddress(selector, scope)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size), "Reading the size of \(selector)")
        var values = [T](repeating: filler, count: Int(size) / MemoryLayout<T>.stride)
        guard !values.isEmpty else { return [] }
        try check(values.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, $0.baseAddress!)
        }, "Reading property \(selector)")
        return Array(values.prefix(Int(size) / MemoryLayout<T>.stride))
    }

    func readString(_ selector: AudioObjectPropertySelector) throws -> String {
        let value = try read(selector, initial: Unmanaged<CFString>?.none)
        return (value?.takeRetainedValue()).map { $0 as String } ?? ""
    }

    func channelCount(_ scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}

/// A property listener that is removed when it is released.
final class Listener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let queue: DispatchQueue
    private let block: AudioObjectPropertyListenerBlock
    private var installed = false

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
         on queue: DispatchQueue, _ action: @escaping () -> Void) {
        self.object = object
        self.address = AudioObjectPropertyAddress(selector, scope)
        self.queue = queue
        self.block = { _, _ in action() }
        installed = AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr
    }

    /// The object no longer exists, so there is nothing to remove.
    func forget() { installed = false }

    deinit {
        if installed { AudioObjectRemovePropertyListenerBlock(object, &address, queue, block) }
    }
}
