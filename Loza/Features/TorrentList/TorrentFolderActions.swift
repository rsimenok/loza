import Foundation

nonisolated enum TorrentFolderControlAction: Equatable, Sendable {
    case pause, resume

    static func preferred(for torrents: [Torrent]) -> Self? {
        guard !torrents.isEmpty else { return nil }
        let paused = torrents.filter { $0.status == .stopped }.count
        return paused > torrents.count - paused ? .resume : .pause
    }
}

nonisolated struct PendingFolderDeletion: Identifiable, Equatable, Sendable {
    let id: UUID
    let folderID: TorrentFolderID
    let folderTitle: String
    let generation: UUID
    let selection: TorrentFilterSelection
    let originalIDs: Set<Int>
    var remainingIDs: Set<Int>
}

nonisolated struct TorrentFolderControlRequest: Sendable {
    let folderID: TorrentFolderID
    let action: TorrentFolderControlAction
    let targetIDs: Set<Int>
    let selection: TorrentFilterSelection
    let generation: UUID
    let client: any TransmissionClientProtocol
}
