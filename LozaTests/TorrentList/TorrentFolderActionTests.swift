import XCTest
@testable import Loza

@MainActor
final class TorrentFolderActionTests: XCTestCase {
    private let folder = TorrentFolderID.directory(TorrentFolderFixtures.linux)

    private func setup() -> (TorrentListViewModel, RecordingTransmissionClient) {
        let client = RecordingTransmissionClient(initialTorrents: TorrentFolderFixtures.torrents())
        let vm = TorrentListViewModel(client: client, preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.torrents = TorrentFolderFixtures.torrents()
        vm.isFolderGroupingEnabled = true
        vm.openFolder(folder)
        return (vm, client)
    }

    private func perform(_ action: TorrentFolderControlAction, on vm: TorrentListViewModel) async {
        guard let request = vm.prepareFolderControl(action, in: folder, targetIDs: vm.matchingTorrentIDs(in: folder), generation: vm.serverGeneration) else { return }
        await vm.performFolderControl(request)
    }

    func testMajorityAndTie() {
        for (paused, total, expected) in [(7,10,TorrentFolderControlAction.resume), (3,10,.pause), (5,10,.pause), (2,2,.resume), (0,2,.pause)] {
            let torrents = (0..<total).map { Torrent(id: $0, name: "Ubuntu", status: $0 < paused ? .stopped : .checkWait) }
            XCTAssertEqual(TorrentFolderControlAction.preferred(for: torrents), expected)
        }
        XCTAssertNil(TorrentFolderControlAction.preferred(for: []))
    }

    func testFilteredBatchIncludesDescendantsAndExcludesHiddenTorrents() async {
        let (vm, client) = setup()
        vm.selectedTags = ["Office"]
        XCTAssertEqual(vm.folderControlAction(for: folder), .resume)
        await perform(.resume, on: vm)
        let calls = await client.recordedCalls()
        XCTAssertEqual(calls, [.start([4,5])])
        XCTAssertEqual(vm.torrents.first { $0.id == 2 }?.status, .stopped)
        XCTAssertEqual(vm.torrents.first { $0.id == 3 }?.status, .seed)
    }

    func testPauseUsesOneBatchAndKeepsFilteredEmptyFolder() async {
        let (vm, client) = setup()
        vm.selectedStatuses = [.downloading]
        await perform(.pause, on: vm)
        let calls = await client.recordedCalls()
        XCTAssertEqual(calls, [.stop([1,6])])
        XCTAssertEqual(vm.currentFolderID, folder)
        XCTAssertTrue(vm.displayedTorrents.isEmpty)
        XCTAssertTrue(vm.folderRows.isEmpty)
        XCTAssertFalse(vm.folderBreadcrumbs.isEmpty)
    }

    func testEmptyTargetAndGlobalSearchDoNotSendRPC() async {
        let (vm, client) = setup()
        vm.selectedTags = ["missing"]
        await perform(.pause, on: vm)
        vm.resetFilters()
        vm.searchQuery = "Ubuntu"
        await perform(.pause, on: vm)
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
    }

    func testOverlappingActionsDoNotSendDuplicateRPC() async {
        let (vm, client) = setup()
        await client.holdNextMutation()
        let request = Task { await perform(.pause, on: vm) }
        await client.waitUntilMutationHeld()
        XCTAssertTrue(vm.isFolderBusy(folder))
        await perform(.resume, on: vm)
        await vm.startTorrent(id: 1)
        let calls = await client.recordedCalls()
        XCTAssertEqual(calls, [.stop([1,2,3,4,5,6])])
        await client.releaseMutation()
        await request.value
        XCTAssertFalse(vm.isFolderBusy(folder))
    }

    func testStalePollDoesNotUndoFolderPause() async {
        let (vm, client) = setup()
        await client.holdNextFetch()
        let oldPoll = Task { await vm.pollOnce() }
        await client.waitUntilFetchHeld()
        await perform(.pause, on: vm)
        await client.releaseFetch()
        await oldPoll.value
        XCTAssertTrue(vm.torrents.filter { (1...6).contains($0.id) }.allSatisfy { $0.status == .stopped })
    }

    func testFailedBatchRestoresServerStatusesAndReleasesReservation() async {
        let (vm, client) = setup()
        await client.failNextMutation(with: .rpcError(message: "Stop denied"))
        await perform(.pause, on: vm)
        XCTAssertEqual(vm.torrents.first { $0.id == 1 }?.status, .download)
        XCTAssertEqual(vm.torrents.first { $0.id == 3 }?.status, .seed)
        XCTAssertNotNil(vm.actionErrorMessage)
        XCTAssertFalse(vm.isFolderBusy(folder))
    }

    func testServerSwitchWhileBatchHeldDoesNotMutateNewServer() async {
        let (vm, client) = setup()
        let environment = AppEnvironment()
        vm.environment = environment
        await client.holdNextMutation()
        let request = Task { await perform(.pause, on: vm) }
        await client.waitUntilMutationHeld()
        environment.syncActiveServer()
        vm.torrents = [Torrent(id: 1, name: "Ubuntu on new server", status: .seed)]
        await client.releaseMutation()
        await request.value
        XCTAssertEqual(vm.torrents.map(\.name), ["Ubuntu on new server"])
        XCTAssertEqual(vm.torrents[0].status, .seed)
        XCTAssertNil(vm.actionErrorMessage)
    }

    func testDeletionCancelDoesNotSendRPC() async {
        let (vm, client) = setup()
        vm.requestFolderDeletion(folder)
        XCTAssertEqual(vm.pendingFolderDeletion?.remainingIDs, [1,2,3,4,5,6])
        vm.cancelFolderDeletion()
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(vm.torrents.count, 8)
    }

    func testDeletionFlagsAndFilteredTargets() async {
        for deleteData in [false, true] {
            let (vm, client) = setup()
            vm.selectedTags = ["Office"]
            vm.requestFolderDeletion(folder)
            await vm.confirmFolderDeletion(deleteLocalData: deleteData)
            let calls = await client.recordedCalls()
            XCTAssertEqual(calls, [.remove([4,5], deleteData)])
            XCTAssertEqual(Set(vm.torrents.map(\.id)), [1,2,3,6,7,8])
        }
    }

    func testDeletionSnapshotNeverExpands() async {
        let (vm, client) = setup()
        let ubuntu = TorrentFolderID.directory(TorrentFolderFixtures.linux + "/Ubuntu")
        vm.requestFolderDeletion(ubuntu)
        var updated = TorrentFolderFixtures.torrents()
        updated[1].downloadDir = "/elsewhere"
        updated.append(Torrent(id: 9, name: "Ubuntu new arrival", downloadDir: TorrentFolderFixtures.linux + "/Ubuntu"))
        await client.setTorrents(updated)
        await vm.pollOnce()
        XCTAssertEqual(vm.pendingFolderDeletion?.remainingIDs, [1])
        updated[1].downloadDir = TorrentFolderFixtures.linux + "/Ubuntu"
        await client.setTorrents(updated)
        await vm.pollOnce()
        XCTAssertEqual(vm.pendingFolderDeletion?.remainingIDs, [1])
        await vm.confirmFolderDeletion(deleteLocalData: false)
        let calls = await client.recordedCalls()
        XCTAssertEqual(calls, [.remove([1], false)])
        XCTAssertEqual(vm.matchingTorrentIDs(in: ubuntu), [2,9])
    }

    func testDeletionSnapshotShrinksWhenFilterNoLongerMatches() async {
        let (vm, client) = setup()
        vm.selectedTags = ["Office"]
        vm.requestFolderDeletion(folder)
        var updated = TorrentFolderFixtures.torrents()
        updated[3].labels = []
        await client.setTorrents(updated)
        await vm.pollOnce()
        XCTAssertEqual(vm.pendingFolderDeletion?.remainingIDs, [5])
        await vm.confirmFolderDeletion(deleteLocalData: false)
        let calls = await client.recordedCalls()
        XCTAssertEqual(calls, [.remove([5], false)])
    }

    func testDeletionWaitsForSuccessAndFallsBackToExistingAncestor() async {
        let (vm, client) = setup()
        let ubuntu = TorrentFolderID.directory(TorrentFolderFixtures.linux + "/Ubuntu")
        vm.openFolder(ubuntu)
        vm.requestFolderDeletion(ubuntu)
        await client.holdNextMutation()
        let request = Task { await vm.confirmFolderDeletion(deleteLocalData: true) }
        await client.waitUntilMutationHeld()
        XCTAssertNotNil(vm.torrents.first { $0.id == 1 })
        await client.releaseMutation()
        await request.value
        XCTAssertEqual(vm.currentFolderID, folder)
        XCTAssertFalse(vm.torrents.contains { [1,2].contains($0.id) })
    }

    func testDeletionFailurePreservesRowsAndShowsError() async {
        let (vm, client) = setup()
        vm.requestFolderDeletion(folder)
        await client.failNextMutation(with: .rpcError(message: "Remove denied"))
        await vm.confirmFolderDeletion(deleteLocalData: true)
        XCTAssertEqual(vm.torrents.count, 8)
        XCTAssertNotNil(vm.actionErrorMessage)
        XCTAssertFalse(vm.isFolderBusy(folder))
    }

    func testEmptyOrStaleDeletionDoesNotSendRPC() async {
        let (vm, client) = setup()
        vm.requestFolderDeletion(folder)
        vm.torrents = []
        await vm.confirmFolderDeletion(deleteLocalData: true)
        let emptyCalls = await client.recordedCalls()
        XCTAssertTrue(emptyCalls.isEmpty)
        vm.torrents = TorrentFolderFixtures.torrents()
        vm.requestFolderDeletion(folder)
        let environment = AppEnvironment()
        vm.environment = environment
        environment.syncActiveServer()
        await vm.confirmFolderDeletion(deleteLocalData: true)
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
        XCTAssertNil(vm.pendingFolderDeletion)
    }

}
