import XCTest
@testable import Loza

@MainActor
final class TorrentFolderPresentationTests: XCTestCase {
    private func makeVM() -> TorrentListViewModel {
        let defaults = UserDefaults(suiteName: "folder-tests-" + UUID().uuidString)!
        let vm = TorrentListViewModel(preferences: defaults)
        vm.torrents = TorrentFolderFixtures.torrents()
        vm.isFolderGroupingEnabled = true
        vm.openFolder(.directory(TorrentFolderFixtures.linux))
        return vm
    }

    func testSearchFromNestedFolderIncludesOtherRootAndRestoresFolder() {
        let vm = makeVM()
        vm.searchQuery = "Ubuntu"
        XCTAssertEqual(Set(vm.displayedTorrents.map(\.id)), [1,2,7])
        XCTAssertTrue(vm.folderRows.isEmpty)
        XCTAssertTrue(vm.folderBreadcrumbs.isEmpty)
        vm.searchQuery = ""
        XCTAssertEqual(vm.currentFolderID, .directory(TorrentFolderFixtures.linux))
        XCTAssertEqual(vm.displayedTorrents.map(\.id), [6])
        XCTAssertEqual(vm.folderRows.map(\.title), ["Fedora", "Office/LTS", "Ubuntu"])
    }

    func testWhitespaceQueryRestoresTree() {
        let vm = makeVM()
        vm.searchQuery = "  \n "
        XCTAssertFalse(vm.hasActiveSearch)
        XCTAssertEqual(vm.folderRows.count, 3)
    }

