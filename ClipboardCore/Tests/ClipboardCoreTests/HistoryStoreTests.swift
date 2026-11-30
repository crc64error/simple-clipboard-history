import ClipboardCore
import CryptoKit
import XCTest

final class HistoryStoreTests: XCTestCase {
    private var directory: URL!
    private var defaultsName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipboard-core-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaultsName = "clipboard-core-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defaults.removePersistentDomain(forName: defaultsName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: defaultsName)
        try? FileManager.default.removeItem(at: directory)
    }

    func testRoundTripIsEncryptedAndOrdered() throws {
        let key = SymmetricKey(size: .bits256)
        let fileURL = directory.appendingPathComponent("history-ios.enc")
        let store = HistoryStore(fileURL: fileURL, keyStore: EphemeralKeyStore(key: key), defaults: defaults)

        guard case .saved(let first) = store.add("alpha") else {
            return XCTFail("save failed: \(String(describing: store.lastProblem))")
        }
        XCTAssertEqual(first.map(\.text), ["alpha"])
        guard case .saved = store.add("beta") else {
            return XCTFail("save failed")
        }

        let combined = try Data(contentsOf: fileURL)
        XCTAssertFalse(combined.contains("beta".data(using: .utf8)!), "plaintext must not sit in the file")

        let json = try AES.GCM.open(AES.GCM.SealedBox(combined: combined), using: key)
        let envelope = try JSONDecoder().decode(ClipboardItem.Envelope.self, from: json)
        XCTAssertEqual(envelope.schemaVersion, ClipboardItem.Envelope.currentSchemaVersion)
        XCTAssertEqual(envelope.items.map(\.text), ["beta", "alpha"])
        XCTAssertNil(envelope.items[0].syncIdentifier)

        let reloaded = HistoryStore(fileURL: fileURL, keyStore: EphemeralKeyStore(key: key), defaults: defaults)
        XCTAssertEqual(reloaded.load().map(\.text), ["beta", "alpha"])
    }

    func testWrongKeyDoesNotOverwriteTheOriginalFile() throws {
        let fileURL = directory.appendingPathComponent("history-ios.enc")
        let writer = HistoryStore(
            fileURL: fileURL,
            keyStore: EphemeralKeyStore(key: SymmetricKey(size: .bits256)),
            defaults: defaults
        )
        guard case .saved = writer.add("secret") else {
            return XCTFail("save failed")
        }
        let original = try Data(contentsOf: fileURL)

        let reader = HistoryStore(
            fileURL: fileURL,
            keyStore: EphemeralKeyStore(key: SymmetricKey(size: .bits256)),
            defaults: defaults
        )
        XCTAssertEqual(reader.load(), [])
        XCTAssertNotNil(reader.lastProblem)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let leftovers = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let quarantined = try XCTUnwrap(leftovers.first { $0.lastPathComponent.contains("unreadable") })
        XCTAssertEqual(try Data(contentsOf: quarantined), original)
    }

    func testDeleteAndClear() throws {
        let key = SymmetricKey(size: .bits256)
        let fileURL = directory.appendingPathComponent("history-ios.enc")
        let store = HistoryStore(fileURL: fileURL, keyStore: EphemeralKeyStore(key: key), defaults: defaults)
        guard case .saved(let saved) = store.add("keep") else {
            return XCTFail("save failed: \(String(describing: store.lastProblem))")
        }
        guard case .saved = store.add("drop") else {
            return XCTFail("save failed: \(String(describing: store.lastProblem))")
        }
        let keepID = try XCTUnwrap(saved.first { $0.text == "keep" }?.id)
        let dropID = try XCTUnwrap(store.load().first { $0.text == "drop" }?.id)
        guard case .saved(let afterDrop) = store.delete(id: dropID) else {
            return XCTFail("delete failed: \(String(describing: store.lastProblem))")
        }
        XCTAssertEqual(afterDrop.map(\.text), ["keep"])
        XCTAssertEqual(afterDrop.first?.id, keepID)

        store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(store.load(), [])
    }

    func testLoweringTheLimitTrimsOnDisk() throws {
        let key = SymmetricKey(size: .bits256)
        let fileURL = directory.appendingPathComponent("history-ios.enc")
        SharedSettings.setHistoryLimit(10, in: defaults)
        let store = HistoryStore(fileURL: fileURL, keyStore: EphemeralKeyStore(key: key), defaults: defaults)
        for index in 0..<4 {
            guard case .saved = store.add("row \(index)") else {
                return XCTFail("save failed")
            }
        }
        SharedSettings.setHistoryLimit(2, in: defaults)
        guard case .saved(let trimmed) = store.trimToCurrentLimit() else {
            return XCTFail("trim failed")
        }
        XCTAssertEqual(trimmed.map(\.text), ["row 3", "row 2"])
        XCTAssertEqual(store.load().map(\.text), ["row 3", "row 2"])
    }
}
