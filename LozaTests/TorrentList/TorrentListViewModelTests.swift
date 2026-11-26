//
//  TorrentListViewModelTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 29.10.2026.
//

import XCTest
import SwiftUI
import Observation
import os
@testable import Loza

@MainActor
final class TorrentListViewModelTests: XCTestCase {

    private func makeSampleTorrents() -> [Torrent] {
        [
            Torrent(
                id: 1,
                name: "Ubuntu 24.04 Desktop amd64",
                status: .download,
                rateDownload: 4_500_000,
                rateUpload: 120_000,
                percentDone: 0.5,
                totalSize: 6_000_000_000,
                trackers: [TorrentTracker(id: 1, announce: "https://torrent.ubuntu.com/announce")],
                labels: ["OS", "Linux"]
            ),
            Torrent(
                id: 2,
                name: "Debian 12 Netinst",
                status: .downloadWait,
                rateDownload: 0,
                rateUpload: 0,
                percentDone: 0.1,
                totalSize: 700_000_000,
                trackers: [TorrentTracker(id: 2, announce: "http://bttracker.debian.org:6969/announce")],
                labels: ["OS", "Linux"]
            ),
            Torrent(
                id: 3,
                name: "Fedora 40 Workstation Live",
                status: .seed,
                rateDownload: 0,
                rateUpload: 1_200_000,
                percentDone: 1.0,
                totalSize: 2_000_000_000,
                trackers: [TorrentTracker(id: 3, announce: "https://torrent.fedoraproject.org/announce")],
                labels: ["OS"]
            ),
            Torrent(
                id: 4,
                name: "CentOS Stream 9",
                status: .seedWait,
                rateDownload: 0,
                rateUpload: 0,
                percentDone: 1.0,
                totalSize: 1_500_000_000,
                trackers: [TorrentTracker(id: 4, announce: "https://torrent.ubuntu.com/announce")],
                labels: ["Server"]
            ),
            Torrent(
                id: 5,
                name: "Arch Linux 2024",
                status: .stopped,
                rateDownload: 0,
                rateUpload: 0,
                percentDone: 0.35,
                totalSize: 1_100_000_000,
                trackers: [TorrentTracker(id: 5, announce: "https://archlinux.org/announce")],
                labels: ["Linux"]
            ),
            Torrent(
                id: 6,
                name: "LibreOffice dmg",
                status: .stopped,
                rateDownload: 0,
                rateUpload: 0,
                percentDone: 0.2,
                totalSize: 300_000_000,
                errorString: "Tracker returned 404",
                trackers: [],
                labels: ["Apps"]
            ),
            Torrent(
                id: 7,
                name: "Alpine Linux Standard",
                status: .check,
                rateDownload: 0,
                rateUpload: 0,
                percentDone: 0.05,
                totalSize: 200_000_000,
                trackers: [TorrentTracker(id: 7, announce: "https://alpine.org/announce")],
                labels: []
            )
        ]
    }

    // MARK: - Filter Tests

    private func makeLargeServerTorrents() -> [Torrent] {
        (0..<350).map { index in
            Torrent(
                id: index,
                name: "Ubuntu \(index)",
                status: .download,
                downloadDir: "/downloads/folder\(index % 50)",
                trackers: [TorrentTracker(id: 1, announce: "https://torrent.ubuntu.com/announce")],
                labels: ["Linux"]
            )
        }
    }

    func testTransferUpdatesDoNotInvalidateFilterOptionsOrCounts() {
        let vm = TorrentListViewModel()
        vm.torrents = makeLargeServerTorrents()
        let invalidated = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = vm.availableFolders
            _ = vm.availableTags
            _ = vm.availableTrackers
            _ = vm.count(forFolder: "/downloads/folder0")
            _ = vm.count(forStatus: .downloading)
            _ = vm.count(forTag: "Linux")
            _ = vm.count(forTracker: "torrent.ubuntu.com")
        } onChange: {
            invalidated.withLock { $0 = true }
        }

        var updated = vm.torrents
        for index in updated.indices {
            updated[index].rateDownload = 1_000_000
            updated[index].percentDone = 0.5
        }
        vm.torrents = updated

