import Foundation
import XCTest
@testable import WorkbenchUI

final class ProfileEncodingTests: XCTestCase {
    func testPreviewWithNonASCIIContent() throws {
        let fixture = """
        mode: rule
        proxies:
          - {name: 本地测试, type: direct}
        proxy-groups:
          - name: 自动选择
            type: select
            proxies: [本地测试]
        rules:
          - MATCH,自动选择
        """
        let preview = try ProfileStore.inspect(data: Data(fixture.utf8))
        XCTAssertEqual(preview.groups.first?.name, "自动选择")
        XCTAssertEqual(preview.groups.first?.members, ["本地测试"])
        XCTAssertEqual(preview.proxies.first?.name, "本地测试")
        XCTAssertEqual(preview.rules, ["MATCH,自动选择"])
        XCTAssertEqual(preview.dns, "未启用")
    }

    func testNonUTF8InputIsRejected() {
        XCTAssertThrowsError(try ProfileStore.inspect(data: Data([0xff, 0x80])))
    }
}
