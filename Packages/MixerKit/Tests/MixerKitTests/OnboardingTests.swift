import Foundation
import XCTest

@testable import MixerKit

final class OnboardingTests: XCTestCase {
    func testRemovingAnAppClearsPinnedAndRecentEntries() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appendingPathComponent("Player.app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data().write(to: contents.appendingPathComponent("Info.plist"))
        let source = Source(id: "player", name: "Player", url: app, processes: [], routedElsewhere: false)
        XCTAssertTrue(source.isInstalled)
        var activity = Activity()
        activity.update([source.id, "music"], now: 0, pinned: [])
        activity.update([], now: 30, pinned: [source.id])
        XCTAssertTrue(activity.visible.contains(source.id))
        try FileManager.default.removeItem(at: app)
        XCTAssertFalse(source.isInstalled)
        activity.remove([source.id])
        XCTAssertEqual(activity.recent, ["music"])
        XCTAssertTrue(activity.visible.isEmpty)
    }

    func testExtensionFolderInstallsRepairsAndPreservesUnrelatedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Bundle")
        let destination = root.appendingPathComponent("Application Support/MacMixer for Chrome")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for file in [
            "worker.js", "media.js", "popup.html", "popup.js", "icon16.png", "icon32.png", "icon128.png",
        ] {
            try Data(file.utf8).write(to: source.appendingPathComponent(file))
        }
        let manifest = Data(#"{"manifest_version":3,"key":"test"}"#.utf8)
        try manifest.write(to: source.appendingPathComponent("manifest.json"))
        try ExtensionFolder.prepare(from: source, at: destination)
        let worker = destination.appendingPathComponent("worker.js")
        XCTAssertEqual(try Data(contentsOf: worker), Data("worker.js".utf8))
        try FileManager.default.removeItem(at: worker)
        try ExtensionFolder.prepare(from: source, at: destination)
        XCTAssertEqual(try Data(contentsOf: worker), Data("worker.js".utf8))
        let other = destination.appendingPathComponent("unrelated.txt")
        try Data("keep".utf8).write(to: other)
        XCTAssertThrowsError(try ExtensionFolder.prepare(from: source, at: destination))
        XCTAssertEqual(try Data(contentsOf: other), Data("keep".utf8))
    }

    func testIconPayloadMustBeExactlyOne32PixelRGBATile() throws {
        var tab = BrowserTab(
            id: 1, token: UUID(), title: "Music", muted: false,
            audible: true, capability: .volume, gain: 1)
        func accepted(_ item: BrowserTab) throws -> Bool {
            let encoded = try JSONEncoder().encode(Snapshot(session: UUID(), revision: 1, tabs: [item]))
            return try JSONDecoder().decode(Snapshot.self, from: encoded).follows(nil)
        }
        XCTAssertTrue(try accepted(tab))
        tab.icon = Data(repeating: 128, count: 4096)
        XCTAssertTrue(try accepted(tab))
        tab.icon = Data(repeating: 128, count: 4097)
        XCTAssertFalse(try accepted(tab))
    }
}
