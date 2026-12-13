import XCTest
@testable import FlyxMeshKit

final class CountryFlagTests: XCTestCase {
    func testTaiwanAndRelayFlags() {
        for name in ["台湾", "臺灣", "台灣", "臺北專線", "TW-01", "Taiwan", "🇹🇼 台湾丽萨"] {
            XCTAssertEqual(CountryFlag.routeFlags(for: name), ["🇹🇼"], name)
        }
        for name in ["香港中转台湾 → 台湾丽萨", "🇭🇰 香港 → 🇹🇼 台北", "HK → SG → TW"] {
            XCTAssertEqual(CountryFlag.routeFlags(for: name), ["🇭🇰", "🇹🇼"], name)
        }
        XCTAssertEqual(CountryFlag.routeFlags(for: "台湾 → 台北"), ["🇹🇼"])
        XCTAssertEqual(CountryFlag.routeFlags(for: "入口 → 台湾"), ["🇹🇼"])
        XCTAssertEqual(CountryFlag.routeFlags(for: "DIRECT"), ["🎯"])
        XCTAssertEqual(CountryFlag.routeFlags(for: "network"), ["🌐"])
    }

    func testChineseNodeNames() {
        let examples = [
            "日常-香港 0.5倍率": "🇭🇰",
            "日常-狮城 0.5倍率": "🇸🇬",
            "美国洛杉矶-9929双ISP": "🇺🇸",
            "美西 AnyTLS": "🇺🇸",
            "美西 Snell": "🇺🇸",
            "日本东京": "🇯🇵",
            "台湾原生": "🇹🇼",
            "日常-港01": "🇭🇰",
            "印度尼西亚": "🇮🇩",
            "澳门": "🇲🇴"
        ]
        for (name, flag) in examples {
            XCTAssertEqual(CountryFlag.flag(for: name), flag, name)
        }
    }

    func testFlagsPrecedeTextMatchingAndAreNotDuplicated() {
        let name = "  🇭🇰  🇭🇰 HK 01  "
        XCTAssertEqual(CountryFlag.flag(for: name), "🇭🇰")
        XCTAssertEqual(CountryFlag.displayName(strippingLeadingFlag: name), "HK 01")
        XCTAssertEqual(CountryFlag.labeledName(name), "🇭🇰 HK 01")
        XCTAssertEqual(CountryFlag.flag(for: "美国 · 🇯🇵"), "🇯🇵")
        XCTAssertEqual(CountryFlag.labeledName("美国 · 🇯🇵"), "美国 · 🇯🇵")
        XCTAssertEqual(CountryFlag.labeledName("🇭🇰"), "🇭🇰")
    }

    func testCountryCodesAndTokenBoundaries() {
        let examples = [
            "HK01": "🇭🇰", "AI_UK-2": "🇬🇧", "USA AnyTLS": "🇺🇸", "US": "🇺🇸", "JP": "🇯🇵",
            "SG AnyTLS": "🇸🇬", "DE-02": "🇩🇪", "日常SG01": "🇸🇬", "New York": "🇺🇸",
            "Los-Angeles": "🇺🇸", "São Paulo": "🇧🇷", "United Arab Emirates": "🇦🇪",
            "AnyTLS": "🌐", "Snell": "🌐", "Japanology": "🌐", "Twingate": "🌐", "Upgrade": "🌐", "港口": "🌐"
        ]
        for (name, flag) in examples {
            XCTAssertEqual(CountryFlag.flag(for: name), flag, name)
        }
        XCTAssertEqual(CountryFlag.flag(forCountryCode: " us "), "🇺🇸")
        XCTAssertEqual(CountryFlag.flag(forCountryCode: "HK"), "🇭🇰")
        XCTAssertEqual(CountryFlag.flag(forCountryCode: "UK"), "🇬🇧")
        XCTAssertEqual(CountryFlag.flag(forCountryCode: "NZ"), "🇳🇿")
        XCTAssertNil(CountryFlag.flag(forCountryCode: "USA"))
        XCTAssertNil(CountryFlag.flag(forCountryCode: "1A"))
        XCTAssertNil(CountryFlag.flag(forCountryCode: "ß"))
    }

    func testSpecialTargets() {
        for name in ["DIRECT", "直连"] { XCTAssertEqual(CountryFlag.flag(for: name), "🎯") }
        for name in ["REJECT", "REJECT-DROP", "拒绝"] { XCTAssertEqual(CountryFlag.flag(for: name), "🚫") }
    }
}
