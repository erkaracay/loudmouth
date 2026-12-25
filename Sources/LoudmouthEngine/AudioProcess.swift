import CoreAudio
import Foundation

/// A process that Core Audio knows about, with the app it belongs to.
public struct AudioProcess: Equatable {
    public struct Owner: Equatable {
        /// The bundle identifier, or `proc:name` for a command-line tool.
        public let id: String
        public let name: String
        /// The app, for its icon. Nil for a command-line tool.
        public let appPath: String?
        /// Not an app the user knows, such as the part of macOS that plays alert sounds or another audio app's driver.
        public let isSystemService: Bool
    }

    public let id: AudioObjectID
    public let owner: Owner
    public let playing: Bool
}

/// Reads the process list. Owners are looked up once per process and then remembered.
final class ProcessList {
    private var owners: [AudioObjectID: AudioProcess.Owner?] = [:]

    func read() -> [AudioProcess] {
        let ids = (try? AudioObjectID.system.readArray(kAudioHardwarePropertyProcessObjectList, of: AudioObjectID(0))) ?? []
        owners = owners.filter { ids.contains($0.key) }
        return ids.compactMap { id in
            guard let owner = owner(of: id) else { return nil }
            let playing = (try? id.read(kAudioProcessPropertyIsRunningOutput, initial: UInt32(0))) ?? 0
            return AudioProcess(id: id, owner: owner, playing: playing != 0)
        }
    }

    func forget() { owners = [:] }

    private func owner(of id: AudioObjectID) -> AudioProcess.Owner? {
        if let known = owners[id] { return known }
        let found = Self.findOwner(of: id)
        owners[id] = .some(found)
        return found
    }

    private static func findOwner(of id: AudioObjectID) -> AudioProcess.Owner? {
        guard let pid = try? id.read(kAudioProcessPropertyPID, initial: pid_t(-1)), pid > 0, pid != getpid(),
              let path = path(of: pid) else { return nil }
        if let app = app(in: path) { return app }
        // Safari plays through a system service. macOS knows which app that service works for.
        if path.contains(".xpc/"), let parent = responsible(for: pid), parent != pid, let parentPath = self.path(of: parent),
           let app = app(in: parentPath) {
            return app
        }
        let name = (path as NSString).lastPathComponent
        return AudioProcess.Owner(id: "proc:" + name, name: name, appPath: nil,
                                  isSystemService: ["/System/", "/usr/libexec/", "/usr/sbin/"].contains { path.hasPrefix($0) })
    }

    /// The outermost app on the path, so a browser's helpers count as the browser.
    private static func app(in path: String) -> AudioProcess.Owner? {
        guard let end = path.range(of: ".app/") else { return nil }
        let folder = String(path[..<end.lowerBound]) + ".app"
        let bundle = Bundle(path: folder)
        let fallback = ((folder as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? fallback
        return AudioProcess.Owner(id: bundle?.bundleIdentifier ?? folder, name: name.isEmpty ? fallback : name,
                                  appPath: folder,
                                  isSystemService: isInTheBackground(folder, bundle?.infoDictionary ?? [:]))
    }

    /// Menu bar apps are LSUIElement and do belong in the list.
    static func isInTheBackground(_ folder: String, _ info: [String: Any]) -> Bool {
        if folder.contains("/Library/Audio/Plug-Ins/") { return true }
        let value = info["LSBackgroundOnly"]
        return (value as? Bool) ?? ["1", "YES", "true"].contains(value as? String ?? "")
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Not in the public headers, so it may be missing. Without it such a service is listed under its own name.
    private static func responsible(for pid: pid_t) -> pid_t? {
        typealias Function = @convention(c) (pid_t) -> pid_t
        let anywhere = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(anywhere, "responsibility_get_pid_responsible_for_pid") else { return nil }
        let result = unsafeBitCast(symbol, to: Function.self)(pid)
        return result > 0 ? result : nil
    }
}
