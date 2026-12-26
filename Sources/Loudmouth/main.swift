import AppKit

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--preview"), i + 1 < CommandLine.arguments.count {
    app.setActivationPolicy(.prohibited)
    Preview.run(CommandLine.arguments[i + 1])
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "--meters"), i + 1 < CommandLine.arguments.count, let seconds = Double(CommandLine.arguments[i + 1]) {
    app.setActivationPolicy(.accessory)
    Preview.meters(seconds)
    exit(0)
}
if CommandLine.arguments.contains("--motion") {
    app.setActivationPolicy(.accessory)
    Preview.motion()
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
