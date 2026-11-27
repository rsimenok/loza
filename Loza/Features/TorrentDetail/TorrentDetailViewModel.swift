//
//  TorrentDetailViewModel.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class TorrentDetailViewModel {
    // MARK: - Published State

    var torrent: Torrent
    var isLoading: Bool = false
    private var localActionErrorMessage: String?
    private var fallbackConnectionErrorMessage: String?

    /// Active server/network connection error shared across list and detail views when `environment` is attached.
    var connectionErrorMessage: String? {
        if let environment {
            return environment.connectionErrorMessage
        }
        return fallbackConnectionErrorMessage
    }

    /// Dismissible user-initiated action error (validation or failed action RPC).
    var actionErrorMessage: String? {
        if let environment {
            return environment.actionErrorMessage
        }
        return localActionErrorMessage
    }

    /// Error message (action/validation errors take precedence over shared connection errors).
    var errorMessage: String? {
        get { actionErrorMessage ?? connectionErrorMessage }
        set {
            setActionError(newValue)
            if newValue == nil {
                clearConnectionError()
            }
        }
    }
    var isDeleted: Bool = false
    var availableServerTags: [String] = []
    private var localIsRenamingTorrent: Bool = false
    private var localRenamingFilePath: String?

    private var isSingleRootFileTorrent: Bool {
        torrent.files.count == 1 && torrent.files.first?.name == torrent.name
    }

    var isRenamingTorrent: Bool {
        if let active = environment?.activeRename(for: torrent.id) {
            switch active {
            case .torrent:
                return true
            case .file(let path):
                return isSingleRootFileTorrent && path == torrent.name
            }
        }
        if localIsRenamingTorrent {
            return true
        }
        if isSingleRootFileTorrent, localRenamingFilePath == torrent.name {
            return true
        }
        return false
    }

    var renamingFilePath: String? {
        if let active = environment?.activeRename(for: torrent.id) {
            switch active {
            case .torrent:
                return isSingleRootFileTorrent ? torrent.files.first?.name : nil
            case .file(let path):
                return path
            }
        }
        if let localRenamingFilePath {
            return localRenamingFilePath
        }
        if localIsRenamingTorrent, isSingleRootFileTorrent {
            return torrent.files.first?.name
        }
        return nil
    }

    var isRenamingAny: Bool {
        if let environment {
            return environment.activeRename(for: torrent.id) != nil
        }
        return localIsRenamingTorrent || localRenamingFilePath != nil
    }

    // MARK: - Dependencies & Polling Configuration

    weak var environment: AppEnvironment? {
        didSet {
            if boundServerGeneration == nil { boundServerGeneration = environment?.clientUpdateToken }
        }
    }
    private var boundServerGeneration: UUID?
    private let localOperations = TorrentOperationRegistry()
    var operationRegistry: TorrentOperationRegistry { environment?.torrentOperations ?? localOperations }
    private var serverGeneration: UUID { boundServerGeneration ?? localOperations.generation }
    private var isCurrentServer: Bool { environment.map { $0.clientUpdateToken == serverGeneration } ?? true }
    var isMutationInProgress: Bool { !isCurrentServer || operationRegistry.isBusy(torrent.id) }
    private var explicitClient: TransmissionClientProtocol?
    var pollingInterval: TimeInterval

    nonisolated(unsafe) private var pollingTask: Task<Void, Never>?

    /// Tracks an optimistic status transition (e.g. paused/resumed) until the server catches up.
    private var pendingStatus: TorrentStatus?
    private var pendingStatusTimestamp: Date?

    /// Tracks optimistic label transitions until the server confirms.
    private var pendingLabels: [String]?

    /// Callback when labels are successfully updated.
    var onTagsChanged: ((Int, [String]) -> Void)?

    /// Callback when the torrent or one of its files is successfully renamed.
    var onTorrentRenamed: ((Torrent) -> Void)?

    /// Indicates whether background polling is currently running.
    var isPolling: Bool {
        pollingTask != nil && !(pollingTask?.isCancelled ?? true)
    }

    var client: TransmissionClientProtocol? {
        explicitClient ?? environment?.currentClient
    }

    // MARK: - Initialization

    init(
        torrent: Torrent,
        client: TransmissionClientProtocol? = nil,
        environment: AppEnvironment? = nil,
        availableServerTags: [String] = [],
        pollingInterval: TimeInterval = 2.5,
        initialConnectionError: String? = nil
    ) {
        self.torrent = torrent
        self.explicitClient = client
        self.environment = environment
        self.boundServerGeneration = environment?.clientUpdateToken
        self.availableServerTags = availableServerTags
        self.pollingInterval = pollingInterval
        self.fallbackConnectionErrorMessage = initialConnectionError
    }

    deinit {
        pollingTask?.cancel()
    }

    // MARK: - Polling Management

    /// Starts polling the server every `pollingInterval` seconds.
    func startPolling() {
        guard pollingTask == nil || pollingTask?.isCancelled == true else { return }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                guard !Task.isCancelled else { break }

                let interval = self?.pollingInterval ?? 2.5
                do {
                    try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                } catch {
                    break
                }
            }
        }
    }

    /// Cancels active polling to conserve battery when inactive or in the background.
    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    /// Handles scene phase changes: suspends polling in background, resumes when active.
    func handleScenePhaseChange(to phase: ScenePhase) {
        switch phase {
        case .active:
            startPolling()
        case .background, .inactive:
            stopPolling()
        @unknown default:
            stopPolling()
        }
    }

    // MARK: - Actions

    /// Dynamically adds a tag to the torrent with optimistic UI update and error rollback.
    func addTag(_ tag: String) async {
        guard isCurrentServer else { return }
        let generation = serverGeneration
        guard let client = client else {
            setActionError("Немає активного сервера")
            return
        }

        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if torrent.labels.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return
        }

        let previousLabels = torrent.labels
        var updatedLabels = previousLabels
        updatedLabels.append(trimmed)

        pendingLabels = updatedLabels
        torrent.labels = updatedLabels

        do {
            try await client.setTorrentLabels(id: torrent.id, labels: updatedLabels)
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingLabels = nil
            dismissActionError()
            onTagsChanged?(torrent.id, updatedLabels)
        } catch {
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingLabels = nil
            torrent.labels = previousLabels
            setActionError(error.localizedDescription)
        }
    }

    /// Dynamically removes a tag from the torrent with optimistic UI update and error rollback.
    func removeTag(_ tag: String) async {
        guard isCurrentServer else { return }
        let generation = serverGeneration
        guard let client = client else {
            setActionError("Немає активного сервера")
            return
        }

        let previousLabels = torrent.labels
        var updatedLabels = previousLabels
        updatedLabels.removeAll { $0 == tag }

        pendingLabels = updatedLabels
        torrent.labels = updatedLabels

        do {
            try await client.setTorrentLabels(id: torrent.id, labels: updatedLabels)
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingLabels = nil
            dismissActionError()
            onTagsChanged?(torrent.id, updatedLabels)
        } catch {
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingLabels = nil
            torrent.labels = previousLabels
            setActionError(error.localizedDescription)
        }
    }

    /// Toggles the running/stopped state of the torrent.
    func toggleState() async {
        if torrent.status.isRunning {
            await stop()
        } else {
            await start()
        }
    }

    /// Starts or resumes the torrent.
    func start() async {
        guard isCurrentServer else { return }
        guard let client = client else {
            setActionError("Немає активного сервера")
            return
        }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [torrent.id], kind: .start, generation: generation) else { return }
        defer { registry.release(token) }

        let targetStatus: TorrentStatus = torrent.isCompleted ? .seed : .download
        pendingStatus = targetStatus
        pendingStatusTimestamp = Date()
        torrent.status = targetStatus
        dismissActionError()

        do {
            try await client.startTorrents(ids: [torrent.id])
            guard isCurrentServer, generation == serverGeneration else { return }
            await refresh()
        } catch {
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingStatus = nil
            setActionError(error.localizedDescription)
            await refresh()
        }
    }

    /// Stops or pauses the torrent.
    func stop() async {
        guard isCurrentServer else { return }
        guard let client = client else {
            setActionError("Немає активного сервера")
            return
        }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [torrent.id], kind: .stop, generation: generation) else { return }
        defer { registry.release(token) }

        pendingStatus = .stopped
        pendingStatusTimestamp = Date()
        torrent.status = .stopped
        torrent.rateDownload = 0
        torrent.rateUpload = 0
        dismissActionError()

        do {
            try await client.stopTorrents(ids: [torrent.id])
            guard isCurrentServer, generation == serverGeneration else { return }
            await refresh()
        } catch {
            guard isCurrentServer, generation == serverGeneration else { return }
            pendingStatus = nil
            setActionError(error.localizedDescription)
            await refresh()
        }
    }

    /// Deletes the torrent, with an option to remove downloaded local data.
    func delete(deleteLocalData: Bool) async throws {
        guard isCurrentServer else { throw CancellationError() }
        guard let client = client else {
            let error = TransmissionError.noActiveServer
            setActionError(error.localizedDescription)
            throw error
        }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [torrent.id], kind: .remove, generation: generation) else { throw CancellationError() }
        defer { registry.release(token) }

        stopPolling()
        do {
            try await client.removeTorrents(ids: [torrent.id], deleteLocalData: deleteLocalData)
            guard isCurrentServer, generation == serverGeneration else { throw CancellationError() }
            self.isDeleted = true
            dismissActionError()
        } catch {
            guard isCurrentServer, generation == serverGeneration else { throw CancellationError() }
            setActionError(error.localizedDescription)
            throw error
        }
    }

    /// Applies an externally refreshed torrent snapshot when this view is not actively renaming or deleting.
    func applyExternalTorrent(_ updated: Torrent) {
        guard isCurrentServer, updated.id == torrent.id, !isDeleted, !isRenamingAny, updated != torrent else { return }
        var merged = updated
        if let pending = pendingLabels {
            merged.labels = pending
        }
        if let pending = pendingStatus {
            merged.status = pending
        }
        torrent = merged
    }

    /// Renames the torrent itself (single file or multi-file root folder).
    func renameTorrent(newName: String) async {
        guard !isRenamingAny else { return }
        await performRename(
            kind: .torrent,
            path: torrent.name,
            currentBaseName: torrent.name,
            newName: newName
        )
    }

    /// Renames a single file inside the torrent while preserving its parent directory path.
    func renameFile(path: String, newName: String) async {
        guard !isRenamingAny else { return }
        let currentBaseName = TorrentNameValidator.baseName(forFilePath: path)
        await performRename(
            kind: .file(path),
            path: path,
            currentBaseName: currentBaseName,
            newName: newName
        )
    }

    private func performRename(
        kind: ActiveTorrentRename,
        path: String,
        currentBaseName: String,
        newName: String
    ) async {
        let validName: String
        switch TorrentNameValidator.validate(newName: newName, currentBaseName: currentBaseName) {
        case .valid(let trimmed):
            validName = trimmed
        case .unchanged:
            return
        case .invalid(let reason):
            setActionError(reason)
            return
        }

        guard let client = client else {
            setActionError(TransmissionError.noActiveServer.localizedDescription)
            return
        }

        guard isCurrentServer else { return }
        let generation = serverGeneration
        let registry = operationRegistry
        var localToken: TorrentMutationToken?
        if let environment {
            guard environment.beginRename(torrentId: torrent.id, kind: kind) else { return }
        } else {
            guard !isRenamingAny,
                  let token = registry.acquire(ids: [torrent.id], kind: .rename, generation: generation) else { return }
            localToken = token
            switch kind {
            case .torrent:
                localIsRenamingTorrent = true
            case .file(let filePath):
                localRenamingFilePath = filePath
            }
        }
        defer {
            if let environment {
                environment.endRename(torrentId: torrent.id, generation: generation)
            } else {
                if let localToken { registry.release(localToken) }
                switch kind {
                case .torrent:
                    localIsRenamingTorrent = false
                case .file:
                    localRenamingFilePath = nil
                }
            }
        }

        do {
            try await client.renamePath(torrentId: torrent.id, path: path, name: validName)
            guard isCurrentServer, generation == serverGeneration else { return }
            dismissActionError()
            HapticManager.shared.torrentRenamed()
            await refresh()
            guard isCurrentServer, generation == serverGeneration else { return }
            if connectionErrorMessage == nil && actionErrorMessage == nil {
                onTorrentRenamed?(torrent)
            }
        } catch {
            guard isCurrentServer, generation == serverGeneration else { return }
            setActionError(error.localizedDescription)
            HapticManager.shared.notification(.error)
        }
    }

    /// Refreshes the torrent details by fetching latest data from the server.
    func refresh() async {
        guard isCurrentServer, !isDeleted, let client = client else { return }
        let generation = serverGeneration

        isLoading = true
        defer { isLoading = false }

        do {
            let torrents = try await client.fetchTorrents()
            guard isCurrentServer, generation == serverGeneration, !Task.isCancelled else { return }
            if var updated = torrents.first(where: { $0.id == torrent.id }) {
                if let pending = pendingLabels {
                    updated.labels = pending
                }
                if let pending = pendingStatus {
                    let now = Date()
                    if let ts = pendingStatusTimestamp, now.timeIntervalSince(ts) > 10 {
                        // Optimistic transition timed out, trust the server state
                        pendingStatus = nil
                    } else if (pending == .stopped && updated.status == .stopped) ||
                              (pending != .stopped && updated.status.isRunning) {
                        // Server caught up with requested status
                        pendingStatus = nil
                    } else {
                        // Server is still in asynchronous transition; keep optimistic user-intended status
                        updated.status = pending
                        if pending == .stopped {
                            updated.rateDownload = 0
                            updated.rateUpload = 0
                        }
                    }
                }
                self.torrent = updated
            }
            clearConnectionError()
        } catch is CancellationError {
            // Task was cancelled, do nothing
        } catch {
            guard isCurrentServer, generation == serverGeneration, !Task.isCancelled else { return }
            setConnectionError(error.localizedDescription)
        }
    }

    /// Dismisses any active user-initiated action error without clearing server connection state.
    func dismissActionError() {
        localActionErrorMessage = nil
        environment?.dismissActionError()
    }

    private func setActionError(_ message: String?) {
        if let environment {
            environment.actionErrorMessage = message
            if localActionErrorMessage != nil {
                localActionErrorMessage = nil
            }
        } else {
            localActionErrorMessage = message
        }
    }

    private func setConnectionError(_ message: String) {
        if let environment {
            if environment.connectionErrorMessage != message {
                environment.connectionErrorMessage = message
            }
            if fallbackConnectionErrorMessage != nil {
                fallbackConnectionErrorMessage = nil
            }
        } else if fallbackConnectionErrorMessage != message {
            fallbackConnectionErrorMessage = message
        }
    }

    private func clearConnectionError() {
        if fallbackConnectionErrorMessage != nil {
            fallbackConnectionErrorMessage = nil
        }
        if environment?.connectionErrorMessage != nil {
            environment?.connectionErrorMessage = nil
        }
    }
}
