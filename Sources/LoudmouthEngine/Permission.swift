import Foundation

/// Whether macOS lets this app hear other apps. Asking here never brings up the question.
///
/// macOS has no public way to find out. A tap without permission delivers silence, which is also
/// what a quiet app sounds like. If the function is ever gone, the answer is nil and Loudmouth goes
/// by what it hears.
public enum Permission {
    case allowed, denied, notAsked

    public static func read() -> Permission? {
        typealias Function = @convention(c) (CFString, CFDictionary?) -> Int
        guard let library = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY),
              let symbol = dlsym(library, "TCCAccessPreflight") else { return nil }
        switch unsafeBitCast(symbol, to: Function.self)("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .allowed
        case 1: return .denied
        case 2: return .notAsked
        default: return nil
        }
    }
}
