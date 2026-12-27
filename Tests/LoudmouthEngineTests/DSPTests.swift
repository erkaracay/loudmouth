import LoudmouthDSP
import XCTest
@testable import LoudmouthEngine

final class DSPTests: XCTestCase {
    private let rate = 48000.0

    private func tone(_ hz: Double, _ level: Float, seconds: Double) -> [Float] {
        (0..<Int(rate * seconds)).map { level * Float(sin(2 * .pi * hz * Double($0) / rate)) }
    }

    private func run(_ dsp: OpaquePointer, _ input: [Float]) -> [Float] {
        var left = [Float](repeating: 0, count: input.count)
        var right = left
        var at = 0
        while at < input.count {
            let n = min(512, input.count - at)
            input.withUnsafeBufferPointer { i in
                left.withUnsafeMutableBufferPointer { l in
                    right.withUnsafeMutableBufferPointer { r in
                        lm_dsp_process(dsp, i.baseAddress! + at, i.baseAddress! + at, 1,
                                       l.baseAddress! + at, r.baseAddress! + at, 1, 1, UInt32(n))
                    }
                }
            }
            at += n
        }
        XCTAssertEqual(left, right)
        return left
    }

    private func make(_ settings: AppSettings) -> OpaquePointer {
        var params = settings.params
        return lm_dsp_create(rate, &params)!
    }

    private func peak(_ x: ArraySlice<Float>) -> Float { x.reduce(0) { max($0, abs($1)) } }

    func testFullVolumeOnlyDelaysTheSound() {
        let dsp = make(AppSettings())
        defer { lm_dsp_destroy(dsp) }
        let input = tone(1000, 0.5, seconds: 0.5)
        let output = run(dsp, input)
        let delay = Int(rate * 0.0015) - 1
        for i in delay..<input.count { XCTAssertEqual(output[i], input[i - delay], accuracy: 1e-6) }
    }

    func testBoostNeverPassesFullScale() {
        let dsp = make(AppSettings(volume: 4, bands: [12, 12, 0, 0, 0, 0, 0, 0, 12, 12]))
        defer { lm_dsp_destroy(dsp) }
        var noise = SystemRandomNumberGenerator()
        let input = (0..<Int(rate * 2)).map { _ in Float.random(in: 0...1, using: &noise) < 0.02 ? Float.random(in: -1...1, using: &noise) : 0.01 }
        XCTAssertLessThanOrEqual(peak(run(dsp, input)[...]), 1)
        XCTAssertLessThan(lm_dsp_read_stats(dsp).reduction, 1)
    }

    func testAQuietAppDoesNotStartLoudAndABoostRampsUp() {
        let quiet = make(AppSettings(volume: 0.1)), loud = make(AppSettings(volume: 4))
        defer { lm_dsp_destroy(quiet); lm_dsp_destroy(loud) }
        let input = tone(1000, 0.2, seconds: 0.5)
        XCTAssertLessThanOrEqual(peak(run(quiet, input)[...]), 0.0201)
        let output = run(loud, input)
        XCTAssertLessThan(peak(output[0..<120]), 0.35)
        XCTAssertEqual(peak(output[(output.count / 2)...]), 0.8, accuracy: 0.01)
    }

    func testMuteIsSilentAndReversible() {
        let dsp = make(AppSettings(muted: true))
        defer { lm_dsp_destroy(dsp) }
        let input = tone(500, 0.5, seconds: 0.5)
        XCTAssertEqual(peak(run(dsp, input)[...]), 0)
        var on = AppSettings().params
        lm_dsp_set(dsp, &on)
        XCTAssertEqual(peak(run(dsp, input)[(input.count / 2)...]), 0.5, accuracy: 0.01)
    }

