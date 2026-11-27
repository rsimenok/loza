//
//  AppEnvironmentTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 2026-11-12.
//

import XCTest
@testable import Loza

@MainActor
final class AppEnvironmentTests: XCTestCase {

    private var environment: AppEnvironment!

    override func setUp() {
        super.setUp()
        environment = AppEnvironment()
    }

    override func tearDown() {
        environment = nil
        super.tearDown()
    }

    func testHandleOpenURL_withMagnetURL() {
        // Pre-fill file state to verify reset
        environment.pendingTorrentFileData = Data([0x01, 0x02])
        environment.pendingTorrentFileName = "old.torrent"
        environment.showAddTorrentSheet = false

        let magnetURL = URL(string: "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Ubuntu")!
        environment.handleOpenURL(magnetURL)

        XCTAssertEqual(environment.pendingMagnetURL, magnetURL.absoluteString)
        XCTAssertNil(environment.pendingTorrentFileData)
        XCTAssertNil(environment.pendingTorrentFileName)
        XCTAssertTrue(environment.showAddTorrentSheet)
    }

    func testHandleOpenURL_withTorrentFileURL() throws {
        // Pre-fill magnet state to verify reset
        environment.pendingMagnetURL = "magnet:?xt=urn:btih:stale"
        environment.showAddTorrentSheet = false

        let tempDir = FileManager.default.temporaryDirectory
        let sampleFile = tempDir.appendingPathComponent("sample_test.torrent")
        let sampleData = "d8:announce37:http://example.com/announcee".data(using: .utf8)!
        try sampleData.write(to: sampleFile)
        defer { try? FileManager.default.removeItem(at: sampleFile) }

        environment.handleOpenURL(sampleFile)

        XCTAssertNil(environment.pendingMagnetURL)
        XCTAssertEqual(environment.pendingTorrentFileData, sampleData)
        XCTAssertEqual(environment.pendingTorrentFileName, "sample_test.torrent")
        XCTAssertTrue(environment.showAddTorrentSheet)
    }

    func testHandleOpenURL_withNonTorrentFileURL() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let imageFile = tempDir.appendingPathComponent("image.png")
        let sampleData = Data([0x89, 0x50, 0x4E, 0x47])
        try sampleData.write(to: imageFile)
        defer { try? FileManager.default.removeItem(at: imageFile) }

        environment.handleOpenURL(imageFile)

        XCTAssertNil(environment.pendingTorrentFileData)
        XCTAssertNil(environment.pendingTorrentFileName)
        XCTAssertNil(environment.pendingMagnetURL)
        XCTAssertFalse(environment.showAddTorrentSheet)
    }

    func testHandleOpenURL_withInboxFileURL_cleansUpInboxFile() throws {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let inboxDir = documentsURL.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inboxDir, withIntermediateDirectories: true)
        let inboxFile = inboxDir.appendingPathComponent("inbox_test.torrent")
        let sampleData = "d4:infoe".data(using: .utf8)!
        try sampleData.write(to: inboxFile)
        defer { try? FileManager.default.removeItem(at: inboxFile) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: inboxFile.path))

        environment.handleOpenURL(inboxFile)

        XCTAssertEqual(environment.pendingTorrentFileData, sampleData)
        XCTAssertEqual(environment.pendingTorrentFileName, "inbox_test.torrent")
        XCTAssertTrue(environment.showAddTorrentSheet)

        // Verify the temporary file in Inbox was deleted
        XCTAssertFalse(FileManager.default.fileExists(atPath: inboxFile.path))
    }

    func testHandleOpenURL_withExternalFileContainingInboxInPath_doesNotDeleteOriginalFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let fakeInboxDir = tempDir.appendingPathComponent("CustomFolder/Documents/Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeInboxDir, withIntermediateDirectories: true)
        let customFile = fakeInboxDir.appendingPathComponent("user_precious.torrent")
        let sampleData = "d4:infoe".data(using: .utf8)!
        try sampleData.write(to: customFile)
        defer { try? FileManager.default.removeItem(at: fakeInboxDir) }

        XCTAssertTrue(FileManager.default.fileExists(atPath: customFile.path))

        environment.handleOpenURL(customFile)

        XCTAssertEqual(environment.pendingTorrentFileData, sampleData)
        XCTAssertEqual(environment.pendingTorrentFileName, "user_precious.torrent")
        XCTAssertTrue(environment.showAddTorrentSheet)

        // Verify the external user file is NOT deleted!
        XCTAssertTrue(FileManager.default.fileExists(atPath: customFile.path), "External user file must not be deleted even if path contains '/Documents/Inbox/'")
    }

    func testHandleOpenURL_withEmptyTorrentFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let emptyFile = tempDir.appendingPathComponent("empty.torrent")
        try Data().write(to: emptyFile)
        defer { try? FileManager.default.removeItem(at: emptyFile) }

        environment.handleOpenURL(emptyFile)

        XCTAssertNil(environment.pendingTorrentFileData)
        XCTAssertNil(environment.pendingTorrentFileName)
        XCTAssertFalse(environment.showAddTorrentSheet)
    }

    func testActiveRenameTracking_andSyncActiveServerClearsRenames() {
        XCTAssertNil(environment.activeRename(for: 1))
        XCTAssertTrue(environment.beginRename(torrentId: 1, kind: .torrent))
        XCTAssertEqual(environment.activeRename(for: 1), .torrent)

        // Duplicate rename on same torrent is rejected regardless of kind
        XCTAssertFalse(environment.beginRename(torrentId: 1, kind: .torrent))
        XCTAssertFalse(environment.beginRename(torrentId: 1, kind: .file("ubuntu.iso")))

        // Different torrent can rename concurrently
        XCTAssertTrue(environment.beginRename(torrentId: 2, kind: .file("MyAlbum/01.flac")))
        XCTAssertEqual(environment.activeRename(for: 2), .file("MyAlbum/01.flac"))

        // Switching/syncing server clears in-flight renames
        environment.syncActiveServer()
        XCTAssertNil(environment.activeRename(for: 1))
        XCTAssertNil(environment.activeRename(for: 2))

        // End rename removes entry
        XCTAssertTrue(environment.beginRename(torrentId: 3, kind: .torrent))
        environment.endRename(torrentId: 3, generation: environment.clientUpdateToken)
        XCTAssertNil(environment.activeRename(for: 3))
    }

    func testSyncActiveServerClearsConnectionErrorMessage() {
        environment.connectionErrorMessage = "Connection timed out"
        environment.syncActiveServer()
        XCTAssertNil(environment.connectionErrorMessage)
    }

    func testActionErrorMessageAndDismissAndSyncReset() {
        environment.actionErrorMessage = "Rename failed"
        environment.connectionErrorMessage = "Connection timed out"

        environment.dismissActionError()
        XCTAssertNil(environment.actionErrorMessage)
        XCTAssertEqual(environment.connectionErrorMessage, "Connection timed out")

        environment.actionErrorMessage = "Tag update failed"
        environment.syncActiveServer()
        XCTAssertNil(environment.actionErrorMessage)
        XCTAssertNil(environment.connectionErrorMessage)
    }
}
