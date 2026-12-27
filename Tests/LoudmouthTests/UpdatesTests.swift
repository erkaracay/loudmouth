import XCTest
@testable import Loudmouth

final class UpdatesTests: XCTestCase {
    @MainActor func testTheDownloadShowsHowFarItIs() {
        let updates = Updates()
        updates.pretend(.downloading(nil))
        updates.showDownloadInitiated {}
        updates.showDownloadDidReceiveData(ofLength: 10)
        XCTAssertEqual(updates.stage, .downloading(nil), "The size is not known yet")
        updates.showDownloadDidReceiveExpectedContentLength(200)
        updates.showDownloadDidReceiveData(ofLength: 90)
        XCTAssertEqual(updates.stage, .downloading(50))
        updates.showDownloadDidReceiveData(ofLength: 900)
        XCTAssertEqual(updates.stage, .downloading(100))
        updates.showDownloadDidStartExtractingUpdate()
        XCTAssertEqual(updates.stage, .installing)
    }

    @MainActor func testAnOfferStaysAfterACancelledUpdate() {
        let updates = Updates()
        updates.pretend(.available("0.2"))
        updates.dismissUpdateInstallation()
        XCTAssertEqual(updates.stage, .available("0.2"))
        updates.pretend(.installing)
        updates.dismissUpdateInstallation()
        XCTAssertEqual(updates.stage, .available("0.2"))
    }

    @MainActor func testAnErrorStaysToBeRead() {
        let updates = Updates()
        updates.pretend(.available("0.2"))
        var answered = false
        updates.showUpdaterError(CocoaError(.fileNoSuchFile)) { answered = true }
        updates.dismissUpdateInstallation()
        XCTAssertTrue(answered)
        guard case .failed = updates.stage else { return XCTFail("\(updates.stage)") }
        XCTAssertEqual(updates.found, "0.2")
    }

    @MainActor func testNothingNewTakesTheOfferBack() {
        let updates = Updates()
        updates.pretend(.available("0.2"))
        updates.showUpdateNotFoundWithError(CocoaError(.fileNoSuchFile)) {}
        XCTAssertEqual(updates.stage, .upToDate)
        XCTAssertNil(updates.found)
    }
}
