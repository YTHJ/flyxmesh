import XCTest
@testable import FlyxMeshKit

final class ConnectionHistoryTests: XCTestCase {
    func testActualActionAndAddressSearch() {
        var record = ConnectionRecord(host: "h5.m.taobao.com", port: 443,
            decision: RouteDecision(action: .direct, matchedRuleDescription: "local", layer: .feed))
        XCTAssertEqual(record.actualAction, .direct)
        record.inferred = true
        XCTAssertNil(record.actualAction)
        record.observedAction = .proxy
        XCTAssertEqual(record.actualAction, .proxy)
        XCTAssertTrue(record.matchesDestination("淘宝"))
        XCTAssertTrue(record.matchesDestination("com:443"))
        record.host = "taobao.com.example.org"
        XCTAssertFalse(record.matchesDestination("淘宝"))
        record.host = "fuss10.elemecdn.com"
        XCTAssertTrue(record.matchesDestination("饿了么"))
        record.host = "notele.me"
        XCTAssertFalse(record.matchesDestination("饿了么"))
        record.host = "2001:db8::1"
        XCTAssertEqual(record.endpoint, "[2001:db8::1]:443")
    }

    func testControllerOffsetIsAppliedBeforeTimeFiltering() throws {
        let local = try XCTUnwrap(ConnectionRecord.controllerDate("2026-12-13T18:30:00.123456789+08:00"))
        let utc = try XCTUnwrap(ConnectionRecord.controllerDate("2026-12-13T10:30:00.123456789Z"))
        XCTAssertEqual(local, utc)
        XCTAssertEqual(try XCTUnwrap(ConnectionRecord.controllerDate("2026-12-13T18:30:00+08:00")),
                       try XCTUnwrap(ConnectionRecord.controllerDate("2026-12-13T10:30:00Z")))
    }

    func testDispatchReportsOutbound() {
        for (tag, action) in [("direct", RuleAction.direct), ("reject", .reject), ("proxy", .proxy)] {
            let payload = #"[{"id":"c0a80101-4ca2-4185-9600-86ebfa38ef40","start":1735700000000,"host":"h5.elenet.me","port":443,"network":"tcp","outbound":"\#(tag)"}]"#
            let first = XrayRuntime.records(json: payload, config: AppConfig()).first
            XCTAssertEqual(first?.actualAction, action)
            XCTAssertEqual(first?.dispatchOnly, true)
            XCTAssertEqual(first?.date.timeIntervalSince1970, 1735700000)
        }
    }
}