        XCTAssertFalse(invalidated.withLock { $0 })
        XCTAssertEqual(vm.availableFolders.count, 50)
        XCTAssertEqual(vm.count(forFolder: "/downloads/folder0"), 7)
        XCTAssertEqual(vm.count(forStatus: .downloading), 350)
        XCTAssertEqual(vm.filteredTorrents.first?.rateDownload, 1_000_000)
    }

    func testPollingPreservesFolderSelectionWhenTorrentsExchangeDirectories() async {
        let original = [
            Torrent(id: 1, name: "Ubuntu", downloadDir: "/downloads/Linux"),
            Torrent(id: 2, name: "LibreOffice", downloadDir: "/downloads/Apps")
        ]
        let client = MockTransmissionClient(initialTorrents: original, simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: client)
        await vm.pollOnce()
        vm.selectedFolders = ["/downloads/Linux"]

        var updated = original
        updated[0].downloadDir = "/downloads/Apps"
        updated[1].downloadDir = "/downloads/Linux"
        client.setTorrents(updated)
        await vm.pollOnce()

        XCTAssertEqual(vm.selectedFolders, ["/downloads/Linux"])
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2])
        XCTAssertEqual(vm.count(forFolder: "/downloads/Linux"), 1)
    }

    func testLargeServerFilterReadPerformance() {
        let vm = TorrentListViewModel()
        vm.torrents = makeLargeServerTorrents()
        measure {
            var total = 0
            for _ in 0..<10 {
                for folder in vm.availableFolders {
                    total += vm.count(forFolder: folder.path)
                }
                for status in TorrentStatusCategory.allCases {
                    total += vm.count(forStatus: status)
                }
                for tag in vm.availableTags {
                    total += vm.count(forTag: tag)
                }
                for tracker in vm.availableTrackers {
                    total += vm.count(forTracker: tracker)
                }
                total += vm.filteredTorrents.count
            }
            XCTAssertEqual(total, 17_500)
        }
    }

    func testPreparedFilterMetadataRefreshesAfterInPlaceEdits() {
        let vm = TorrentListViewModel()
        vm.torrents = [Torrent(id: 1, name: "Ubuntu", downloadDir: "/downloads/Linux")]
        vm.selectedFolders = ["/downloads/Linux"]

        vm.torrents[0] = Torrent(
            id: 1,
            name: "Ubuntu",
            status: .download,
            errorString: "Tracker unavailable",
            downloadDir: " /downloads/Distros/// ",
            trackers: [
                TorrentTracker(id: 1, announce: "https://torrent.ubuntu.com/announce"),
                TorrentTracker(id: 2, announce: "https://torrent.ubuntu.com/other")
            ],
            labels: ["Linux", "Linux", " Linux ", " "]
        )

        XCTAssertTrue(vm.selectedFolders.isEmpty)
        XCTAssertEqual(vm.availableFolders, [TorrentFolderOption(path: "/downloads/Distros", title: "Distros")])
        XCTAssertEqual(vm.availableTags, ["Linux"])
        XCTAssertEqual(vm.availableTrackers, ["torrent.ubuntu.com"])
        XCTAssertEqual(vm.count(forFolder: "/downloads/Linux"), 0)
        XCTAssertEqual(vm.count(forFolder: "/downloads/Distros"), 1)
        XCTAssertEqual(vm.count(forTag: "Linux"), 1)
        XCTAssertEqual(vm.count(forTag: " Linux "), 1)
        XCTAssertEqual(vm.count(forTracker: "torrent.ubuntu.com"), 1)
        XCTAssertEqual(vm.count(forStatus: .downloading), 1)
        XCTAssertEqual(vm.count(forStatus: .error), 1)
        XCTAssertEqual(vm.count(forStatus: .paused), 0)

        vm.torrents.removeAll()
        XCTAssertTrue(vm.availableFolders.isEmpty)
        XCTAssertTrue(vm.availableTags.isEmpty)
        XCTAssertTrue(vm.availableTrackers.isEmpty)
        XCTAssertTrue(vm.filteredTorrents.isEmpty)
        XCTAssertEqual(vm.count(forTag: "Linux"), 0)
        XCTAssertEqual(vm.count(forStatus: .downloading), 0)
    }

    func testCachedResultsFollowLargeServerSelectionsSearchRenamesAndReordering() {
        let vm = TorrentListViewModel()
        vm.torrents = makeLargeServerTorrents()
        vm.selectedFolders = ["/downloads/folder0"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [0, 50, 100, 150, 200, 250, 300])
        vm.searchQuery = " Ubuntu 100 "
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [100])

        var renamed = vm.torrents[100]
        renamed.name = "Fedora"
        vm.applyRenamedTorrent(renamed)
        XCTAssertTrue(vm.filteredTorrents.isEmpty)
        vm.searchQuery = ""
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [100, 0, 50, 150, 200, 250, 300])
        vm.torrents.reverse()
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [100, 0, 50, 150, 200, 250, 300])

        vm.resetFilters()
        XCTAssertEqual(vm.filteredTorrents.count, 350)
        XCTAssertEqual(vm.filteredTorrents.first?.id, 100)
    }

    func testUnchangedPollDoesNotInvalidatePreparedResults() async {
        let client = MockTransmissionClient(initialTorrents: makeLargeServerTorrents(), simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: client)
        await vm.pollOnce()
        let invalidated = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = vm.filteredTorrents
            _ = vm.availableFolders
        } onChange: {
            invalidated.withLock { $0 = true }
        }

        await vm.pollOnce()

        XCTAssertFalse(invalidated.withLock { $0 })
        XCTAssertEqual(vm.filteredTorrents.count, 350)
    }

    func testFilterImplicitAll() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = []

        XCTAssertFalse(vm.hasActiveFilters)
        XCTAssertEqual(vm.filteredTorrents.count, 7)
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [7, 5, 4, 2, 3, 6, 1])
    }

    func testTorrentsSortedByName() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = [
            Torrent(id: 1, name: "Ubuntu 24.10"),
            Torrent(id: 2, name: "Ubuntu 24.2"),
            Torrent(id: 3, name: "alpine linux"),
            Torrent(id: 4, name: "Fedora Workstation")
        ]

        // Natural case-insensitive alphabetical sort: alpine -> Fedora -> Ubuntu 24.2 -> Ubuntu 24.10
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [3, 4, 2, 1])
    }

    func testFilterDownloading() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = [.downloading]

        XCTAssertTrue(vm.hasActiveFilters)
        let ids = vm.filteredTorrents.map(\.id)
        XCTAssertEqual(ids, [2, 1])
    }

    func testFilterMultipleStatuses() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = [.downloading, .seeding]

        let ids = vm.filteredTorrents.map(\.id)
        XCTAssertEqual(ids, [4, 2, 3, 1])
    }

    func testFilterSeeding() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = [.seeding]

        let ids = vm.filteredTorrents.map(\.id)
        XCTAssertEqual(ids, [4, 3])
    }

    func testFilterPaused() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = [.paused]

        let ids = vm.filteredTorrents.map(\.id)
        XCTAssertEqual(ids, [5, 6])
    }

    func testFilterError() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()
        vm.selectedStatuses = [.error]

        let ids = vm.filteredTorrents.map(\.id)
        XCTAssertEqual(ids, [6])
    }

    func testFilterTags() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        XCTAssertEqual(vm.availableTags, ["Apps", "Linux", "OS", "Server"])

        // Single tag: Server
        vm.selectedTags = ["Server"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [4])

        // Multiple tags: OS or Apps
        vm.selectedTags = ["OS", "Apps"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2, 3, 6, 1])
    }

    func testFilterTrackers() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        XCTAssertTrue(vm.availableTrackers.contains("torrent.ubuntu.com"))
        XCTAssertTrue(vm.availableTrackers.contains("bttracker.debian.org"))

        // Single tracker
        vm.selectedTrackers = ["bttracker.debian.org"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2])

        // Multiple trackers
        vm.selectedTrackers = ["bttracker.debian.org", "torrent.fedoraproject.org"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2, 3])
    }

    func testCompoundFiltering() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        // Status: Downloading AND Tag: Linux AND Tracker: torrent.ubuntu.com
        vm.selectedStatuses = [.downloading]
        vm.selectedTags = ["Linux"]
        vm.selectedTrackers = ["torrent.ubuntu.com"]

        XCTAssertEqual(vm.filteredTorrents.map(\.id), [1])
    }

    func testResetFilters() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        vm.selectedStatuses = [.downloading]
        vm.selectedTags = ["Linux"]
        vm.selectedTrackers = ["torrent.ubuntu.com"]
        XCTAssertTrue(vm.hasActiveFilters)

        vm.resetFilters()

        XCTAssertFalse(vm.hasActiveFilters)
        XCTAssertTrue(vm.selectedStatuses.isEmpty)
        XCTAssertTrue(vm.selectedTags.isEmpty)
        XCTAssertTrue(vm.selectedTrackers.isEmpty)
        XCTAssertEqual(vm.filteredTorrents.count, 7)
    }

    func testPruneStaleFiltersWhenLastTagRemoved() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        let torrent = Torrent(id: 1, name: "Test", labels: ["UniqueTag"])
        vm.torrents = [torrent]
        vm.selectedTags = ["UniqueTag"]
        XCTAssertTrue(vm.hasActiveFilters)
        XCTAssertEqual(vm.filteredTorrents.count, 1)

        // Remove the unique tag from the torrent
        vm.updateTorrentLabels(id: 1, labels: [])

        // Filter should automatically prune UniqueTag
        XCTAssertFalse(vm.hasActiveFilters)
        XCTAssertTrue(vm.selectedTags.isEmpty)
        XCTAssertEqual(vm.filteredTorrents.count, 1)
    }

    func testFolderOptionsNormalizationAndRootHandling() {
        XCTAssertEqual(TorrentFolderOption.normalize("/downloads/Фільми/"), "/downloads/Фільми")
        XCTAssertEqual(TorrentFolderOption.normalize("  /downloads/Фільми///  "), "/downloads/Фільми")
        XCTAssertEqual(TorrentFolderOption.normalize("/"), "/")
        XCTAssertEqual(TorrentFolderOption.normalize("///"), "/")
        XCTAssertNil(TorrentFolderOption.normalize(nil))
        XCTAssertNil(TorrentFolderOption.normalize("   "))

        let torrents = [
            Torrent(id: 1, name: "Movie A", downloadDir: "/downloads/Фільми"),
            Torrent(id: 2, name: "Movie B", downloadDir: "/downloads/Фільми/"),
            Torrent(id: 3, name: "Root File", downloadDir: "/"),
            Torrent(id: 4, name: "No Dir", downloadDir: nil),
            Torrent(id: 5, name: "Blank Dir", downloadDir: "   ")
        ]

        let options = TorrentFolderOption.options(from: torrents)
        XCTAssertEqual(options, [
            TorrentFolderOption(path: "/", title: "/"),
            TorrentFolderOption(path: "/downloads/Фільми", title: "Фільми")
        ])
    }

    func testFolderOptionsCollisionDisambiguationAndSorting() {
        let torrents = [
            Torrent(id: 1, name: "A", downloadDir: "/mnt/a/shared/Фільми"),
            Torrent(id: 2, name: "B", downloadDir: "/mnt/b/shared/Фільми"),
            Torrent(id: 3, name: "C", downloadDir: "/downloads/Серіали"),
            Torrent(id: 4, name: "D", downloadDir: "/downloads/Фільми/4K")
        ]

        let options = TorrentFolderOption.options(from: torrents)
        XCTAssertEqual(options, [
            TorrentFolderOption(path: "/downloads/Фільми/4K", title: "4K"),
            TorrentFolderOption(path: "/mnt/a/shared/Фільми", title: "a/shared/Фільми"),
            TorrentFolderOption(path: "/mnt/b/shared/Фільми", title: "b/shared/Фільми"),
            TorrentFolderOption(path: "/downloads/Серіали", title: "Серіали")
        ])
    }

    func testFilterFoldersSingleMultipleSubfolderAndNil() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = [
            Torrent(id: 1, name: "Alpha Movie", status: .download, downloadDir: "/downloads/Фільми", labels: ["HD"]),
            Torrent(id: 2, name: "Beta Movie", status: .seed, downloadDir: "/downloads/Фільми/", labels: ["HD"]),
            Torrent(id: 3, name: "Gamma 4K", status: .download, downloadDir: "/downloads/Фільми/4K", labels: ["HD"]),
            Torrent(id: 4, name: "Delta Series", status: .download, downloadDir: "/downloads/Серіали", labels: ["TV"]),
            Torrent(id: 5, name: "Epsilon Nil", status: .download, downloadDir: nil, labels: ["HD"])
        ]

        XCTAssertEqual(vm.count(forFolder: "/downloads/Фільми"), 2)
        XCTAssertEqual(vm.count(forFolder: "/downloads/Фільми/4K"), 1)
        XCTAssertEqual(vm.count(forFolder: "/downloads/Серіали"), 1)

        // Single folder excludes subfolders and nil downloadDir
        vm.toggleFolder("/downloads/Фільми")
        XCTAssertTrue(vm.hasActiveFilters)
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [1, 2])

        // Multi-select OR within Folders
        vm.toggleFolder("/downloads/Серіали")
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [1, 2, 4])

        // Compound AND across Status, Folders, and Tags
        vm.selectedStatuses = [.downloading]
        vm.selectedTags = ["HD"]
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [1])

        // Reset clears selectedFolders
        vm.resetFilters()
        XCTAssertTrue(vm.selectedFolders.isEmpty)
        XCTAssertFalse(vm.hasActiveFilters)
        XCTAssertEqual(vm.filteredTorrents.count, 5)
    }

    func testPruneStaleFolderFiltersWhenDirectoryDisappears() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = [
            Torrent(id: 1, name: "Movie", downloadDir: "/downloads/Фільми"),
            Torrent(id: 2, name: "Series", downloadDir: "/downloads/Серіали")
        ]
        vm.selectedFolders = ["/downloads/Фільми", "/downloads/Серіали"]

        vm.torrents = [
            Torrent(id: 2, name: "Series", downloadDir: "/downloads/Серіали")
        ]

        XCTAssertEqual(vm.selectedFolders, ["/downloads/Серіали"])
        XCTAssertTrue(vm.hasActiveFilters)

        vm.torrents = []
        XCTAssertTrue(vm.selectedFolders.isEmpty)
        XCTAssertFalse(vm.hasActiveFilters)
    }

    func testPruneSkipsCandidateEvaluationWhenSelectionIsEmpty() {
        var evaluated = false
        var emptySelection: Set<String> = []

        TorrentListViewModel.prune(&emptySelection, to: {
            evaluated = true
            return ["/downloads/Фільми"]
        }())

        XCTAssertFalse(evaluated)
        XCTAssertTrue(emptySelection.isEmpty)

        var activeSelection: Set<String> = ["/downloads/Фільми", "/downloads/Old"]
        TorrentListViewModel.prune(&activeSelection, to: {
            evaluated = true
            return ["/downloads/Фільми"]
        }())

        XCTAssertTrue(evaluated)
        XCTAssertEqual(activeSelection, ["/downloads/Фільми"])
    }

    // MARK: - Search Query Tests

    func testSearchQueryFiltering() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        // 1. Exact case match
        vm.searchQuery = "Ubuntu"
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [1])

        // 2. Case-insensitive search (Alpine Linux Standard = 7, Arch Linux 2024 = 5)
        vm.searchQuery = "linux"
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [7, 5])

        // 3. Search with surrounding whitespace
        vm.searchQuery = "  Debian  "
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2])

        // 4. Combined with category filter
        vm.selectedStatuses = [.downloading]
        vm.searchQuery = "debian"
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2])

        vm.searchQuery = "arch"
        XCTAssertTrue(vm.filteredTorrents.isEmpty)

        // 5. Empty search resets to full category filter
        vm.searchQuery = "   "
        XCTAssertEqual(vm.filteredTorrents.map(\.id), [2, 1])
    }

    // MARK: - Count for Filter Tests

    func testCountForFilters() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.torrents = makeSampleTorrents()

        XCTAssertEqual(vm.count(forStatus: .downloading), 2)
        XCTAssertEqual(vm.count(forStatus: .seeding), 2)
        XCTAssertEqual(vm.count(forStatus: .paused), 2)
        XCTAssertEqual(vm.count(forStatus: .error), 1)

        XCTAssertEqual(vm.count(forTag: "OS"), 3)
        XCTAssertEqual(vm.count(forTag: "Linux"), 3)
        XCTAssertEqual(vm.count(forTag: "Server"), 1)

        XCTAssertEqual(vm.count(forTracker: "torrent.ubuntu.com"), 2)
    }

    // MARK: - ScenePhase Polling Tests

    func testScenePhaseChanges() {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock, pollingInterval: 60)

        // Initially not polling
        XCTAssertFalse(vm.isPolling)

        // Active phase starts polling
        vm.handleScenePhaseChange(to: .active)
        XCTAssertTrue(vm.isPolling)

        // Background phase stops polling (0% battery drain)
        vm.handleScenePhaseChange(to: .background)
        XCTAssertFalse(vm.isPolling)

        // Inactive phase also stops polling
        vm.handleScenePhaseChange(to: .active)
        XCTAssertTrue(vm.isPolling)
        vm.handleScenePhaseChange(to: .inactive)
        XCTAssertFalse(vm.isPolling)

        // Stop polling manually
        vm.startPolling()
        XCTAssertTrue(vm.isPolling)
        vm.stopPolling()
        XCTAssertFalse(vm.isPolling)
    }

    // MARK: - Action Tests

    func testStartTorrent() async {
        let sample = Torrent(id: 42, name: "Test Torrent", status: .stopped, percentDone: 0.5)
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        XCTAssertEqual(vm.torrents.first?.status, .stopped)

        await vm.startTorrent(id: 42)

        XCTAssertEqual(vm.torrents.first?.status, .download)
    }

    func testStopTorrent() async {
        let sample = Torrent(id: 42, name: "Test Torrent", status: .download, percentDone: 0.5)
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        XCTAssertEqual(vm.torrents.first?.status, .download)

        await vm.stopTorrent(id: 42)

        XCTAssertEqual(vm.torrents.first?.status, .stopped)
    }

    func testToggleTorrentState() async {
        let sample = Torrent(id: 42, name: "Test Torrent", status: .stopped, percentDone: 0.5)
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        // Toggle stopped -> starts download
        await vm.toggleTorrentState(torrent: vm.torrents[0])
        XCTAssertEqual(vm.torrents.first?.status, .download)

        // Toggle running -> stops
        await vm.toggleTorrentState(torrent: vm.torrents[0])
        XCTAssertEqual(vm.torrents.first?.status, .stopped)
    }

    func testDeleteTorrentWithoutLocalData() async {
        let sample1 = Torrent(id: 10, name: "Keep Me", status: .stopped)
        let sample2 = Torrent(id: 20, name: "Delete Me", status: .download)
        let mock = MockTransmissionClient(initialTorrents: [sample1, sample2], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        XCTAssertEqual(vm.torrents.count, 2)

        vm.confirmDelete(for: sample2)
        XCTAssertTrue(vm.showDeleteConfirmation)
        XCTAssertEqual(vm.torrentToDelete?.id, 20)

        await vm.deleteTorrent(id: 20, deleteLocalData: false)

        XCTAssertEqual(vm.torrents.count, 1)
        XCTAssertEqual(vm.torrents.first?.id, 10)
        XCTAssertNil(vm.torrentToDelete)
        XCTAssertFalse(vm.showDeleteConfirmation)
    }

    func testDeleteTorrentWithLocalData() async {
        let sample = Torrent(id: 30, name: "Remove All", status: .seed)
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        XCTAssertEqual(vm.torrents.count, 1)

        await vm.deleteTorrent(id: 30, deleteLocalData: true)

        XCTAssertTrue(vm.torrents.isEmpty)
    }

    func testRefreshAndErrorHandling() async {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        mock.shouldFailWithError = .rpcError(message: "Connection refused")
        let vm = TorrentListViewModel(client: mock)

        await vm.refresh()

        XCTAssertNotNil(vm.errorMessage)
        XCTAssertTrue(vm.errorMessage?.contains("Connection refused") == true)

        // Recovery
        mock.shouldFailWithError = nil
        await vm.refresh()

        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.torrents.isEmpty)
    }

    func testResetForNewServerClearsErrorAndRefreshes() async {
        let mock = MockTransmissionClient(simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        vm.errorMessage = "401 Unauthorized"
        vm.torrents = [Torrent(id: 999, name: "Old Server Torrent", status: .download)]

        vm.resetForNewServer()

        XCTAssertNil(vm.errorMessage)
        XCTAssertTrue(vm.torrents.isEmpty)

        // Give the spawned task a moment to refresh from mock
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.torrents.isEmpty)
    }

    func testInitialLoadSetsHasLoadedOnceEvenWhenServerIsEmpty() async {
        let mock = MockTransmissionClient(initialTorrents: [], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)

        XCTAssertFalse(vm.hasLoadedOnce)
        await vm.refresh()

        XCTAssertTrue(vm.hasLoadedOnce)
        XCTAssertTrue(vm.torrents.isEmpty)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)
    }

    func testStartPollingShowsLoadingOnlyBeforeFirstSuccessAndRetriesSilentlyOnError() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 30_000_000)
        mock.shouldFailWithError = .rpcError(message: "Connection timed out")
        let vm = TorrentListViewModel(client: mock, pollingInterval: 0.05)

        vm.startPolling()
        await Task.yield()

        XCTAssertTrue(vm.isLoading)
        XCTAssertFalse(vm.hasLoadedOnce)

        // Wait for first failed attempt to finish
        try? await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertFalse(vm.hasLoadedOnce)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.isLoading)

        // Recover and wait for silent polling retry to succeed
        mock.shouldFailWithError = nil
        try? await Task.sleep(nanoseconds: 120_000_000)
        vm.stopPolling()

        XCTAssertTrue(vm.hasLoadedOnce)
        XCTAssertNil(vm.errorMessage)
        XCTAssertFalse(vm.torrents.isEmpty)
    }

    func testPostLoadFailurePreservesHasLoadedOnce() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)

        await vm.refresh()
        XCTAssertTrue(vm.hasLoadedOnce)
        XCTAssertNil(vm.errorMessage)

        mock.shouldFailWithError = .rpcError(message: "Network lost")
        await vm.pollOnce()

        XCTAssertTrue(vm.hasLoadedOnce)
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertFalse(vm.torrents.isEmpty)
    }

    func testResetForNewServerResetsHasLoadedOnce() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 50_000_000)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()
        XCTAssertTrue(vm.hasLoadedOnce)

        vm.resetForNewServer()
        XCTAssertFalse(vm.hasLoadedOnce)
        XCTAssertTrue(vm.torrents.isEmpty)

        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(vm.hasLoadedOnce)
        XCTAssertFalse(vm.torrents.isEmpty)
    }

    func testStoppingPollingDuringInitialLoadClearsLoadingWithoutSettingError() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 200_000_000)
        let vm = TorrentListViewModel(client: mock)

        vm.startPolling()
        await Task.yield()
        XCTAssertTrue(vm.isLoading)

        vm.stopPolling()
        try? await Task.sleep(nanoseconds: 30_000_000)

        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.hasLoadedOnce)
        XCTAssertNil(vm.errorMessage)
    }

    // MARK: - Rename Tests

    func testRenameTorrentSuccessUpdatesNameFilesAndResetsLoader() async {
        let sample = Torrent(
            id: 1,
            name: "ubuntu.iso",
            files: [TorrentFile(id: 0, name: "ubuntu.iso")]
        )
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        await vm.renameTorrent(id: 1, newName: "  ubuntu-custom.iso  ")

        XCTAssertEqual(vm.torrents.first?.name, "ubuntu-custom.iso")
        XCTAssertEqual(vm.torrents.first?.files.first?.name, "ubuntu-custom.iso")
        XCTAssertNil(vm.renamingTorrentId)
        XCTAssertNil(vm.errorMessage)
    }

    func testRenameTorrentInvalidOrUnchangedOrMissingClient() async {
        final class CountingClient: TransmissionClientProtocol, @unchecked Sendable {
            var renameCalls = 0
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                [Torrent(id: 1, name: "ubuntu.iso")]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {
                renameCalls += 1
            }
        }

        let countingClient = CountingClient()
        let vm = TorrentListViewModel(client: countingClient)
        await vm.refresh()

        await vm.renameTorrent(id: 1, newName: "  ubuntu.iso ")
        XCTAssertEqual(countingClient.renameCalls, 0)
        XCTAssertNil(vm.errorMessage)

        await vm.renameTorrent(id: 1, newName: "bad/name")
        XCTAssertEqual(countingClient.renameCalls, 0)
        XCTAssertEqual(vm.torrents.first?.name, "ubuntu.iso")
        XCTAssertNotNil(vm.errorMessage)

        let noClientVM = TorrentListViewModel(client: nil)
        noClientVM.torrents = [Torrent(id: 1, name: "ubuntu.iso")]
        await noClientVM.renameTorrent(id: 1, newName: "renamed.iso")
        XCTAssertNotNil(noClientVM.errorMessage)
    }

    func testRenameTorrentErrorSetsErrorMessageAndResetsLoader() async {
        let sample = Torrent(id: 1, name: "ubuntu.iso")
        let mock = MockTransmissionClient(initialTorrents: [sample], simulatedDelayNanoseconds: 0)
        let vm = TorrentListViewModel(client: mock)
        await vm.refresh()

        mock.shouldFailWithError = .rpcError(message: "Permission denied")
        await vm.renameTorrent(id: 1, newName: "new.iso")

        XCTAssertEqual(vm.torrents.first?.name, "ubuntu.iso")
        XCTAssertNotNil(vm.errorMessage)
        XCTAssertNil(vm.renamingTorrentId)
    }

    func testApplyRenamedTorrentUpdatesListInMemory() {
        let vm = TorrentListViewModel(client: nil)
        vm.torrents = [
            Torrent(id: 1, name: "old.iso"),
            Torrent(id: 2, name: "other.iso")
        ]

        let updated = Torrent(id: 1, name: "new.iso", files: [TorrentFile(id: 0, name: "new.iso")])
        vm.applyRenamedTorrent(updated)

        XCTAssertEqual(vm.torrents.first(where: { $0.id == 1 })?.name, "new.iso")
        XCTAssertEqual(vm.torrents.first(where: { $0.id == 1 })?.files.first?.name, "new.iso")
        XCTAssertEqual(vm.torrents.first(where: { $0.id == 2 })?.name, "other.iso")
    }

    func testRenamePreservesPollErrorWhenPostRenameFetchFails() async {
        final class RenameSucceedsPollFailsClient: TransmissionClientProtocol, @unchecked Sendable {
            var shouldFailFetch = false
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] {
                if shouldFailFetch {
                    throw TransmissionError.serverUnreachable(underlying: NSError(domain: "test", code: -1))
                }
                return [Torrent(id: 1, name: "old.iso")]
            }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws {}
            func stopTorrents(ids: [Int]) async throws {}
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {}
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws {}
        }

        let client = RenameSucceedsPollFailsClient()
        let vm = TorrentListViewModel(client: client)
        await vm.refresh()
        XCTAssertNil(vm.errorMessage)

        client.shouldFailFetch = true
        await vm.renameTorrent(id: 1, newName: "new.iso")

        XCTAssertNotNil(vm.errorMessage)
        XCTAssertNil(vm.renamingTorrentId)
    }

    func testListAndDetailRenameStateSynchronizeViaAppEnvironment() async {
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

        let singleFile = Torrent(id: 1, name: "ubuntu.iso", files: [TorrentFile(id: 0, name: "ubuntu.iso")])
        let multiFile = Torrent(
            id: 2,
            name: "MyAlbum",
            files: [
                TorrentFile(id: 0, name: "MyAlbum/01.flac"),
                TorrentFile(id: 1, name: "MyAlbum/02.flac")
            ]
        )
        let client = DelayedSyncMockClient(torrents: [singleFile, multiFile])
        let environment = AppEnvironment()

        let listVM = TorrentListViewModel(client: client)
        listVM.environment = environment
        listVM.torrents = [singleFile, multiFile]

        let singleDetailVM = TorrentDetailViewModel(torrent: singleFile, client: client)
        singleDetailVM.environment = environment

        // Start torrent rename from list -> Detail toolbar + single file row both reflect it and block conflicts
        let listTask = Task { await listVM.renameTorrent(id: 1, newName: "ubuntu-24.iso") }
        await Task.yield()

        XCTAssertTrue(listVM.isRenamingTorrent(id: 1))
        XCTAssertTrue(listVM.isAnyRenameInProgress(for: 1))
        XCTAssertTrue(singleDetailVM.isRenamingTorrent)
        XCTAssertEqual(singleDetailVM.renamingFilePath, "ubuntu.iso")
        XCTAssertTrue(singleDetailVM.isRenamingAny)

        await singleDetailVM.renameTorrent(newName: "conflict.iso")
        await singleDetailVM.renameFile(path: "ubuntu.iso", newName: "conflict2.iso")
        XCTAssertEqual(client.renameCalls, 1)

        await listTask.value
        XCTAssertFalse(listVM.isRenamingTorrent(id: 1))
        XCTAssertFalse(singleDetailVM.isRenamingTorrent)
        XCTAssertNil(singleDetailVM.renamingFilePath)

        // Start file rename inside multi-file torrent -> List swipe disables without showing card spinner
        let multiDetailVM = TorrentDetailViewModel(torrent: multiFile, client: client)
        multiDetailVM.environment = environment

        let fileTask = Task { await multiDetailVM.renameFile(path: "MyAlbum/01.flac", newName: "Track01.flac") }
        await Task.yield()

        XCTAssertEqual(multiDetailVM.renamingFilePath, "MyAlbum/01.flac")
        XCTAssertFalse(multiDetailVM.isRenamingTorrent)
        XCTAssertFalse(listVM.isRenamingTorrent(id: 2))
        XCTAssertTrue(listVM.isAnyRenameInProgress(for: 2))

        await listVM.renameTorrent(id: 2, newName: "OtherAlbum")
        XCTAssertEqual(client.renameCalls, 2)

        await fileTask.value
        XCTAssertFalse(listVM.isAnyRenameInProgress(for: 2))
    }

    func testConnectionErrorPropagatesToAppEnvironmentWhileActionErrorPersistsAcrossPollingAndCanBeDismissed() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 0)
        let environment = AppEnvironment()
        let vm = TorrentListViewModel(client: mock, environment: environment)

        await vm.refresh()
        XCTAssertNil(vm.errorMessage)
        XCTAssertNil(vm.actionErrorMessage)
        XCTAssertNil(vm.connectionErrorMessage)

        // Rename validation error populates actionErrorMessage without polluting connectionErrorMessage
        await vm.renameTorrent(id: 1, newName: "bad/name")
        XCTAssertNotNil(vm.actionErrorMessage)
        XCTAssertEqual(vm.actionErrorMessage, environment.actionErrorMessage)
        XCTAssertEqual(vm.errorMessage, vm.actionErrorMessage)
        XCTAssertNil(vm.connectionErrorMessage)
        XCTAssertNil(environment.connectionErrorMessage)

        // Background poll failure updates shared connectionErrorMessage while keeping unread actionErrorMessage
        mock.shouldFailWithError = .rpcError(message: "Server unreachable")
        await vm.pollOnce()
        XCTAssertNotNil(vm.actionErrorMessage)
        XCTAssertEqual(vm.connectionErrorMessage, environment.connectionErrorMessage)
        XCTAssertTrue(vm.connectionErrorMessage?.contains("Server unreachable") == true)
        XCTAssertEqual(vm.errorMessage, vm.actionErrorMessage)

        // Background poll recovery clears connectionErrorMessage without erasing unread actionErrorMessage
        mock.shouldFailWithError = nil
        await vm.pollOnce()
        XCTAssertNil(vm.connectionErrorMessage)
        XCTAssertNil(environment.connectionErrorMessage)
        XCTAssertNotNil(vm.actionErrorMessage)

        // Dismissing action error leaves connection state untouched
        mock.shouldFailWithError = .rpcError(message: "Server unreachable")
        await vm.pollOnce()
        vm.dismissActionError()
        XCTAssertNil(vm.actionErrorMessage)
        XCTAssertNil(environment.actionErrorMessage)
        XCTAssertEqual(vm.connectionErrorMessage, environment.connectionErrorMessage)
        XCTAssertEqual(vm.errorMessage, environment.connectionErrorMessage)

        // Poll recovery clears remaining shared connectionErrorMessage
        mock.shouldFailWithError = nil
        await vm.pollOnce()
        XCTAssertNil(vm.errorMessage)
        XCTAssertNil(vm.connectionErrorMessage)
        XCTAssertNil(environment.connectionErrorMessage)
    }

    func testActionRPCFailuresPopulateActionErrorWithoutPollWipingThem() async {
        let mock = MockTransmissionClient(initialTorrents: makeSampleTorrents(), simulatedDelayNanoseconds: 0)
        let environment = AppEnvironment()
        let vm = TorrentListViewModel(client: mock, environment: environment)

        await vm.refresh()
        XCTAssertNil(vm.actionErrorMessage)

        // Simulate RPC failure on startTorrent followed by healthy poll
        final class ActionOnlyFailingClient: TransmissionClientProtocol, @unchecked Sendable {
            func testConnection(config: ServerConfig) async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats { try await testConnection(config: config) }
            func fetchTorrents() async throws -> [Torrent] { [Torrent(id: 1, name: "ubuntu.iso", status: .stopped)] }
            func fetchSessionStats() async throws -> SessionStats { SessionStats(downloadSpeed: 0, uploadSpeed: 0, torrentCount: 1, activeTorrentCount: 0, pausedTorrentCount: 1) }
            func startTorrents(ids: [Int]) async throws { throw TransmissionError.rpcError(message: "Action blocked") }
            func stopTorrents(ids: [Int]) async throws { throw TransmissionError.rpcError(message: "Stop blocked") }
            func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws { throw TransmissionError.rpcError(message: "Delete blocked") }
            func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?) async throws {}
            func setTorrentLabels(ids: [Int], labels: [String]) async throws {}
            func renamePath(torrentId: Int, path: String, name: String) async throws { throw TransmissionError.rpcError(message: "Permission denied") }
        }

        let failingClient = ActionOnlyFailingClient()
        let actionVM = TorrentListViewModel(client: failingClient, environment: environment)
        await actionVM.refresh()

        await actionVM.startTorrent(id: 1)
        XCTAssertTrue(actionVM.actionErrorMessage?.contains("Action blocked") == true)
        XCTAssertNil(actionVM.connectionErrorMessage)
        actionVM.dismissActionError()

        await actionVM.stopTorrent(id: 1)
        XCTAssertTrue(actionVM.actionErrorMessage?.contains("Stop blocked") == true)
        XCTAssertNil(actionVM.connectionErrorMessage)
        actionVM.dismissActionError()

        await actionVM.deleteTorrent(id: 1, deleteLocalData: false)
        XCTAssertTrue(actionVM.actionErrorMessage?.contains("Delete blocked") == true)
        XCTAssertNil(actionVM.connectionErrorMessage)
        actionVM.dismissActionError()

        await actionVM.renameTorrent(id: 1, newName: "renamed.iso")
        XCTAssertTrue(actionVM.actionErrorMessage?.contains("Permission denied") == true)
        XCTAssertNil(actionVM.connectionErrorMessage)
    }
}
