// A windowless app that runs the audio engine on its own, so its stability and cost can be
// measured before there is an interface. See Scripts/measure.sh.

import AppKit
import LoudmouthDSP
import LoudmouthEngine

func say(_ text: String) {
    let time = Date().formatted(.iso8601.time(includingFractionalSeconds: true))
    FileHandle.standardOutput.write(Data("\(time) \(text)\n".utf8))
}

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
}

let usage = """
LoudmouthProbe --list
LoudmouthProbe --app <bundle id> [--volume 0-400] [--mute] [--eq "4,3,1,0,-1,0,1,2,3,3"]
               [--boost] [--device <uid>] [--minutes <n>] [--every <seconds>] [--force]
Repeat --app to adjust several apps. The options after an --app belong to it.
With no --app the engine runs with nothing to do.
"""

var chosen: [(app: String, settings: AppSettings)] = []
var minutes: Double?
var every = 60.0
var force = false

var arguments = Array(CommandLine.arguments.dropFirst())
func next(_ option: String) -> String {
    guard !arguments.isEmpty else { fail("\(option) needs a value.\n\n\(usage)") }
    return arguments.removeFirst()
}
func change(_ option: String, _ edit: (inout AppSettings) -> Void) {
    guard !chosen.isEmpty else { fail("\(option) must follow an --app.\n\n\(usage)") }
    edit(&chosen[chosen.count - 1].settings)
}
func number(_ option: String) -> Double {
    let text = next(option)
    guard let value = Double(text), value.isFinite, value >= 0 else { fail("\(option) needs a number, not \(text).") }
    return value
}

while !arguments.isEmpty {
    let option = arguments.removeFirst()
    switch option {
    case "--list":
        let main = OutputDevice.defaultUID()
        print("Devices")
        for device in OutputDevice.all() {
            print("  \(device.uid)  \(device.name), \(Int(device.sampleRate)) Hz\(device.uid == main ? ", current output" : "")")
        }
        print("Apps")
        var seen: [String: (name: String, playing: Bool)] = [:]
        for process in AudioEngine.apps() {
            seen[process.owner.id] = (process.owner.name, process.playing || seen[process.owner.id]?.playing == true)
        }
        for (id, app) in seen.sorted(by: { $0.key < $1.key }) { print("  \(id)  \(app.name)\(app.playing ? ", playing" : "")") }
        exit(0)
    case "--app": chosen.append((next(option), AppSettings()))
    case "--volume":
        let percent = number(option)
        guard percent <= 400 else { fail("--volume goes up to 400.") }
        change(option) { $0.volume = Float(percent / 100) }
    case "--mute": change(option) { $0.muted = true }
    case "--boost": change(option) { $0.boost = true }
    case "--eq":
        let text = next(option)
        let bands = text.split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
        guard bands.count == 10, bands.allSatisfy({ (-12...12).contains($0) }) else { fail("--eq needs ten numbers from -12 to 12.") }
        change(option) { $0.bands = bands }
    case "--device":
        let uid = next(option)
        change(option) { $0.deviceUID = uid }
    case "--minutes": minutes = number(option)
    case "--every": every = max(1, number(option))
    case "--force": force = true
    default: fail("Unknown option \(option).\n\n\(usage)")
    }
}

let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Loudmouth Probe")
var crashGuard = CrashGuard(directory: folder)
let launch = crashGuard.begin()
switch launch {
case .normal: say("start")
case .afterCrash: say("start, after a session that did not quit properly")
case .safeMode: say("start, safe mode: two recent sessions did not quit properly")
}

let engine = AudioEngine { event in say("event \(event)") }
if launch != .safeMode || force {
    engine.start()
    for (app, settings) in chosen { engine.set(settings, for: app) }
} else {
    say("processing is off, pass --force to turn it on")
}

func quit(_ why: String) -> Never {
    let answered = engine.stop()
    crashGuard.end()
    say("quit (\(why))\(answered ? "" : ", Core Audio did not answer")")
    exit(0)
}

var signals: [DispatchSourceSignal] = []
for number in [SIGTERM, SIGINT, SIGHUP] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { quit("signal \(number)") }
    source.resume()
    signals.append(source)
}

// Once a minute by default, for the measurement only. The engine itself has no repeating timer.
var last = (time: ProcessInfo.processInfo.systemUptime, usage: lm_own_usage())
let log = DispatchSource.makeTimerSource(queue: .main)
log.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(Int(every * 80)))
log.setEventHandler {
    let now = (time: ProcessInfo.processInfo.systemUptime, usage: lm_own_usage())
    let elapsed = now.time - last.time
    let cpu = (now.usage.cpu_seconds - last.usage.cpu_seconds) / elapsed * 100
    let wakeups = Double(now.usage.wakeups - last.usage.wakeups) / elapsed
    last = now
    say(String(format: "cpu %.3f%% memory %.1f MB wakeups %.1f/s", cpu, Double(now.usage.memory_bytes) / 1_048_576, wakeups))
    engine.report { paths in
        for path in paths {
            say(String(format: "path %@ on %@ peak %.3f limiter %.2f frames %llu", path.app, path.device, path.peak, path.limiterGain, path.frames))
        }
    }
}
log.resume()

if let minutes {
    DispatchQueue.main.asyncAfter(deadline: .now() + minutes * 60) { quit("time is up") }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.run()
