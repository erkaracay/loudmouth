import Foundation

/// The volume of alert sounds. macOS offers it to scripts only, so this runs a short script,
/// when the panel opens and when the slider is let go. It needs no permission.
enum AlertVolume {
    private static let queue = DispatchQueue(label: "loudmouth.alerts", qos: .userInitiated)

    static func read(_ completion: @escaping (Float?) -> Void) {
        queue.async {
            let answer = run("alert volume of (get volume settings)").flatMap(Float.init)
            DispatchQueue.main.async { completion(answer.map { $0 / 100 }) }
        }
    }

    static func set(_ volume: Float) {
        queue.async { _ = run("set volume alert volume \(Int((volume * 100).rounded()))") }
    }

    private static func run(_ script: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
