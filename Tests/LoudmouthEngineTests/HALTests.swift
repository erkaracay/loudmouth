import XCTest
@testable import LoudmouthEngine

/// These need no permission and make no sound, so they also run on a build machine.
final class HALTests: XCTestCase {
    func testReadingDevicesAndAppsDoesNotFail() {
        for device in OutputDevice.all() {
            XCTAssertFalse(device.uid.isEmpty)
            XCTAssertGreaterThan(device.sampleRate, 0)
        }
        XCTAssertFalse(AudioEngine.apps().contains { $0.owner.id.isEmpty })
    }

    func testAnEngineWithNothingToDoStaysQuietAndStops() {
        let engine = AudioEngine { XCTFail("Unexpected event: \($0)") }
        engine.start()
        engine.set(AppSettings(volume: 2), for: "not.running")
        engine.set(AppSettings(), for: "not.running")
        Thread.sleep(forTimeInterval: 0.5)
        let empty = expectation(description: "no paths")
        engine.report { paths in
            XCTAssertTrue(paths.isEmpty)
            empty.fulfill()
        }
        wait(for: [empty], timeout: 5)
        XCTAssertTrue(engine.stop())
    }

    func testMacOSStillSaysWhetherWeMayListen() {
        XCTAssertNotNil(Permission.read())
    }
}
