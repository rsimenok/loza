import XCTest
@testable import Loza

@MainActor
final class TorrentFolderTreeTests: XCTestCase {
    func testNormalizationAndUnknownPaths() {
        XCTAssertEqual(TorrentFolderTree.normalize(" /downloads//Linux/// "), "/downloads/Linux")
        XCTAssertEqual(TorrentFolderTree.normalize("///"), "/")
        XCTAssertNil(TorrentFolderTree.normalize("  "))
        XCTAssertNil(TorrentFolderTree.normalize(nil))
        let tree = TorrentFolderTree(torrents: [
            Torrent(id: 1, name: "Ubuntu", downloadDir: "/"),
            Torrent(id: 2, name: "Fedora"),
            Torrent(id: 3, name: "Arch", downloadDir: "downloads/Linux"),
            Torrent(id: 4, name: "LibreOffice", downloadDir: "/downloads/Linux")
        ])
        XCTAssertEqual(tree.node(.root)?.directTorrentIDs, [1])
        XCTAssertEqual(tree.node(.unknown)?.subtreeTorrentIDs, [2])
        XCTAssertEqual(tree.node(.directory("downloads/Linux"))?.subtreeTorrentIDs, [3])
        XCTAssertEqual(tree.node(.directory("/downloads/Linux"))?.subtreeTorrentIDs, [4])
    }

    func testCompressionStopsAtDirectTorrentOrBranch() {
        let tree = TorrentFolderTree(torrents: TorrentFolderFixtures.torrents())
        XCTAssertEqual(tree.branches(in: .root).first?.title, "volume1/Downloads/Linux")
        XCTAssertEqual(tree.node(.directory(TorrentFolderFixtures.linux))?.subtreeTorrentIDs, [1,2,3,4,5,6])
        let branches = tree.branches(in: .directory(TorrentFolderFixtures.linux))
        XCTAssertEqual(branches.map(\.title), ["Fedora", "Office/LTS", "Ubuntu"])
        XCTAssertEqual(branches[1].id, .directory(TorrentFolderFixtures.linux + "/Office/LTS"))
        XCTAssertEqual(tree.breadcrumbs(to: branches[1].id).map(\.id), [
            .root, .directory(TorrentFolderFixtures.linux), branches[1].id
        ])
    }

    func testLinuxDoesNotIncludeLinuxOldAndDuplicateBasenames() {
        let tree = TorrentFolderTree(torrents: [
            Torrent(id: 1, name: "Ubuntu", downloadDir: "/data/Linux"),
            Torrent(id: 2, name: "Fedora", downloadDir: "/data/Linux-old"),
            Torrent(id: 3, name: "Arch", downloadDir: "/other/Linux")
        ])
        XCTAssertEqual(tree.node(.directory("/data/Linux"))?.subtreeTorrentIDs, [1])
        XCTAssertEqual(tree.node(.directory("/other/Linux"))?.subtreeTorrentIDs, [3])
        XCTAssertEqual(tree.branches(in: .directory("/data")).map(\.title), ["Linux", "Linux-old"])
    }

    func testNearestAncestorAfterSubtreeRemoval() {
        let tree = TorrentFolderTree(torrents: [Torrent(id: 1, name: "Ubuntu", downloadDir: "/data/Linux/Ubuntu")])
        XCTAssertEqual(tree.nearestExistingAncestor(of: .directory("/data/Linux/Fedora/Old")), .directory("/data/Linux"))
        XCTAssertEqual(tree.nearestExistingAncestor(of: .directory("/missing")), .root)
        XCTAssertEqual(tree.nearestExistingAncestor(of: .unknown), .root)
    }
}
