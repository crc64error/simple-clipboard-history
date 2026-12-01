@testable import ClipboardCore
import CryptoKit
import XCTest

final class ListParserTests: XCTestCase {
    func testCommasTrimAndDropBlanks() {
        let parsed = ListParser.parseAutomatically("  a  , , b,")
        XCTAssertEqual(parsed?.separator, .comma)
        XCTAssertEqual(parsed?.values, ["a", "b"])
        XCTAssertEqual(parsed?.totalCount, 2)
    }

    func testNewlinesWinOverCommasAndBlankLines() {
        let parsed = ListParser.parseAutomatically("a,b\n\nc")
        XCTAssertEqual(parsed?.separator, .newline)
        XCTAssertEqual(parsed?.values, ["a,b", "c"])
    }

    func testCarriageReturnAndCRLFAreNewlines() {
        XCTAssertEqual(ListParser.parseAutomatically("a\r\nb\rc")?.values, ["a", "b", "c"])
    }

    func testTabsBeforeSemicolonsBeforeCommas() {
        XCTAssertEqual(ListParser.parseAutomatically("a\tb;c")?.separator, .tab)
        XCTAssertEqual(ListParser.parseAutomatically("a\tb;c")?.values, ["a", "b;c"])
        XCTAssertEqual(ListParser.parseAutomatically("a;b,c")?.separator, .semicolon)
        XCTAssertEqual(ListParser.parseAutomatically("a;b,c")?.values, ["a", "b,c"])
    }

    func testQuotedCSVKeepsTheCommaInside() {
        let parsed = ListParser.parseAutomatically("\"Smith, John\", Jane")
        XCTAssertEqual(parsed?.separator, .comma)
        XCTAssertEqual(parsed?.values, ["Smith, John", "Jane"])
    }

    func testEscapedQuoteInsideAField() {
        XCTAssertEqual(
            ListParser.parseAutomatically("\"a\"\"b\", c")?.values,
            ["a\"b", "c"]
        )
    }

    func testPlainTextAndATrailingSeparatorAreNotLists() {
        XCTAssertFalse(ListParser.canSplit("hello"))
        XCTAssertFalse(ListParser.canSplit("hello,"))
        XCTAssertFalse(ListParser.canSplit("   "))
        XCTAssertNil(ListParser.parseAutomatically("only one\n"))
    }

    func testCapKeepsTheFirst128() throws {
        let text = (1...130).map { "v\($0)" }.joined(separator: ",")
        let parsed = try XCTUnwrap(ListParser.parseAutomatically(text))
        XCTAssertEqual(parsed.values.count, 128)
        XCTAssertEqual(parsed.totalCount, 130)
        XCTAssertEqual(parsed.values.first, "v1")
        XCTAssertEqual(parsed.values.last, "v128")
        XCTAssertEqual(parsed.isCapped, true)
    }
}

final class SplitListBookTests: XCTestCase {
    func testCreateRemoveAndKeepAnEmptyRecord() {
        var book = SplitListBook()
        let sourceID = UUID()
        let listID = UUID()
        let created = book.listForSource(id: sourceID, text: "a, b", newID: listID)
        XCTAssertEqual(created?.values, ["a", "b"])

        _ = book.removeValue(at: 0, listID: listID)
        _ = book.removeValue(at: 0, listID: listID)
        XCTAssertEqual(book.list(id: listID)?.values, [])

        // Opening the same source again must not rebuild the rows that were used.
        let again = book.listForSource(id: sourceID, text: "a, b")
        XCTAssertEqual(again?.id, listID)
        XCTAssertEqual(again?.values, [])
    }

    func testSeparatorChangeResplitsTheOriginalText() {
        var book = SplitListBook()
        let listID = UUID()
        _ = book.listForSource(id: UUID(), text: "a, b", newID: listID)
        _ = book.removeValue(at: 1, listID: listID)
        let resplit = book.setSeparator(.comma, listID: listID)
        XCTAssertEqual(resplit?.values, ["a", "b"])
    }