    func testSingleRootOpensAutomaticallyAndBecomesBreadcrumbRoot() {
        let vm = TorrentListViewModel(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.torrents = [
            Torrent(id: 1, name: "Ubuntu", status: .download, downloadDir: "/volume1/downloads/Ubuntu"),
            Torrent(id: 2, name: "Fedora", status: .stopped, downloadDir: "/volume1/downloads/Fedora")
        ]
        vm.isFolderGroupingEnabled = true
        let root = TorrentFolderID.directory("/volume1/downloads")
        XCTAssertEqual(vm.currentFolderID, root)
        XCTAssertEqual(vm.folderRows.map(\.title), ["Fedora", "Ubuntu"])
        XCTAssertEqual(vm.folderBreadcrumbs.map(\.id), [root])
        XCTAssertEqual(vm.folderBreadcrumbs.first?.title, "volume1/downloads")

        vm.selectedStatuses = [.paused]
        XCTAssertEqual(vm.currentFolderID, root, "A single filtered match must not redefine the root")
        XCTAssertEqual(vm.folderRows.map(\.title), ["Fedora"])
        vm.resetFilters()
        vm.openFolder(.directory("/volume1/downloads/Ubuntu"))
        XCTAssertEqual(vm.folderBreadcrumbs.map(\.id), [root, .directory("/volume1/downloads/Ubuntu")])
        vm.searchQuery = "Fedora"
        XCTAssertEqual(vm.displayedTorrents.map(\.id), [2])
        vm.searchQuery = ""
        XCTAssertEqual(vm.currentFolderID, .directory("/volume1/downloads/Ubuntu"))
        vm.openFolder(.root)
        XCTAssertEqual(vm.currentFolderID, root)
    }

    func testMultipleRootsUnknownOrDirectRootTorrentsKeepUniversalRoot() {
        for otherPath: String? in ["/archive", nil, "/"] {
            let vm = TorrentListViewModel(preferences: UserDefaults(suiteName: UUID().uuidString)!)
            vm.torrents = [Torrent(id: 1, name: "Ubuntu", status: .download, downloadDir: "/downloads"),
                           Torrent(id: 2, name: "Fedora", status: .stopped, downloadDir: otherPath)]
            vm.isFolderGroupingEnabled = true
            XCTAssertEqual(vm.currentFolderID, .root)
            XCTAssertEqual(vm.folderBreadcrumbs.first?.id, .root)
            vm.selectedStatuses = [.downloading]
            XCTAssertEqual(vm.folderRows.count, 1)
            XCTAssertEqual(vm.currentFolderID, .root, "Filtering other roots out must not hide the universal root")
        }
    }

    func testDifferentTopLevelDownloadsStaySeparate() {
        let vm = TorrentListViewModel(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.torrents = [Torrent(id: 1, name: "Ubuntu", downloadDir: "/DownloadsA/FolderA"),
                       Torrent(id: 2, name: "Fedora", downloadDir: "/DownloadsB/FolderB")]
        vm.isFolderGroupingEnabled = true
        XCTAssertEqual(vm.currentFolderID, .root)
        XCTAssertEqual(vm.folderRows.map(\.id), [.directory("/DownloadsA/FolderA"), .directory("/DownloadsB/FolderB")])
        XCTAssertEqual(vm.folderRows.map(\.count), [1, 1])
    }

    func testRootChangesWithFullTreeWithoutMovingAnExistingOpenFolder() {
        let vm = TorrentListViewModel(preferences: UserDefaults(suiteName: UUID().uuidString)!)
        vm.isFolderGroupingEnabled = true
        vm.torrents = [Torrent(id: 1, name: "Ubuntu", downloadDir: "/downloads/Ubuntu")]
        XCTAssertEqual(vm.currentFolderID, .directory("/downloads/Ubuntu"))
        XCTAssertEqual(vm.displayedTorrents.map(\.id), [1])
        vm.torrents.append(Torrent(id: 2, name: "Fedora", downloadDir: "/archive/Fedora"))
        XCTAssertEqual(vm.currentFolderID, .directory("/downloads/Ubuntu"))
        XCTAssertEqual(vm.folderBreadcrumbs.first?.id, .root)
        vm.openFolder(.root)
        XCTAssertEqual(vm.folderRows.count, 2)
        vm.torrents.removeAll { $0.id == 1 }
        XCTAssertEqual(vm.currentFolderID, .directory("/archive/Fedora"))
        XCTAssertEqual(vm.folderBreadcrumbs.map(\.id), [.directory("/archive/Fedora")])
        vm.torrents = []
        XCTAssertEqual(vm.currentFolderID, .root)
    }

    func testResetPreservesFolderGroupingAndQuery() {
        let vm = makeVM()
        vm.selectedTags = ["Office"]
        vm.searchQuery = "Ubuntu"
        XCTAssertTrue(vm.displayedTorrents.isEmpty)
        vm.resetFilters()
        XCTAssertEqual(vm.searchQuery, "Ubuntu")
        XCTAssertEqual(vm.currentFolderID, .directory(TorrentFolderFixtures.linux))
        XCTAssertTrue(vm.isFolderGroupingEnabled)
        XCTAssertEqual(Set(vm.displayedTorrents.map(\.id)), [1,2,7])
    }

    func testZeroMatchesDoesNotNavigate() {
        let vm = makeVM()
        vm.selectedTags = ["missing"]
        XCTAssertTrue(vm.displayedTorrents.isEmpty)
        XCTAssertTrue(vm.folderRows.isEmpty)
        XCTAssertEqual(vm.currentFolderID, .directory(TorrentFolderFixtures.linux))
        XCTAssertEqual(vm.folderBreadcrumbs.last?.id, vm.currentFolderID)
        vm.resetFilters()
        XCTAssertEqual(vm.folderRows.count, 3)
    }

    func testActualDisappearanceSelectsNearestAncestor() {
        let vm = makeVM()
        vm.openFolder(.directory(TorrentFolderFixtures.linux + "/Ubuntu"))
        vm.searchQuery = "Ubuntu"
        vm.torrents.removeAll { [1,2].contains($0.id) }
        vm.searchQuery = ""
        XCTAssertEqual(vm.currentFolderID, .directory(TorrentFolderFixtures.linux))
    }

    func testGroupingIsNotAnActiveFilterAndCountsOnlyMatches() {
        let vm = makeVM()
        XCTAssertFalse(vm.hasActiveFilters)
        vm.selectedStatuses = [.paused]
        XCTAssertEqual(vm.folderRows.map(\.count), [2,1])
        XCTAssertEqual(vm.matchingTorrentIDs(in: .directory(TorrentFolderFixtures.linux)), [2,4,5])
    }

    func testGroupingPreferencePersistsWithoutPersistingPath() {
        let defaults = UserDefaults(suiteName: "folder-prefs-" + UUID().uuidString)!
        let first = TorrentListViewModel(preferences: defaults)
        first.torrents = TorrentFolderFixtures.torrents()
        first.isFolderGroupingEnabled = true
        first.openFolder(.directory(TorrentFolderFixtures.linux))
        let second = TorrentListViewModel(preferences: defaults)
        XCTAssertTrue(second.isFolderGroupingEnabled)
        XCTAssertEqual(second.currentFolderID, .root)
        first.isFolderGroupingEnabled = false
        XCTAssertEqual(first.currentFolderID, .root)
    }

    func testTransferOnlyPollPreservesFolderRowsOnLargeSnapshot() {
        let vm = makeVM()
        vm.openFolder(.root)
        vm.torrents = (0..<350).map { Torrent(id: $0, name: "Ubuntu \($0)", downloadDir: "/data/folder\($0 % 50)") }
        let rows = vm.folderRows
        vm.torrents = vm.torrents.map { value in var value = value; value.rateDownload += 100; value.percentDone += 0.01; return value }
        XCTAssertEqual(vm.folderRows, rows)
        XCTAssertEqual(vm.currentFolderID, .directory("/data"))
        XCTAssertEqual(vm.folderRows.first?.count, 7)
        vm.openFolder(.directory("/data"))
        XCTAssertEqual(vm.folderRows.count, 50)
        XCTAssertTrue(vm.folderRows.allSatisfy { $0.count == 7 })
    }

    func testOldServerPollCannotReplaceNewSnapshot() async {
        let client = RecordingTransmissionClient(initialTorrents: TorrentFolderFixtures.torrents())
        let vm = TorrentListViewModel(client: client, preferences: UserDefaults(suiteName: UUID().uuidString)!)
        await client.holdNextFetch()
        let oldPoll = Task { await vm.pollOnce() }
        await client.waitUntilFetchHeld()
        await client.setTorrents([Torrent(id: 1, name: "New server Ubuntu", downloadDir: "/new")])
        vm.resetForNewServer()
        await vm.pollOnce()
        await client.releaseFetch()
        await oldPoll.value
        XCTAssertEqual(vm.torrents.map(\.name), ["New server Ubuntu"])
    }
}
