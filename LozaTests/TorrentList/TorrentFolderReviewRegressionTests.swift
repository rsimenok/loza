import XCTest
@testable import Loza

@MainActor
final class TorrentFolderReviewRegressionTests: XCTestCase {
    func testServerResetClearsSearchAndPendingTorrentPrompt() {
        let client = MockTransmissionClient(initialTorrents: [], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: client, preferences: UserDefaults(suiteName: UUID().uuidString)!)
        let torrent = Torrent(id: 1, name: "Ubuntu")
        vm.torrents = [torrent]
        vm.searchQuery = "Ubuntu"
        vm.confirmDelete(for: torrent)
        vm.resetForNewServer()
        XCTAssertEqual(vm.searchQuery, "")
        XCTAssertNil(vm.torrentToDelete)
        XCTAssertFalse(vm.showDeleteConfirmation)
    }

    func testCanonicallyEquivalentRemotePathsHaveDistinctTargets() {
        let composed = "/downloads/caf\u{e9}"
        let decomposed = "/downloads/cafe\u{301}"
        let a = TorrentFolderID.directory(composed)
        let b = TorrentFolderID.directory(decomposed)
        XCTAssertEqual(Set([a,b]).count, 2)
        let vm = TorrentListViewModel(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.isFolderGroupingEnabled = true
        vm.torrents = [Torrent(id: 1, name: "Ubuntu", downloadDir: composed), Torrent(id: 2, name: "Fedora", downloadDir: decomposed)]
        XCTAssertEqual(vm.matchingTorrentIDs(in: a), [1])
        XCTAssertEqual(vm.matchingTorrentIDs(in: b), [2])
        vm.requestFolderDeletion(a)
        XCTAssertEqual(vm.pendingFolderDeletion?.remainingIDs, [1])
        vm.cancelFolderDeletion()
        vm.torrents = [Torrent(id: 1, name: "Ubuntu", downloadDir: composed)]
        vm.torrents[0].downloadDir = decomposed
        XCTAssertTrue(vm.matchingTorrentIDs(in: a).isEmpty)
        XCTAssertEqual(vm.matchingTorrentIDs(in: b), [1])
    }

    func testStaleDetailDeleteDoesNotReturnSuccessToItsCaller() async {
        let environment = AppEnvironment()
        let torrent = Torrent(id: 1, name: "Ubuntu")
        let client = RecordingTransmissionClient(initialTorrents: [torrent])
        let detail = TorrentDetailViewModel(torrent: torrent, client: client, environment: environment)
        await client.holdNextMutation()
        let deletion = Task { () -> Bool in
            do { try await detail.delete(deleteLocalData: false); return true }
            catch { return false }
        }
        await client.waitUntilMutationHeld()
        environment.syncActiveServer()
        await client.releaseMutation()
        let returnedSuccess = await deletion.value
        XCTAssertFalse(returnedSuccess, "A stale success must not execute the caller's onDeleted/dismiss path")
        XCTAssertFalse(detail.isDeleted)
    }

    func testRenameDoesNotCallBackAfterServerSwitchDuringRefresh() async {
        let environment = AppEnvironment()
        let torrent = Torrent(id: 1, name: "Ubuntu")
        let client = RecordingTransmissionClient(initialTorrents: [torrent])
        let detail = TorrentDetailViewModel(torrent: torrent, client: client, environment: environment)
        let list = TorrentListViewModel(client: client, environment: environment)
        detail.onTorrentRenamed = { list.applyRenamedTorrent($0) }
        await client.holdNextFetch()
        let rename = Task { await detail.renameTorrent(newName: "Fedora") }
        await client.waitUntilFetchHeld()
        environment.syncActiveServer()
        list.torrents = [Torrent(id: 1, name: "New server Arch", downloadDir: "/new")]
        await client.releaseFetch()
        await rename.value
        XCTAssertEqual(list.torrents[0].name, "New server Arch")
        XCTAssertEqual(list.torrents[0].downloadDir, "/new")
    }

    func testOldTagCompletionsCannotChangeNewServerLabelsOrErrors() async {
        for removing in [false, true] {
            for failing in [false, true] {
                let environment = AppEnvironment()
                let torrent = Torrent(id: 1, name: "Ubuntu", labels: ["Old"])
                let client = RecordingTransmissionClient(initialTorrents: [torrent])
                let detail = TorrentDetailViewModel(torrent: torrent, client: client, environment: environment)
                let list = TorrentListViewModel(client: client, environment: environment)
                detail.onTagsChanged = { list.updateTorrentLabels(id: $0, labels: $1) }
                if failing { await client.failNextMutation(with: .rpcError(message: "Old server error")) }
                await client.holdNextMutation()
                let mutation = Task {
                    if removing { await detail.removeTag("Old") }
                    else { await detail.addTag("Added") }
                }
                await client.waitUntilMutationHeld()
                environment.syncActiveServer()
                environment.actionErrorMessage = "New server error"
                list.torrents = [Torrent(id: 1, name: "New server Arch", labels: ["New"])]
                await client.releaseMutation()
                await mutation.value
                XCTAssertEqual(list.torrents[0].labels, ["New"])
                XCTAssertEqual(environment.actionErrorMessage, "New server error")
            }
        }
    }

    func testStaleDetailCannotBeginTagMutation() async {
        let environment = AppEnvironment()
        let torrent = Torrent(id: 1, name: "Ubuntu", labels: ["Old"])
        let client = RecordingTransmissionClient(initialTorrents: [torrent])
        let detail = TorrentDetailViewModel(torrent: torrent, client: client, environment: environment)
        environment.syncActiveServer()
        await detail.addTag("Added")
        await detail.removeTag("Old")
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
    }

    func testQueuedFolderControlCannotExpandOrCrossServer() async throws {
        let environment = AppEnvironment()
        let oldTorrent = Torrent(id: 1, name: "Ubuntu", status: .download, downloadDir: "/downloads")
        let otherRoot = Torrent(id: 3, name: "LibreOffice", downloadDir: "/archive")
        let client = RecordingTransmissionClient(initialTorrents: [oldTorrent, otherRoot])
        let vm = TorrentListViewModel(client: client, environment: environment, preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.isFolderGroupingEnabled = true
        vm.torrents = [oldTorrent, otherRoot]
        let row = try XCTUnwrap(vm.folderRows.first { $0.id == .directory("/downloads") })
        let request = try XCTUnwrap(vm.prepareFolderControl(.pause, in: row.id, targetIDs: row.targetIDs, generation: row.generation))
        let expanded = [oldTorrent, Torrent(id: 2, name: "Fedora", status: .download, downloadDir: "/downloads"), otherRoot]
        await client.setTorrents(expanded)
        vm.torrents = expanded
        await vm.performFolderControl(request)
        let firstCalls = await client.recordedCalls()
        XCTAssertEqual(firstCalls, [.stop([1])])
        environment.syncActiveServer()
        vm.torrents = [Torrent(id: 1, name: "Arch on new server", status: .seed, downloadDir: "/downloads")]
        XCTAssertNil(vm.prepareFolderControl(.pause, in: row.id, targetIDs: row.targetIDs, generation: row.generation))
        await vm.performFolderControl(request)
        let finalCalls = await client.recordedCalls()
        XCTAssertEqual(finalCalls, firstCalls)
        XCTAssertEqual(vm.torrents[0].status, .seed)
    }

    func testCapturedSingleTorrentActionsRejectOldGeneration() async {
        let environment = AppEnvironment()
        let oldTorrent = Torrent(id: 1, name: "Ubuntu", status: .download)
        let client = RecordingTransmissionClient(initialTorrents: [oldTorrent])
        let vm = TorrentListViewModel(client: client, environment: environment)
        let oldGeneration = vm.serverGeneration
        environment.syncActiveServer()
        vm.torrents = [Torrent(id: 1, name: "New server Arch", status: .seed)]
        await vm.deleteTorrent(id: 1, deleteLocalData: true, expectedGeneration: oldGeneration)
        await vm.renameTorrent(id: 1, newName: "Old rename", expectedGeneration: oldGeneration)
        await vm.toggleTorrentState(torrent: oldTorrent, expectedGeneration: oldGeneration)
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(vm.torrents[0].name, "New server Arch")
    }
}
