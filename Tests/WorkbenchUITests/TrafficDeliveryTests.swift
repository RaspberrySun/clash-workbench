import XCTest
@testable import WorkbenchUI

final class TrafficDeliveryTests: XCTestCase {
    @MainActor private final class Recorder {
        var values: [Int64] = []
        func record(_ value: Speed) {
            XCTAssertTrue(Thread.isMainThread)
            values.append(value.up)
        }
    }

    @MainActor func testBackgroundTrafficIsPublishedOnMainThreadInOrder() async throws {
        let recorder = Recorder()
        try await Task.detached {
            let lines = AsyncStream<String> { continuation in
                continuation.yield("malformed")
                for n in 0..<100 {
                    continuation.yield(#"{"up":\#(n),"down":0}"#)
                }
                continuation.finish()
            }
            try await Controller.consumeTraffic(lines) { recorder.record($0) }
        }.value
        XCTAssertEqual(recorder.values, (0..<100).map(Int64.init))
    }
}