    func testEachBandReachesItsLevel() {
        for band in 0..<8 {
            var bands = [Float](repeating: 0, count: 10)
            bands[band] = 6
            let dsp = make(AppSettings(bands: bands))
            defer { lm_dsp_destroy(dsp) }
            let hz = [32.0, 64, 125, 250, 500, 1000, 2000, 4000][band]
            let output = run(dsp, tone(hz, 0.25, seconds: 2))
            XCTAssertEqual(peak(output[(output.count / 2)...]), 0.25 * pow(10, 6 / 20), accuracy: 0.01, "\(hz) Hz")
        }
    }

    func testAPresetOnFullScaleSoundIsLimited() {
        let dsp = make(AppSettings(bands: [5, 4.5, 2, 0, -2, 1, 0.5, 2, 4, 4.5]))
        defer { lm_dsp_destroy(dsp) }
        XCTAssertLessThanOrEqual(peak(run(dsp, tone(40, 1, seconds: 1))[...]), 1)
    }

    func testLimitingDeepBassKeepsItsShape() {
        for hz in [35.0, 40, 41, 55, 73] {
            let dsp = make(AppSettings(volume: 1.4))
            defer { lm_dsp_destroy(dsp) }
            let output = run(dsp, tone(hz, 1, seconds: 2)).suffix(Int(rate))
            // What is left after taking the best matching wave away.
            var s = 0.0, c = 0.0, all = 0.0
            for (i, x) in output.enumerated() {
                let angle = 2 * .pi * hz * Double(i) / rate
                s += Double(x) * sin(angle)
                c += Double(x) * cos(angle)
                all += Double(x) * Double(x)
            }
            let wave = (s * s + c * c) * 2 / rate
            XCTAssertLessThan((max(0, all - wave) / wave).squareRoot(), 0.002, "\(hz) Hz")
        }
    }

    func testBoostLiftsQuietSoundMostAndGoesAwayAgain() {
        func gain(_ level: Float) -> Float {
            let dsp = make(AppSettings(boost: true))
            defer { lm_dsp_destroy(dsp) }
            let output = run(dsp, tone(1000, level, seconds: 3))
            return 20 * log10(peak(output[(output.count / 2)...]) / level)
        }
        XCTAssertEqual(gain(0.03), 12, accuracy: 0.5)
        XCTAssertEqual(gain(0.4), 3, accuracy: 0.7)
        XCTAssertLessThan(gain(0.00003), 4)

        let dsp = make(AppSettings(boost: true))
        defer { lm_dsp_destroy(dsp) }
        let input = tone(1000, 0.1, seconds: 2)
        XCTAssertGreaterThan(peak(run(dsp, input)[(input.count / 2)...]), 0.2)
        var off = AppSettings().params
        lm_dsp_set(dsp, &off)
        XCTAssertEqual(peak(run(dsp, input)[(input.count / 2)...]), 0.1, accuracy: 1e-4)
    }

    func testListeningNotesTheLevelWithoutPlaying() {
        let dsp = make(AppSettings())
        defer { lm_dsp_destroy(dsp) }
        lm_dsp_listen(dsp, [0.1, -0.6], [0.2, 0.3], 1, 2)
        XCTAssertEqual(lm_dsp_read_stats(dsp).peak, 0.6)
        XCTAssertEqual(lm_dsp_read_stats(dsp).peak, 0)
    }

    func testBrokenInputStaysHarmless() {
        let dsp = make(AppSettings(volume: 3, bands: [6, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        defer { lm_dsp_destroy(dsp) }
        var input = tone(200, 0.5, seconds: 0.2)
        input[50] = .nan
        input[90] = .infinity
        XCTAssertTrue(run(dsp, input).allSatisfy { $0.isFinite && abs($0) <= 1 })
        var params = lm_params()
        params.gain = .nan
        lm_dsp_set(dsp, &params)
        XCTAssertTrue(run(dsp, input).allSatisfy { $0.isFinite && abs($0) <= 1 })
        XCTAssertNil(lm_dsp_create(0, &params))
    }
}
