//
//  AppEnvironment.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import Foundation
import Observation

/// Identifies an in-flight rename operation on a torrent or one of its files.
nonisolated enum ActiveTorrentRename: Equatable, Sendable {
    case torrent
    case file(String)
}

@Observable
@MainActor
final class AppEnvironment {
    let serverRepository: ServerRepositoryProtocol
    let purchaseManager: PurchaseManager
    private(set) var activeServer: ServerConfig?
    private(set) var currentClient: TransmissionClientProtocol?
    private(set) var clientUpdateToken: UUID = UUID()
    private(set) var activeRenames: [Int: ActiveTorrentRename] = [:]
    let torrentOperations = TorrentOperationRegistry()
    private var renameTokens: [Int: TorrentMutationToken] = [:]
    var connectionErrorMessage: String?
    var actionErrorMessage: String?

    /// Pending magnet URL queued from deep linking (e.g. magnet:?xt=...)
    var pendingMagnetURL: String?
    /// Pending .torrent file data queued from external file opening
    var pendingTorrentFileData: Data?
    /// Pending .torrent file name queued from external file opening
    var pendingTorrentFileName: String?
    /// Flag controlling whether the Add Torrent sheet is presented.
    var showAddTorrentSheet: Bool = false

    private let clientFactory: (ServerConfig) -> TransmissionClientProtocol

    /// Returns true if at least one server is configured in the repository.
    var hasConfiguredServer: Bool {
        !serverRepository.servers.isEmpty
    }

    init(
        serverRepository: ServerRepositoryProtocol? = nil,
        clientFactory: ((ServerConfig) -> TransmissionClientProtocol)? = nil,
        purchaseManager: PurchaseManager? = nil
    ) {
        self.serverRepository = serverRepository ?? ServerRepository()
        self.clientFactory = clientFactory ?? { config in
            TransmissionClient(config: config)
        }
        self.purchaseManager = purchaseManager ?? PurchaseManager()
        self.syncActiveServer()
    }

    /// Factory method to create a TransmissionClientProtocol instance for any server configuration.
    func makeClient(for config: ServerConfig) -> TransmissionClientProtocol {
        clientFactory(config)
    }

    /// Select an active server by ID and update the active client.
    func selectServer(id: UUID?) {
        serverRepository.setActiveServer(id: id)
        syncActiveServer()
    }

    /// Switch active server to the given configuration and update the active client.
    func switchServer(to config: ServerConfig) {
        serverRepository.setActiveServer(id: config.id)
        syncActiveServer()
    }

    /// Synchronizes active server and current client with the repository's current state.
    func syncActiveServer() {
        activeRenames.removeAll()
        connectionErrorMessage = nil
        actionErrorMessage = nil
        let latestServer = serverRepository.activeServer
        activeServer = latestServer
        if let latestServer {
            currentClient = clientFactory(latestServer)
        } else {
            currentClient = nil
        }
        clientUpdateToken = UUID()
        torrentOperations.reset(for: clientUpdateToken)
        renameTokens = [:]
    }

    /// Returns the active rename operation for the given torrent, if any.
    func activeRename(for torrentId: Int) -> ActiveTorrentRename? {
        activeRenames[torrentId]
    }

    /// Registers an in-flight rename for a torrent if no other rename is currently running on it.
    @discardableResult
    func beginRename(torrentId: Int, kind: ActiveTorrentRename) -> Bool {
        guard activeRenames[torrentId] == nil,
              let token = torrentOperations.acquire(ids: [torrentId], kind: .rename, generation: clientUpdateToken) else { return false }
        renameTokens[torrentId] = token
        activeRenames[torrentId] = kind
        return true
    }

    /// Clears the in-flight rename state for the given torrent.
    func endRename(torrentId: Int, generation: UUID) {
        guard generation == clientUpdateToken else { return }
        if let token = renameTokens.removeValue(forKey: torrentId) { torrentOperations.release(token) }
        activeRenames.removeValue(forKey: torrentId)
    }

    /// Dismisses the active user-initiated action error toast.
    func dismissActionError() {
        actionErrorMessage = nil
    }

    func addServer(_ server: ServerConfig, password: String? = nil) throws {
        try serverRepository.addServer(server, password: password)
        syncActiveServer()
    }

    func updateServer(_ server: ServerConfig, password: String? = nil) throws {
        try serverRepository.updateServer(server, password: password)
        syncActiveServer()
    }

    func deleteServer(id: UUID) throws {
        try serverRepository.deleteServer(id: id)
        syncActiveServer()
    }

    /// Handles incoming deep links (e.g. magnet: URLs and .torrent files).
    func handleOpenURL(_ url: URL) {
        if url.scheme?.lowercased() == "magnet" {
            self.pendingMagnetURL = url.absoluteString
            self.pendingTorrentFileData = nil
            self.pendingTorrentFileName = nil
            self.showAddTorrentSheet = true
            return
        }

        if url.isFileURL && url.pathExtension.lowercased() == "torrent" {
            let shouldStopAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if shouldStopAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else { return }
                self.pendingTorrentFileData = data
                self.pendingTorrentFileName = url.lastPathComponent
                self.pendingMagnetURL = nil
                self.showAddTorrentSheet = true

                // Only clean up if the file is inside this app's own sandbox Documents/Inbox/
                if let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                    let appInboxURL = documentsURL.appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL
                    let fileDirURL = url.deletingLastPathComponent().standardizedFileURL
                    if fileDirURL == appInboxURL {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
            } catch {
                // Ignore unreadable or corrupted files gracefully
            }
        }
    }
}
