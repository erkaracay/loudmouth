import XCTest
@testable import LoudmouthEngine

final class GuardTests: XCTestCase {
    func testRebuildsStopAtTheLimitAndStartAgainLater() {
        var rebuilds = RebuildGuard()
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 0))
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 1))
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 2))
        XCTAssertFalse(rebuilds.allow("a", for: "speakers", now: 3))
        XCTAssertTrue(rebuilds.allow("b", for: "speakers", now: 3), "One app's trouble must not stop another")
        XCTAssertFalse(rebuilds.allow("a", for: "speakers", now: 29))
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 31))
    }

    func testResetForgetsEarlierRebuilds() {
        var rebuilds = RebuildGuard(limit: 1)
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 0))
        XCTAssertFalse(rebuilds.allow("a", for: "speakers", now: 1))
        rebuilds.reset("a")
        XCTAssertTrue(rebuilds.allow("a", for: "speakers", now: 1))
    }

    func testGoingBackAndForthBetweenTwoOutputsIsNotALoop() {
        var rebuilds = RebuildGuard()
        for i in 0..<6 {
            XCTAssertTrue(rebuilds.allow("a", for: i % 2 == 0 ? "speakers" : "headphones", now: Double(i)))
        }
        XCTAssertFalse(rebuilds.allow("a", for: "speakers", now: 6))
    }

    func testASilentAppGetsAFewNewTapsAndIsThenLeftAlone() {
        var plan = SilencePlan.next(hasHeardSound: true, patience: 1)
        var waits: [TimeInterval] = []
        while case .newTap(let patience) = plan {
            waits.append(patience)
            plan = SilencePlan.next(hasHeardSound: false, patience: patience)
        }
        XCTAssertEqual(waits, [4, 16, 64])
        XCTAssertEqual(plan, .listen)
    }

    private let boot = Date(timeIntervalSince1970: 1_000_000)
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }
    private func at(_ seconds: TimeInterval) -> Date { boot.addingTimeInterval(seconds) }

    func testTwoCrashesInTenMinutesTurnProcessingOff() {
        let folder = folder()
        var first = CrashGuard(directory: folder)
        XCTAssertEqual(first.begin(now: at(0), bootTime: boot), .normal)
        var second = CrashGuard(directory: folder)
        XCTAssertEqual(second.begin(now: at(100), bootTime: boot), .afterCrash)
        var third = CrashGuard(directory: folder)
        XCTAssertEqual(third.begin(now: at(200), bootTime: boot), .safeMode)
        third.end()
        var later = CrashGuard(directory: folder)
        XCTAssertEqual(later.begin(now: at(5000), bootTime: boot), .normal)
    }

    func testQuittingProperlyIsNotACrash() {
        let folder = folder()
        for i in 0..<5 {
            var session = CrashGuard(directory: folder)
            XCTAssertEqual(session.begin(now: at(Double(i)), bootTime: boot), .normal)
            session.end()
        }
    }

    func testARestartOfTheMacIsNotACrash() {
        let folder = folder()
        var first = CrashGuard(directory: folder)
        _ = first.begin(now: at(0), bootTime: boot)
        var second = CrashGuard(directory: folder)
        XCTAssertEqual(second.begin(now: at(100), bootTime: at(60)), .normal)
    }

    func testADamagedFileIsIgnored() throws {
        let folder = folder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("sessions.json"))
        var session = CrashGuard(directory: folder)
        XCTAssertEqual(session.begin(now: at(0), bootTime: boot), .normal)
    }
}
