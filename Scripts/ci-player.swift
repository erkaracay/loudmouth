// Plays for four seconds, lets go of the output for `pause` seconds, then plays again.
import AVFoundation

let pause = Double(CommandLine.arguments.dropFirst().first ?? "30") ?? 30
let engine = AVAudioEngine()
let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
var phase = 0.0
let source = AVAudioSourceNode(format: format) { _, _, frames, list in
    let buffers = UnsafeMutableAudioBufferListPointer(list)
    for i in 0..<Int(frames) {
        let value = Float(0.25 * sin(phase))
        phase += 2 * .pi * 440 / 48000
        for buffer in buffers { buffer.mData!.assumingMemoryBound(to: Float.self)[i] = value }
    }
    return noErr
}
engine.attach(source)
engine.connect(source, to: engine.mainMixerNode, format: format)
for _ in 0..<2 {
    try engine.start()
    print("playing")
    Thread.sleep(forTimeInterval: 4)
    engine.stop()
    print("stopped")
    Thread.sleep(forTimeInterval: pause)
}
