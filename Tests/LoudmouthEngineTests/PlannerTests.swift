import XCTest
@testable import LoudmouthEngine

final class PlannerTests: XCTestCase {
    private let headphones = Planner.Device(uid: "xm6", sampleRate: 44100)
    private let speakers = Planner.Device(uid: "mac", sampleRate: 48000)

    private func paths(_ apps: [Planner.App], _ settings: [String: AppSettings], devices: [Planner.Device]? = nil,
                       output: String? = "xm6", lingering: Set<String> = [], suspended: Set<String> = []) -> [Planner.Path] {
        Planner.paths(apps: apps, settings: settings, devices: devices ?? [headphones, speakers],
                      defaultUID: output, lingering: lingering, suspended: suspended)
    }

    private let music = Planner.App(id: "music", processes: [7, 3], playing: true)

    func testAnAppNobodyAdjustedIsLeftAlone() {
        XCTAssertEqual(paths([music], [:]), [])
        XCTAssertEqual(paths([music], ["music": AppSettings()]), [])
        XCTAssertEqual(paths([music], ["music": AppSettings(eqOn: false, bands: Array(repeating: 6, count: 10))]), [])
    }

    func testAnAdjustedAppGetsAPathOnlyWhileItPlays() {
        let settings = ["music": AppSettings(volume: 2)]
        XCTAssertEqual(paths([music], settings), [.init(app: "music", processes: [3, 7], device: headphones)])
        var paused = music
        paused.playing = false
        XCTAssertEqual(paths([paused], settings), [])
        XCTAssertEqual(paths([paused], settings, lingering: ["music"]).count, 1)
        XCTAssertEqual(paths([music], settings, suspended: ["music"]), [])
    }

    func testAnAppFallsBackToTheOutputWhenItsDeviceIsGone() {
        let quiet = ["music": AppSettings(volume: 0.5, deviceUID: "mac")]
        XCTAssertEqual(paths([music], quiet).first?.device, speakers)
        XCTAssertEqual(paths([music], quiet, devices: [headphones]).first?.device, headphones)

        let moved = ["music": AppSettings(deviceUID: "mac")]
        XCTAssertEqual(paths([music], moved).first?.device, speakers)
        XCTAssertEqual(paths([music], moved, devices: [headphones]), [], "Nothing left to change")
        XCTAssertEqual(paths([music], moved, output: "mac"), [], "Already there")
    }

    func testNoOutputMeansNoPath() {
        XCTAssertEqual(paths([music], ["music": AppSettings(volume: 2)], devices: [], output: nil), [])
    }

    func testNothingChangesWhenNothingChanged() {
        let now = [Planner.Path(app: "music", processes: [3, 7], device: headphones)]
        XCTAssertEqual(Planner.changes(from: now, to: now), [])
    }

    func testNewHelpersUpdateTheTapButANewDeviceRebuildsIt() {
        let old = Planner.Path(app: "music", processes: [3], device: headphones)
        var helpers = old
        helpers.processes = [3, 9]
        XCTAssertEqual(Planner.changes(from: [old], to: [helpers]), [.update(helpers)])
        var moved = old
        moved.device = speakers
        XCTAssertEqual(Planner.changes(from: [old], to: [moved]), [.stop("music"), .start(moved)])
        var faster = old
        faster.device.sampleRate = 48000
        XCTAssertEqual(Planner.changes(from: [old], to: [faster]), [.stop("music"), .start(faster)])
        XCTAssertEqual(Planner.changes(from: [old], to: []), [.stop("music")])
    }

    func testAMeterListensOnlyToAppsThatPlayAndMakesWayForAnAdjustment() {
        func metered(_ settings: [String: AppSettings], playing: Bool = true) -> [Planner.Path] {
            Planner.paths(apps: [.init(id: "music", processes: [3], playing: playing)], settings: settings, devices: [headphones],
                          defaultUID: "xm6", lingering: [], suspended: [], metered: ["music"])
        }
        let listening = Planner.Path(app: "music", processes: [3], device: headphones, meterOnly: true)
        XCTAssertEqual(metered([:]), [listening])
        XCTAssertEqual(metered([:], playing: false), [])
        let adjusted = metered(["music": AppSettings(volume: 0.5)])
        XCTAssertEqual(adjusted.map(\.meterOnly), [false])
        XCTAssertEqual(Planner.changes(from: [listening], to: adjusted), [.stop("music"), .start(adjusted[0])])
    }

    func testDriversAndBackgroundPartsAreNotApps() {
        XCTAssertTrue(ProcessList.isInTheBackground("/Library/Audio/Plug-Ins/HAL/ARK.driver/Contents/Resources/ARK.app", [:]))
        XCTAssertTrue(ProcessList.isInTheBackground("/Applications/A.app", ["LSBackgroundOnly": true]))
        XCTAssertFalse(ProcessList.isInTheBackground("/Applications/A.app", ["LSUIElement": true]))
    }
}
