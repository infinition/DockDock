import Foundation
import XCTest
@testable import DockDockCore

@MainActor
final class LocalizationTests: XCTestCase {
    func testEnglishAndFrenchParity() throws {
        let dir = try XCTUnwrap(Localizer.discoverLocalesDirectory(), "locales directory should be discoverable")
        let en = try XCTUnwrap(Localizer.loadDictionary(code: "en", customDir: dir), "en.json should load")
        let fr = try XCTUnwrap(Localizer.loadDictionary(code: "fr", customDir: dir), "fr.json should load")

        let enKeys = Set(en.keys)
        let frKeys = Set(fr.keys)

        XCTAssertFalse(enKeys.isEmpty, "en.json should not be empty")
        XCTAssertEqual(enKeys, frKeys, "en.json and fr.json must contain identical keys")

        for key in enKeys {
            XCTAssertFalse(en[key]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true, "Empty EN value for \(key)")
            XCTAssertFalse(fr[key]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true, "Empty FR value for \(key)")
            XCTAssertFalse(en[key]?.contains("\u{2014}") ?? false, "Unexpected em dash in EN value for \(key)")
            XCTAssertFalse(fr[key]?.contains("\u{2014}") ?? false, "Unexpected em dash in FR value for \(key)")
        }
    }

    @MainActor
    func testLocalizerPluralAndFormatting() {
        let loc = Localizer()
        loc.setLanguage(.en)
        XCTAssertEqual(loc.trPlural(one: "drawer.item_count_one", other: "drawer.item_count_other", count: 1), "1 item")
        XCTAssertEqual(loc.trPlural(one: "drawer.item_count_one", other: "drawer.item_count_other", count: 4), "4 items")

        loc.setLanguage(.fr)
        XCTAssertEqual(loc.trPlural(one: "drawer.item_count_one", other: "drawer.item_count_other", count: 1), "1 élément")
        XCTAssertEqual(loc.trPlural(one: "drawer.item_count_one", other: "drawer.item_count_other", count: 4), "4 éléments")
    }
}
