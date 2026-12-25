import LoudmouthDSP

/// What the user chose for one app.
public struct AppSettings: Equatable, Codable {
    /// 1 is 100%, 4 is the loudest boost.
    public var volume: Float
    public var muted: Bool
    public var eqOn: Bool
    /// Ten bands in dB, from 32 Hz to 16 kHz.
    public var bands: [Float]
    /// Raises the quiet parts, at any volume.
    public var boost: Bool
    /// Nil follows the system output.
    public var deviceUID: String?

    public init(volume: Float = 1, muted: Bool = false, eqOn: Bool = true,
                bands: [Float] = Array(repeating: 0, count: 10), boost: Bool = false, deviceUID: String? = nil) {
        self.volume = volume
        self.muted = muted
        self.eqOn = eqOn
        self.bands = bands
        self.boost = boost
        self.deviceUID = deviceUID
    }

    var isSilent: Bool { muted || volume == 0 }

    /// True when the sound itself would come out unchanged.
    var leavesSoundAlone: Bool {
        !muted && volume == 1 && !boost && (!eqOn || bands.allSatisfy { $0 == 0 })
    }

    /// True when there is nothing to do for this app on any device.
    public var isDefault: Bool { leavesSoundAlone && deviceUID == nil }

    var params: lm_params {
        var p = lm_params()
        p.gain = muted ? 0 : volume
        p.eq_on = eqOn
        p.boost = boost
        withUnsafeMutableBytes(of: &p.bands) { raw in
            let out = raw.bindMemory(to: Float.self)
            for i in 0..<out.count { out[i] = i < bands.count ? bands[i] : 0 }
        }
        return p
    }
}
