//
//  TorrentDetailViewModelTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 29.10.2026.
//

import XCTest
import SwiftUI
@testable import Loza

@MainActor
final class TorrentDetailViewModelTests: XCTestCase {

    private func makeSampleTorrent() -> Torrent {
        Torrent(
            id: 3,
            name: "archlinux-2024.10.01-x86_64.iso",
            status: .stopped,
            rateDownload: 0,
            rateUpload: 0,
            percentDone: 0.42,
            totalSize: 1_180_000_000,
            eta: -1,
            errorString: "",
            peersConnected: 0,
            peersSendingToUs: 0,
            peersGettingFromUs: 0,
            uploadedEver: 120_000_000,
            downloadedEver: 495_600_000,
            uploadRatio: 0.24,
            files: [
                TorrentFile(
                    id: 0,
                    name: "archlinux-2024.10.01-x86_64.iso",
                    bytesCompleted: 495_600_000,
                    length: 1_180_000_000,
                    wanted: true,
                    priority: 0
                )
            ],
            hashString: "e4d909c290d0fb1ca068ffaddf22cbd000e3408a",
            addedDate: Date(timeIntervalSince1970: 1729900000)
        )
    }

    private func makeClient() -> MockTransmissionClient {
        MockTransmissionClient(simulatedDelayNanoseconds: 0)
    }

    // MARK: - Initial State Tests

    func testInitialState() async {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)

