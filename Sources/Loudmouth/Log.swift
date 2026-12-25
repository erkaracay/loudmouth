import Foundation

/// The last day or so of what the engine did, in ~/Library/Logs/Loudmouth.log. It holds app and
/// device names and times, never sound, and it is not sent anywhere.
enum Log {
    private static let queue = DispatchQueue(label: "loudmouth.log", qos: .utility)
    private static let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/Loudmouth.log")
    private static let limit = 256 * 1024
    private static let clock = {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return clock
    }()
    static var isOn = false

    static func write(_ line: String) {
        guard isOn else { return }
        let time = Date()
        queue.async {
            let text = clock.string(from: time) + " " + line + "\n"
            if let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, size > limit {
                let old = url.appendingPathExtension("old")
                try? FileManager.default.removeItem(at: old)
                try? FileManager.default.moveItem(at: url, to: old)
            }
            if let file = try? FileHandle(forWritingTo: url) {
                _ = try? file.seekToEnd()
                try? file.write(contentsOf: Data(text.utf8))
                try? file.close()
            } else {
                try? Data(text.utf8).write(to: url)
            }
        }
    }

    /// Waits until everything is written.
    static func finish() { queue.sync {} }
}