    func testDeleteSourceAndClear() {
        var book = SplitListBook()
        let sourceID = UUID()
        _ = book.listForSource(id: sourceID, text: "a\nb")
        book.removeLists(forSourceItemID: sourceID)
        XCTAssertNil(book.list(forSourceItemID: sourceID))

        _ = book.listForSource(id: UUID(), text: "a;b")
        book.removeAll()
        XCTAssertTrue(book.lists.isEmpty)
    }

    func testPruneDropsListsWhoseItemIsGone() {
        var book = SplitListBook()
        let kept = UUID()
        let dropped = UUID()
        _ = book.listForSource(id: kept, text: "a,b")
        _ = book.listForSource(id: dropped, text: "c,d")
        book.prune(keepingSourceIDs: [kept])
        XCTAssertEqual(book.lists.map(\.sourceItemID), [kept])
    }

    func testCapCaption() throws {
        let text = (1...130).map { "n\($0)" }.joined(separator: "\n")
        var book = SplitListBook()
        let record = try XCTUnwrap(book.listForSource(id: UUID(), text: text))
        XCTAssertEqual(record.values.count, 128)
        XCTAssertEqual(record.capCaption, "Showing 128 of 130")
    }
}

final class SplitListPersistenceTests: XCTestCase {
    func testSealDoesNotStorePlaintext() throws {
        let key = SymmetricKey(size: .bits256)
        let record = SplitListRecord(
            sourceItemID: UUID(),
            sourceText: "alpha-secret, beta-secret",
            separator: .comma,
            values: ["alpha-secret", "beta-secret"],
            totalInSource: 2
        )
        let sealed = try SplitListFile.seal([record], using: key)
        XCTAssertFalse(sealed.contains("alpha-secret".data(using: .utf8)!))
        XCTAssertEqual(try SplitListFile.open(sealed, using: key), [record])
    }

    func testHistoryStoreKeepsListsAcrossAddsAndClearsThemWithTheItem() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("split-list-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaultsName = "split-list-store-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defaults.removePersistentDomain(forName: defaultsName)
        defer { defaults.removePersistentDomain(forName: defaultsName) }

        let store = HistoryStore(
            fileURL: directory.appendingPathComponent("history-ios.enc"),
            keyStore: EphemeralKeyStore(key: SymmetricKey(size: .bits256)),
            defaults: defaults
        )
        guard case .saved(let saved) = store.add("alpha") else {
            return XCTFail("save failed")
        }
        let sourceID = try XCTUnwrap(saved.first?.id)
        var book = SplitListBook()
        _ = book.listForSource(id: sourceID, text: "a, b, c")
        XCTAssertTrue(store.saveLists(book.lists))

        guard case .saved = store.add("beta") else {
            return XCTFail("second save failed")
        }
        XCTAssertEqual(store.load().map(\.text), ["beta", "alpha"])
        XCTAssertEqual(store.loadLists().map(\.sourceItemID), [sourceID])
        XCTAssertEqual(store.loadLists().first?.values, ["a", "b", "c"])

        guard case .saved = store.delete(id: sourceID) else {
            return XCTFail("delete failed")
        }
        XCTAssertEqual(store.loadLists(), [])

        guard case .saved(let again) = store.add("red, blue") else {
            return XCTFail("third save failed")
        }
        var replacement = SplitListBook()
        _ = replacement.listForSource(id: try XCTUnwrap(again.first?.id), text: "red, blue")
        XCTAssertTrue(store.saveLists(replacement.lists))
        store.clear()
        XCTAssertEqual(store.load(), [])
        XCTAssertEqual(store.loadLists(), [])
    }

    func testOldEnvelopeWithoutListsStillDecodes() throws {
        let json = #"{"schemaVersion":1,"items":[{"id":"00000000-0000-0000-0000-000000000001","text":"hi","createdAt":700000000,"updatedAt":700000000}]}"#
        let items = try XCTUnwrap(HistoryStore.items(fromJSON: Data(json.utf8)))
        XCTAssertEqual(items.map(\.text), ["hi"])
        let stored = try XCTUnwrap(HistoryStore.storedHistory(fromJSON: Data(json.utf8)))
        XCTAssertEqual(stored.lists, [])
    }
}
