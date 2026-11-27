import Foundation
@testable import Loza

enum TorrentFolderFixtures {
    static let linux = "/volume1/Downloads/Linux"

    static func torrents() -> [Torrent] {
        [
            Torrent(id: 1, name: "Ubuntu Desktop", status: .download, downloadDir: linux + "/Ubuntu", labels: ["Linux"]),
            Torrent(id: 2, name: "Ubuntu Server", status: .stopped, downloadDir: linux + "/Ubuntu", labels: ["Linux"]),
            Torrent(id: 3, name: "Fedora Workstation", status: .seed, downloadDir: linux + "/Fedora", labels: ["Linux"]),
            Torrent(id: 4, name: "LibreOffice LTS", status: .stopped, downloadDir: linux + "/Office/LTS", labels: ["Office"]),
            Torrent(id: 5, name: "LibreOffice Stable", status: .stopped, downloadDir: linux + "/Office/LTS", labels: ["Office"]),
            Torrent(id: 6, name: "Arch Linux", status: .download, downloadDir: linux),
            Torrent(id: 7, name: "Ubuntu Archive", status: .seed, downloadDir: "/volume2/Archive/Ubuntu"),
            Torrent(id: 8, name: "Arch installation media", status: .stopped)
        ]
    }
}
