// Plays a tone for some seconds, then does something else for some seconds, and so on.
//
//   Player tone 4 stop 27 tone 4        lets go of the output in between
//   Player tone 5 zeros 95 tone 10      keeps playing, but silence
import AVFoundation

let steps = stride(from: 1, to: CommandLine.arguments.count - 1, by: 2).map {
    (what: CommandLine.arguments[$0], seconds: Double(CommandLine.arguments[$0 + 1])!)
}
let engine = AVAudioEngine()
let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
let level = UnsafeMutablePointer<Float>.allocate(capacity: 1)
level.pointee = 0
var phase = 0.0
let source = AVAudioSourceNode(format: format) { _, _, frames, list in
    let buffers = UnsafeMutableAudioBufferListPointer(list)
    for i in 0..<Int(frames) {
        let value = level.pointee * Float(sin(phase))
        phase += 2 * .pi * 440 / 48000
        for buffer in buffers { buffer.mData!.assumingMemoryBound(to: Float.self)[i] = value }
    }
    return noErr
}
engine.attach(source)
engine.connect(source, to: engine.mainMixerNode, format: format)
for step in steps {
    level.pointee = step.what == "tone" ? 0.25 : 0
    if step.what == "stop" { engine.stop() } else if !engine.isRunning { try engine.start() }
    Thread.sleep(forTimeInterval: step.seconds)
}
