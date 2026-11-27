import XCTest
@testable import Loza

@MainActor
final class TorrentOperationRegistryTests: XCTestCase {
    func testOverlappingAndEmptyReservationsAreRejected() throws {
        let registry = TorrentOperationRegistry()
        let generation = registry.generation
        let token = try XCTUnwrap(registry.acquire(ids: [1,2], kind: .stop, generation: generation))
        XCTAssertNil(registry.acquire(ids: [2,3], kind: .remove, generation: generation))
        XCTAssertNil(registry.acquire(ids: [], kind: .start, generation: generation))
        XCTAssertNotNil(registry.acquire(ids: [3], kind: .rename, generation: generation))
        registry.release(token)
        XCTAssertFalse(registry.isBusy(1))
        XCTAssertTrue(registry.isBusy(3))
    }

    func testOldTokenCannotReleaseNewGenerationReservation() throws {
        let registry = TorrentOperationRegistry()
        let previous = registry.generation
        let old = try XCTUnwrap(registry.acquire(ids: [1], kind: .stop, generation: previous))
        let next = UUID()
        registry.reset(for: next)
        XCTAssertNil(registry.acquire(ids: [1], kind: .start, generation: previous))
        XCTAssertNotNil(registry.acquire(ids: [1], kind: .start, generation: next))
        registry.release(old)
        XCTAssertTrue(registry.isBusy(1))
    }

    func testReservationBlocksListDetailAndRename() async throws {
        let environment = AppEnvironment()
        let client = RecordingTransmissionClient(initialTorrents: [Torrent(id: 1, name: "Ubuntu", status: .download)])
        let list = TorrentListViewModel(client: client, environment: environment)
        list.torrents = [Torrent(id: 1, name: "Ubuntu", status: .download)]
        let detail = TorrentDetailViewModel(torrent: list.torrents[0], client: client, environment: environment)
        let registry = environment.torrentOperations
        let token = try XCTUnwrap(registry.acquire(ids: [1], kind: .stop, generation: environment.clientUpdateToken))
        await list.stopTorrent(id: 1)
        await detail.stop()
        XCTAssertFalse(environment.beginRename(torrentId: 1, kind: .torrent))
        let calls = await client.recordedCalls()
        XCTAssertTrue(calls.isEmpty)
        XCTAssertEqual(detail.torrent.status, .download)
        registry.release(token)
        XCTAssertTrue(environment.beginRename(torrentId: 1, kind: .torrent))
        XCTAssertNil(registry.acquire(ids: [1], kind: .remove, generation: environment.clientUpdateToken))
    }

    func testOldRenameCompletionDoesNotClearNewRename() {
        let environment = AppEnvironment()
        let old = environment.clientUpdateToken
        XCTAssertTrue(environment.beginRename(torrentId: 1, kind: .torrent))
        environment.syncActiveServer()
        XCTAssertTrue(environment.beginRename(torrentId: 1, kind: .file("Ubuntu.iso")))
        environment.endRename(torrentId: 1, generation: old)
        XCTAssertEqual(environment.activeRename(for: 1), .file("Ubuntu.iso"))
        XCTAssertTrue(environment.torrentOperations.isBusy(1))
    }

    func testOldSingleMutationErrorDoesNotReachNewServer() async {
        let environment = AppEnvironment()
        let client = RecordingTransmissionClient(initialTorrents: [Torrent(id: 1, name: "Ubuntu")])
        let list = TorrentListViewModel(client: client, environment: environment)
        list.torrents = [Torrent(id: 1, name: "Ubuntu")]
        await client.failNextMutation(with: .rpcError(message: "Old server failure"))
        await client.holdNextMutation()
        let request = Task { await list.startTorrent(id: 1) }
        await client.waitUntilMutationHeld()
        environment.syncActiveServer()
        await client.releaseMutation()
        await request.value
        XCTAssertNil(environment.actionErrorMessage)
    }
}
