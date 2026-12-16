import Foundation
import XCTest
@testable import WorkbenchUI

final class DashboardActivityTests: XCTestCase {
    func testHiddenPagesNeverRequestLiveData() {
        for page in 0...3 {
            let mode = DashboardActivity(visible: false, page: page)
            XCTAssertEqual(mode, .paused)
            XCTAssertFalse(mode.needsTraffic)
            XCTAssertFalse(mode.needsConnections)
            XCTAssertFalse(mode.needsGroups)
        }
    }

    func testVisiblePagesOnlyCollectTheDataTheyDisplay() {
        let modes = (0...3).map { DashboardActivity(visible: true, page: $0) }
        XCTAssertEqual(modes, [.overview, .applications, .connections, .configuration])
        XCTAssertEqual(modes.filter { $0.needsTraffic }, [.overview])
        XCTAssertEqual(modes.filter { $0.needsGroups }, [.overview, .applications])
        XCTAssertEqual(modes.filter { $0.needsConnections }, [.overview, .applications, .connections])
    }

    @MainActor func testPausingDoesNotQueryOrResetAnExistingSession() async {
        var lookups = 0
        let host = WorkbenchHost(
            configurationDirectory: FileManager.default.temporaryDirectory,
            endpoint: { lookups += 1; return nil },
            status: { fatalError("No status poll is expected") },
            perform: { _ in XCTFail("Unexpected host action") },
            activateProfile: { _ in false }, selectNode: { _, _ in false }
        )
        let monitor = Monitor(host: host)
        monitor.connected = true
        monitor.history = [.init(speed: .zero)]
        await monitor.run(.paused)
        XCTAssertEqual(lookups, 0)
        XCTAssertTrue(monitor.connected)
        XCTAssertEqual(monitor.history.count, 1)
    }
}