        XCTAssertEqual(vm.torrent.id, 3)
        XCTAssertEqual(vm.torrent.name, "archlinux-2024.10.01-x86_64.iso")
        XCTAssertFalse(vm.isLoading)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isDeleted)
    }

    // MARK: - Start & Stop Tests

    func testStartTorrent() async {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)
        XCTAssertEqual(vm.torrent.status, .stopped)

        await vm.start()

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.torrent.status, .download)
        XCTAssertGreaterThan(vm.torrent.rateDownload, 0)
    }

    func testStopTorrent() async {
        let client = makeClient()
        let downloadingTorrent = Torrent(
            id: 1,
            name: "ubuntu.iso",
            status: .download,
            rateDownload: 2_000_000,
            rateUpload: 100_000,
            percentDone: 0.5
        )
        let vm = TorrentDetailViewModel(torrent: downloadingTorrent, client: client)

        await vm.stop()

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.torrent.status, .stopped)
        XCTAssertEqual(vm.torrent.rateDownload, 0)
        XCTAssertEqual(vm.torrent.rateUpload, 0)
    }

    func testToggleState() async {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)
        XCTAssertFalse(vm.torrent.status.isRunning)

        // 1. Toggling a stopped torrent should start it
        await vm.toggleState()
        XCTAssertTrue(vm.torrent.status.isRunning)
        XCTAssertEqual(vm.torrent.status, .download)

        // 2. Toggling a running torrent should stop it
        await vm.toggleState()
        XCTAssertFalse(vm.torrent.status.isRunning)
        XCTAssertEqual(vm.torrent.status, .stopped)
    }

    // MARK: - Delete Tests

    func testDeleteWithoutLocalData() async throws {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)

        try await vm.delete(deleteLocalData: false)

        XCTAssertTrue(vm.isDeleted)
        XCTAssertNil(vm.errorMessage)

        let remaining = try await client.fetchTorrents()
        XCTAssertNil(remaining.first(where: { $0.id == torrent.id }))
    }

    func testDeleteWithLocalData() async throws {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)

        try await vm.delete(deleteLocalData: true)

        XCTAssertTrue(vm.isDeleted)
        XCTAssertNil(vm.errorMessage)

        let remaining = try await client.fetchTorrents()
        XCTAssertNil(remaining.first(where: { $0.id == torrent.id }))
    }

    // MARK: - Refresh Tests

    func testRefreshSuccess() async {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)

        try? await client.startTorrents(ids: [torrent.id])

        await vm.refresh()

        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(vm.torrent.status, .download)
        XCTAssertFalse(vm.isLoading)
    }

    // MARK: - Error Handling Tests

    func testErrorHandlingOnClientFailure() async {
        let client = makeClient()
        client.shouldFailWithError = .unauthorized
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client)

        await vm.start()
        XCTAssertNotNil(vm.errorMessage)

        await vm.refresh()
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)

        do {
            try await vm.delete(deleteLocalData: false)
            XCTFail("Should have thrown error")
        } catch {
            XCTAssertNotNil(vm.errorMessage)
        }
    }

    func testActionsWithoutClient() async {
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: nil, environment: nil)

        await vm.start()
        XCTAssertEqual(vm.errorMessage, "Немає активного сервера")

        await vm.stop()
        XCTAssertEqual(vm.errorMessage, "Немає активного сервера")

        do {
            try await vm.delete(deleteLocalData: false)
            XCTFail("Should have thrown error")
        } catch {
            XCTAssertTrue(error is TransmissionError)
        }
    }

    // MARK: - Polling & Optimistic State Tests

    func testStopTorrentPreservesOptimisticStateWhenServerTransitionsAsynchronously() async {
        // A client that simulates Transmission daemon returning stale .download status on immediate fetch
        final class AsyncStoppingMockClient: TransmissionClientProtocol, @unchecked Sendable {
            var returnedStatus: TorrentStatus = .download
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 1, pausedTorrentCount: 0) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                [
                    Torrent(
                        id: 42,
                        name: "test.iso",
                        status: returnedStatus,
                        rateDownload: 1_500_000,
                        rateUpload: 50_000,
                        percentDone: 0.5
                    )
                ]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 1, pausedTorrentCount: 0) }
            func startTorrents(ids: [Int]) async throws { returnedStatus = .download }
            func stopTorrents(ids: [Int]) async throws {
                // In real Transmission, the server returns HTTP 200 before transitioning internal state.
                // Leave returnedStatus as .download for the immediate fetch!
            }
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {}
        }

        let mockClient = AsyncStoppingMockClient()
        let initialTorrent = Torrent(id: 42, name: "test.iso", status: .download, rateDownload: 1_500_000, rateUpload: 50_000, percentDone: 0.5)
        let vm = TorrentDetailViewModel(torrent: initialTorrent, client: mockClient)

        // User pauses torrent on detail screen
        await vm.stop()

        // Even though mockClient.fetchTorrents() returned .download, the VM must preserve .stopped!
        XCTAssertEqual(vm.torrent.status, .stopped, "Torrent detail view model must not revert to .download when stopped")
        XCTAssertEqual(vm.torrent.rateDownload, 0)
        XCTAssertEqual(vm.torrent.rateUpload, 0)

        // When the server finally reports .stopped, pendingStatus clears naturally
        mockClient.returnedStatus = .stopped
        await vm.refresh()
        XCTAssertEqual(vm.torrent.status, .stopped)
    }

    func testPollingLifecycleAndScenePhase() async {
        let client = makeClient()
        let torrent = makeSampleTorrent()
        let vm = TorrentDetailViewModel(torrent: torrent, client: client, pollingInterval: 0.1)

        XCTAssertFalse(vm.isPolling)

        vm.startPolling()
        XCTAssertTrue(vm.isPolling)

        vm.handleScenePhaseChange(to: .background)
        XCTAssertFalse(vm.isPolling)

        vm.handleScenePhaseChange(to: .active)
        XCTAssertTrue(vm.isPolling)

        vm.stopPolling()
        XCTAssertFalse(vm.isPolling)
    }

    // MARK: - Tag Mutation Tests

    func testAddTagOptimisticUpdateAndRPC() async throws {
        let client = makeClient()
        let initialTorrent = Torrent(id: 1, name: "Test Torrent", labels: ["initial"])
        let vm = TorrentDetailViewModel(torrent: initialTorrent, client: client)

        await vm.addTag("new-tag")

        XCTAssertEqual(vm.torrent.labels, ["initial", "new-tag"])
        let serverTorrents = try await client.fetchTorrents()
        let serverTorrent = serverTorrents.first { $0.id == 1 }
        XCTAssertEqual(serverTorrent?.labels, ["initial", "new-tag"])
    }

    func testRemoveTagOptimisticUpdateAndRPC() async throws {
        let client = makeClient()
        let initialTorrent = Torrent(id: 1, name: "Test Torrent", labels: ["alpha", "beta"])
        let vm = TorrentDetailViewModel(torrent: initialTorrent, client: client)

        await vm.removeTag("alpha")

        XCTAssertEqual(vm.torrent.labels, ["beta"])
        let serverTorrents = try await client.fetchTorrents()
        let serverTorrent = serverTorrents.first { $0.id == 1 }
        XCTAssertEqual(serverTorrent?.labels, ["beta"])
    }

    func testAddTagRollbackOnError() async {
        final class FailingClient: TransmissionClientProtocol, @unchecked Sendable {
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 0, activeTorrentCount: 0, pausedTorrentCount: 0) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 0, activeTorrentCount: 0, pausedTorrentCount: 0) }
            func fetchTorrents() async throws -> [Torrent] { [] }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 0, activeTorrentCount: 0, pausedTorrentCount: 0) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?, labels: [String]?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {
                throw TransmissionError.serverUnreachable(underlying: NSError(domain: "test", code: -1))
            }
            func renamePath(torrentId: Int, path: String, name: String) async throws {
                throw TransmissionError.serverUnreachable(underlying: NSError(domain: "test", code: -1))
            }
        }

        let initialTorrent = Torrent(id: 1, name: "Test", labels: ["existing"])
        let vm = TorrentDetailViewModel(torrent: initialTorrent, client: FailingClient())

        await vm.addTag("failed-tag")

        // Should roll back to original labels and populate errorMessage
        XCTAssertEqual(vm.torrent.labels, ["existing"])
        XCTAssertNotNil(vm.errorMessage)
    }

    func testAddTagDuplicateIgnored() async throws {
        let client = makeClient()
        let initialTorrent = Torrent(id: 1, name: "Test", labels: ["media"])
        let vm = TorrentDetailViewModel(torrent: initialTorrent, client: client)

        await vm.addTag("MEDIA")

        XCTAssertEqual(vm.torrent.labels, ["media"])
    }

    // MARK: - Rename Tests

    func testRenameTorrentSuccessUpdatesDetailAndCallsCallback() async {
        let initial = Torrent(
            id: 1,
            name: "Show",
            files: [TorrentFile(id: 0, name: "Show/E01.mkv")]
        )
        let client = MockTransmissionClient(initialTorrents: [initial], simulatedDelayNanoseconds: 0)
        let vm = TorrentDetailViewModel(torrent: initial, client: client)

        var callbackTorrent: Torrent?
        vm.onTorrentRenamed = { updated in
            callbackTorrent = updated
        }

        await vm.renameTorrent(newName: "  Series  ")

        XCTAssertEqual(vm.torrent.name, "Series")
        XCTAssertEqual(vm.torrent.files.map(\.name), ["Series/E01.mkv"])
        XCTAssertFalse(vm.isRenamingTorrent)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(callbackTorrent?.name, "Series")
    }

    func testRenameMultiFileIndividualFileUpdatesOnlyTargetFile() async {
        let initial = Torrent(
            id: 20,
            name: "MyAlbum",
            files: [
                TorrentFile(id: 0, name: "MyAlbum/01.flac"),
                TorrentFile(id: 1, name: "MyAlbum/02.flac")
            ]
        )
        let client = MockTransmissionClient(initialTorrents: [initial], simulatedDelayNanoseconds: 0)
        let vm = TorrentDetailViewModel(torrent: initial, client: client)

        var callbackTorrent: Torrent?
        vm.onTorrentRenamed = { updated in
            callbackTorrent = updated
        }

        await vm.renameFile(path: "MyAlbum/01.flac", newName: "Intro.flac")

        XCTAssertEqual(vm.torrent.name, "MyAlbum")
        XCTAssertEqual(vm.torrent.files.map(\.name), ["MyAlbum/Intro.flac", "MyAlbum/02.flac"])
        XCTAssertNil(vm.renamingFilePath)
        XCTAssertNil(vm.errorMessage)
        XCTAssertEqual(callbackTorrent?.files.first?.name, "MyAlbum/Intro.flac")
    }

    func testRenameSingleFileViaFileRowUpdatesTorrentName() async {
        let initial = Torrent(
            id: 3,
            name: "arch.iso",
            files: [TorrentFile(id: 0, name: "arch.iso")]
        )
        let client = MockTransmissionClient(initialTorrents: [initial], simulatedDelayNanoseconds: 0)
        let vm = TorrentDetailViewModel(torrent: initial, client: client)

        var callbackTorrent: Torrent?
        vm.onTorrentRenamed = { updated in
            callbackTorrent = updated
        }

        await vm.renameFile(path: "arch.iso", newName: "arch-new.iso")

        XCTAssertEqual(vm.torrent.name, "arch-new.iso")
        XCTAssertEqual(vm.torrent.files.map(\.name), ["arch-new.iso"])
        XCTAssertNil(vm.renamingFilePath)
        XCTAssertEqual(callbackTorrent?.name, "arch-new.iso")
    }

    func testRenameGuardPreventsConcurrentRenameAndHandlesMissingClient() async {
        let noClientVM = TorrentDetailViewModel(torrent: makeSampleTorrent(), client: nil)
        await noClientVM.renameTorrent(newName: "other.iso")
        XCTAssertNotNil(noClientVM.errorMessage)
        XCTAssertFalse(noClientVM.isRenamingTorrent)

        noClientVM.errorMessage = nil
        await noClientVM.renameFile(path: "archlinux-2024.10.01-x86_64.iso", newName: "other2.iso")
        XCTAssertNotNil(noClientVM.errorMessage)
        XCTAssertNil(noClientVM.renamingFilePath)

        final class SlowCountingClient: TransmissionClientProtocol, @unchecked Sendable {
            var renameCalls = 0
            private var currentName = "arch.iso"
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                [Torrent(id: 3, name: currentName, files: [TorrentFile(id: 0, name: currentName)])]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {
                renameCalls += 1
                try await Task.sleep(nanoseconds: 80_000_000)
                currentName = name
            }
        }

        let slowClient = SlowCountingClient()
        let initial = Torrent(id: 3, name: "arch.iso", files: [TorrentFile(id: 0, name: "arch.iso")])
        let vm = TorrentDetailViewModel(torrent: initial, client: slowClient)

        let first = Task { await vm.renameTorrent(newName: "first.iso") }
        await Task.yield()
        XCTAssertTrue(vm.isRenamingTorrent)
        await vm.renameTorrent(newName: "second.iso")
        await first.value

        XCTAssertEqual(slowClient.renameCalls, 1)
        XCTAssertEqual(vm.torrent.name, "first.iso")
        XCTAssertFalse(vm.isRenamingTorrent)
    }

    func testIsRenamingAnyReflectsBothTorrentAndFileRename() async {
        final class DelayedClient: TransmissionClientProtocol, @unchecked Sendable {
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                [Torrent(id: 20, name: "MyAlbum", files: [TorrentFile(id: 0, name: "MyAlbum/01.flac")])]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {
                try await Task.sleep(nanoseconds: 60_000_000)
            }
        }

        let initial = Torrent(id: 20, name: "MyAlbum", files: [TorrentFile(id: 0, name: "MyAlbum/01.flac")])
        let vm = TorrentDetailViewModel(torrent: initial, client: DelayedClient())
        XCTAssertFalse(vm.isRenamingAny)

        let torrentRenameTask = Task { await vm.renameTorrent(newName: "Album2") }
        await Task.yield()
        XCTAssertTrue(vm.isRenamingAny)
        await torrentRenameTask.value
        XCTAssertFalse(vm.isRenamingAny)

        let fileRenameTask = Task { await vm.renameFile(path: "MyAlbum/01.flac", newName: "Track01.flac") }
        await Task.yield()
        XCTAssertTrue(vm.isRenamingAny)
        await fileRenameTask.value
        XCTAssertFalse(vm.isRenamingAny)
    }

    func testRenamePreservesRefreshErrorAndSkipsCallbackOnFetchFailure() async {
        final class RenameSucceedsFetchFailsClient: TransmissionClientProtocol, @unchecked Sendable {
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                throw TransmissionError.serverUnreachable(underlying: NSError(domain: "test", code: -1))
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {}
        }

        let vm = TorrentDetailViewModel(torrent: makeSampleTorrent(), client: RenameSucceedsFetchFailsClient())
        var callbackInvoked = false
        vm.onTorrentRenamed = { _ in
            callbackInvoked = true
        }

        await vm.renameTorrent(newName: "renamed.iso")

        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(callbackInvoked)
        XCTAssertFalse(vm.isRenamingTorrent)
    }

    func testDetailRenameSynchronizesToListViewModelAndSingleFileViaAppEnvironment() async {
        final class DelayedSyncMockClient: TransmissionClientProtocol, @unchecked Sendable {
            var renameCalls = 0
            var torrents: [Torrent]

            init(torrents: [Torrent]) {
                self.torrents = torrents
            }

            func testConnection(config: ServerConfig) async throws -> SessionStats {
                SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: torrents.count, activeTorrentCount: 0, pausedTorrentCount: torrents.count)
            }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats {
                try await testConnection(config: config)
            }
            func fetchTorrents() async throws -> [Torrent] { torrents }
            func fetchSessionStats() async throws -> SessionStats {
                SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: torrents.count, activeTorrentCount: 0, pausedTorrentCount: torrents.count)
            }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {
                renameCalls += 1
                try await Task.sleep(nanoseconds: 80_000_000)
            }
        }

        let singleFile = Torrent(id: 10, name: "fedora.iso", files: [TorrentFile(id: 0, name: "fedora.iso")])
        let folderTorrent = Torrent(
            id: 11,
            name: "MyAlbum",
            files: [TorrentFile(id: 0, name: "MyAlbum/01.flac")]
        )
        let client = DelayedSyncMockClient(torrents: [singleFile, folderTorrent])
        let environment = AppEnvironment()

        let listVM = TorrentListViewModel(client: client)
        listVM.environment = environment
        listVM.torrents = [singleFile, folderTorrent]

        // 1. Single-file detail renameFile -> list card + detail toolbar both show renaming
        let singleDetailVM = TorrentDetailViewModel(torrent: singleFile, client: client)
        singleDetailVM.environment = environment

        let singleFileTask = Task { await singleDetailVM.renameFile(path: "fedora.iso", newName: "fedora-41.iso") }
        await Task.yield()

        XCTAssertEqual(singleDetailVM.renamingFilePath, "fedora.iso")
        XCTAssertTrue(singleDetailVM.isRenamingTorrent)
        XCTAssertTrue(listVM.isRenamingTorrent(id: 10))
        XCTAssertEqual(listVM.renamingTorrentId, 10)

        await listVM.renameTorrent(id: 10, newName: "conflict.iso")
        XCTAssertEqual(client.renameCalls, 1)

        await singleFileTask.value
        XCTAssertFalse(singleDetailVM.isRenamingAny)
        XCTAssertFalse(listVM.isAnyRenameInProgress(for: 10))

        // 2. Folder-torrent detail renameTorrent -> list card spins, inner file row does NOT claim renamingFilePath
        let folderDetailVM = TorrentDetailViewModel(torrent: folderTorrent, client: client)
        folderDetailVM.environment = environment

        let folderTask = Task { await folderDetailVM.renameTorrent(newName: "MyAlbumRenamed") }
        await Task.yield()

        XCTAssertTrue(folderDetailVM.isRenamingTorrent)
        XCTAssertNil(folderDetailVM.renamingFilePath)
        XCTAssertTrue(listVM.isRenamingTorrent(id: 11))

        await folderTask.value
        XCTAssertFalse(listVM.isRenamingTorrent(id: 11))
    }

    func testApplyExternalTorrentUpdatesDetailWhenNotRenaming() {
        let initial = Torrent(id: 1, name: "old.iso", files: [TorrentFile(id: 0, name: "old.iso")])
        let vm = TorrentDetailViewModel(torrent: initial, client: nil)

        let updated = Torrent(id: 1, name: "new.iso", files: [TorrentFile(id: 0, name: "new.iso")])
        vm.applyExternalTorrent(updated)

        XCTAssertEqual(vm.torrent.name, "new.iso")
        XCTAssertEqual(vm.torrent.files.first?.name, "new.iso")
    }

    func testInitialConnectionErrorIsVisibleImmediatelyAndClearsOnRecovery() async {
        final class SlowFailingClient: TransmissionClientProtocol, @unchecked Sendable {
            var shouldFail = true
            let torrent: Torrent

            init(torrent: Torrent) {
                self.torrent = torrent
            }

            func testConnection(config: ServerConfig) async throws -> SessionStats {
                SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1)
            }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats {
                try await testConnection(config: config)
            }
            func fetchTorrents() async throws -> [Torrent] {
                try await Task.sleep(nanoseconds: 150_000_000)
                if shouldFail {
                    throw TransmissionError.rpcError(message: "Connection timed out")
                }
                return [torrent]
            }
            func fetchSessionStats() async throws -> SessionStats {
                SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1)
            }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {}
        }

        let torrent = makeSampleTorrent()
        let client = SlowFailingClient(torrent: torrent)

        let vm = TorrentDetailViewModel(
            torrent: torrent,
            client: client,
            initialConnectionError: "Previous list connection error"
        )

        // Error must be visible immediately on initialization before refresh() runs or finishes
        XCTAssertEqual(vm.errorMessage, "Previous list connection error")

        let refreshTask = Task { await vm.refresh() }
        await Task.yield()
        XCTAssertTrue(vm.isLoading)
        XCTAssertEqual(vm.errorMessage, "Previous list connection error")

        await refreshTask.value
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.errorMessage, TransmissionError.rpcError(message: "Connection timed out").localizedDescription)

        // When connectivity returns, refresh clears the carried-over connection error
        client.shouldFail = false
        await vm.refresh()
        XCTAssertNil(vm.errorMessage)
    }

    func testConnectionErrorSyncsBetweenListAndDetailViaAppEnvironment() async {
        let client = MockTransmissionClient(
            initialTorrents: [makeSampleTorrent()],
            simulatedDelayNanoseconds: 0
        )
        let environment = AppEnvironment()
        let listVM = TorrentListViewModel(client: client, environment: environment)

        client.shouldFailWithError = .rpcError(message: "Connection refused")
        await listVM.pollOnce()
        XCTAssertNotNil(listVM.connectionErrorMessage)

        // Opening detail carries list connection error immediately before onAppear attaches environment
        let detailVM = TorrentDetailViewModel(
            torrent: makeSampleTorrent(),
            client: client,
            initialConnectionError: listVM.connectionErrorMessage
        )
        XCTAssertEqual(detailVM.errorMessage, listVM.connectionErrorMessage)

        // Attaching shared AppEnvironment keeps list & detail synchronized
        detailVM.environment = environment
        XCTAssertEqual(detailVM.errorMessage, listVM.errorMessage)

        // Recovery on detail clears list error immediately as well
        client.shouldFailWithError = nil
        await detailVM.refresh()
        XCTAssertNil(detailVM.errorMessage)
        XCTAssertNil(listVM.errorMessage)

        // Connection failure on detail updates list error immediately as well
        client.shouldFailWithError = .rpcError(message: "Network lost")
        await detailVM.refresh()
        XCTAssertNotNil(detailVM.errorMessage)
        XCTAssertEqual(listVM.errorMessage, detailVM.errorMessage)
    }

    func testDetailActionErrorsSeparateFromConnectionErrorsAndPersistAcrossRefresh() async {
        final class ActionFailingDetailClient: TransmissionClientProtocol, @unchecked Sendable {
            var shouldFailFetch = false
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                if shouldFailFetch {
                    throw TransmissionError.rpcError(message: "Connection lost")
                }
                return [Torrent(id: 1, name: "ubuntu.iso", status: .stopped, files: [TorrentFile(id: 0, name: "ubuntu.iso")], labels: ["linux"])]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws { throw TransmissionError.rpcError(message: "Start rejected") }
            func stopTorrents(ids: [Int]) async throws { throw TransmissionError.rpcError(message: "Stop rejected") }
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws { throw TransmissionError.rpcError(message: "Delete rejected") }
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws { throw TransmissionError.rpcError(message: "Tags rejected") }
            func renamePath(torrentId: Int, path: String, name: String) async throws { throw TransmissionError.rpcError(message: "Rename rejected") }
        }

        let client = ActionFailingDetailClient()
        let environment = AppEnvironment()
        let vm = TorrentDetailViewModel(
            torrent: Torrent(id: 1, name: "ubuntu.iso", status: .stopped, files: [TorrentFile(id: 0, name: "ubuntu.iso")], labels: ["linux"]),
            client: client,
            environment: environment
        )

        // Tag add failure sets actionErrorMessage and rolls back, while healthy refresh keeps action error until dismissed
        await vm.addTag("new")
        XCTAssertEqual(vm.torrent.labels, ["linux"])
        XCTAssertTrue(vm.actionErrorMessage?.contains("Tags rejected") == true)
        XCTAssertEqual(environment.actionErrorMessage, vm.actionErrorMessage)
        XCTAssertNil(vm.connectionErrorMessage)

        await vm.refresh()
        XCTAssertNotNil(vm.actionErrorMessage)
        vm.dismissActionError()
        XCTAssertNil(vm.actionErrorMessage)
        XCTAssertNil(environment.actionErrorMessage)

        // Tag remove failure
        await vm.removeTag("linux")
        XCTAssertEqual(vm.torrent.labels, ["linux"])
        XCTAssertTrue(vm.actionErrorMessage?.contains("Tags rejected") == true)
        vm.dismissActionError()

        // Rename torrent & file failures
        await vm.renameTorrent(newName: "fedora.iso")
        XCTAssertTrue(vm.actionErrorMessage?.contains("Rename rejected") == true)
        vm.dismissActionError()

        await vm.renameFile(path: "ubuntu.iso", newName: "fedora.iso")
        XCTAssertTrue(vm.actionErrorMessage?.contains("Rename rejected") == true)
        vm.dismissActionError()

        // Start & stop failures
        await vm.start()
        XCTAssertTrue(vm.actionErrorMessage?.contains("Start rejected") == true)
        vm.dismissActionError()

        await vm.stop()
        XCTAssertTrue(vm.actionErrorMessage?.contains("Stop rejected") == true)
        vm.dismissActionError()

        // Delete failure
        do {
            try await vm.delete(deleteLocalData: false)
            XCTFail("Expected delete to throw")
        } catch {
            XCTAssertTrue(vm.actionErrorMessage?.contains("Delete rejected") == true)
        }
        vm.dismissActionError()

        // Polling failure populates connectionErrorMessage and recovery clears it
        client.shouldFailFetch = true
        await vm.refresh()
        XCTAssertTrue(vm.connectionErrorMessage?.contains("Connection lost") == true)
        XCTAssertNil(vm.actionErrorMessage)

        client.shouldFailFetch = false
        await vm.refresh()
        XCTAssertNil(vm.connectionErrorMessage)
    }
}
