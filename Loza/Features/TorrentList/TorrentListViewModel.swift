//
//  TorrentListViewModel.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class TorrentListViewModel {
    // MARK: - Published State

    var torrents: [Torrent] = [] {
        didSet {
            updateDerivedData(previousTorrents: oldValue)
        }
    }
    var sessionStats: SessionStats?
    var isLoading: Bool = false
    private(set) var hasLoadedOnce: Bool = false
    private var localActionErrorMessage: String?
    private var localConnectionErrorMessage: String?

    /// Active server/network connection error shared across list and detail views when `environment` is attached.
    var connectionErrorMessage: String? {
        environment?.connectionErrorMessage ?? localConnectionErrorMessage
    }

    /// Dismissible user-initiated action error (validation or failed action RPC).
    var actionErrorMessage: String? {
        environment?.actionErrorMessage ?? localActionErrorMessage
    }

    /// Combined error message (action errors take precedence over connection errors).
    var errorMessage: String? {
        get { actionErrorMessage ?? connectionErrorMessage }
        set {
            setActionError(newValue)
            if newValue == nil {
                clearConnectionError()
            }
        }
    }
    var selectedStatuses: Set<TorrentStatusCategory> = [] {
        didSet { if oldValue != selectedStatuses { updateFilteredTorrents() } }
    }
    var selectedFolders: Set<String> = [] {
        didSet { if oldValue != selectedFolders { updateFilteredTorrents() } }
    }
    var selectedTags: Set<String> = [] {
        didSet { if oldValue != selectedTags { updateFilteredTorrents() } }
    }
    var selectedTrackers: Set<String> = [] {
        didSet { if oldValue != selectedTrackers { updateFilteredTorrents() } }
    }
    var searchQuery: String = "" {
        didSet { if oldValue != searchQuery { updateFilteredTorrents() } }
    }
    private(set) var filteredTorrents: [Torrent] = []
    private var filterIndex = TorrentFilterIndex()
    @ObservationIgnored private var sortedTorrentIndices: [Int] = []
    @ObservationIgnored private var isUpdatingFilters = false
    var torrentToDelete: Torrent?
    var showDeleteConfirmation: Bool = false
    private var localRenamingTorrentId: Int?

    /// Returns the ID of a torrent currently showing a torrent-level rename indicator.
    var renamingTorrentId: Int? {
        if let environment {
            return torrents.first(where: { isRenamingTorrent(id: $0.id) })?.id
                ?? environment.activeRenames.first(where: { $0.value == .torrent })?.key
        }
        return localRenamingTorrentId
    }

    /// Indicates whether the torrent row itself should display a rename progress indicator.
    func isRenamingTorrent(id: Int) -> Bool {
        if let active = environment?.activeRename(for: id) {
            switch active {
            case .torrent:
                return true
            case .file(let path):
                if let torrent = torrents.first(where: { $0.id == id }) {
                    return torrent.files.count == 1 && torrent.files.first?.name == path && torrent.name == path
                }
                return false
            }
        }
        return localRenamingTorrentId == id
    }

    /// Indicates whether any rename (torrent-level or inner file-level) is currently running on the given torrent.
    func isAnyRenameInProgress(for id: Int) -> Bool {
        if let environment {
            return environment.activeRename(for: id) != nil
        }
        return localRenamingTorrentId == id
    }

    // MARK: - Dependencies & Configuration

    weak var environment: AppEnvironment?
    private var explicitClient: TransmissionClientProtocol?
    var pollingInterval: TimeInterval

    nonisolated(unsafe) private var pollingTask: Task<Void, Never>?
    private var pendingStatusByTorrentId: [Int: (status: TorrentStatus, timestamp: Date)] = [:]

    /// Indicates whether background polling is currently running.
    var isPolling: Bool {
        pollingTask != nil && !(pollingTask?.isCancelled ?? true)
    }

    /// Resolves the active Transmission client from explicit injection or current AppEnvironment.
    var client: TransmissionClientProtocol? {
        explicitClient ?? environment?.currentClient
    }

    // MARK: - Initialization

    init(
        client: TransmissionClientProtocol? = nil,
        environment: AppEnvironment? = nil,
        pollingInterval: TimeInterval = 2.5
    ) {
        self.explicitClient = client
        self.environment = environment
        self.pollingInterval = pollingInterval
    }

    deinit {
        pollingTask?.cancel()
    }

    // MARK: - Computed Properties

    /// Indicates whether any filter is currently applied.
    var hasActiveFilters: Bool {
        !selectedStatuses.isEmpty || !selectedFolders.isEmpty || !selectedTags.isEmpty || !selectedTrackers.isEmpty
    }

    /// Unique, sorted folder options derived from loaded torrents' normalized `downloadDir` values.
    var availableFolders: [TorrentFolderOption] {
        filterIndex.folders
    }

    /// Unique, non-empty, sorted tags collected from all loaded torrents.
    var availableTags: [String] {
        filterIndex.tags
    }

    /// Unique, non-empty, sorted tracker hostnames collected from all loaded torrents.
    var availableTrackers: [String] {
        filterIndex.trackers
    }

    /// Prepare metadata only when filter inputs change, and sort only when names or order change.
    private func updateDerivedData(previousTorrents: [Torrent]) {
        let sameOrderAndNames = torrents.count == previousTorrents.count && zip(torrents, previousTorrents).allSatisfy {
            $0.id == $1.id && $0.name == $1.name
        }
        if !sameOrderAndNames {
            sortedTorrentIndices = torrents.indices.sorted { lhs, rhs in
                let comparison = torrents[lhs].name.localizedStandardCompare(torrents[rhs].name)
                return comparison == .orderedSame ? torrents[lhs].id < torrents[rhs].id : comparison == .orderedAscending
            }
        }

        let sameFilterInputs = torrents.count == previousTorrents.count && zip(torrents, previousTorrents).allSatisfy {
            $0.id == $1.id && $0.status == $1.status && $0.errorString == $1.errorString &&
            $0.downloadDir == $1.downloadDir && $0.labels == $1.labels && $0.trackers == $1.trackers
        }
        if !sameFilterInputs {
            let updatedIndex = TorrentFilterIndex(torrents: torrents)
            if filterIndex != updatedIndex {
                filterIndex = updatedIndex
            }
            isUpdatingFilters = true
            pruneStaleFilters()
            isUpdatingFilters = false
        }
        updateFilteredTorrents()
    }

    /// Materialize the list once per data/selection change; view reads only return the stored result.
    private func updateFilteredTorrents() {
        guard !isUpdatingFilters else { return }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        filteredTorrents = sortedTorrentIndices.compactMap { index in
            let torrent = torrents[index]
            let entry = filterIndex.entries[index]
            let matchesStatus = selectedStatuses.isEmpty || selectedStatuses.contains { $0.matches(torrent) }
            guard matchesStatus else { return nil }

            let matchesFolder = selectedFolders.isEmpty || (entry.folder.map { selectedFolders.contains($0) } ?? false)
            guard matchesFolder else { return nil }

            let matchesTags = selectedTags.isEmpty || !entry.tags.isDisjoint(with: selectedTags)
            guard matchesTags else { return nil }

            let matchesTrackers = selectedTrackers.isEmpty || !entry.trackers.isDisjoint(with: selectedTrackers)
            guard matchesTrackers else { return nil }

            guard trimmedQuery.isEmpty || torrent.name.localizedCaseInsensitiveContains(trimmedQuery) else { return nil }
            return torrent
        }
    }

    /// Returns the number of torrents matching the given status category.
    func count(forStatus status: TorrentStatusCategory) -> Int {
        filterIndex.statusCounts[status, default: 0]
    }

    /// Returns the number of torrents whose normalized `downloadDir` matches the given folder path.
    func count(forFolder path: String) -> Int {
        filterIndex.folderCounts[path, default: 0]
    }

    /// Returns the number of torrents containing the given tag.
    func count(forTag tag: String) -> Int {
        filterIndex.tagCounts[tag, default: 0]
    }

    /// Returns the number of torrents associated with the given tracker hostname.
    func count(forTracker tracker: String) -> Int {
        filterIndex.trackerCounts[tracker, default: 0]
    }

    // MARK: - Filter Actions

    /// Toggles selection of a status category.
    func toggleStatus(_ status: TorrentStatusCategory) {
        toggle(status, in: &selectedStatuses)
    }

    /// Toggles selection of a download folder path.
    func toggleFolder(_ path: String) {
        toggle(path, in: &selectedFolders)
    }

    /// Toggles selection of a tag.
    func toggleTag(_ tag: String) {
        toggle(tag, in: &selectedTags)
    }

    /// Toggles selection of a tracker hostname.
    func toggleTracker(_ tracker: String) {
        toggle(tracker, in: &selectedTrackers)
    }

    private func toggle<T: Hashable>(_ value: T, in set: inout Set<T>) {
        if set.contains(value) {
            set.remove(value)
        } else {
            set.insert(value)
        }
    }

    /// Resets all status, folder, tag, and tracker filters.
    func resetFilters() {
        isUpdatingFilters = true
        selectedStatuses.removeAll()
        selectedFolders.removeAll()
        selectedTags.removeAll()
        selectedTrackers.removeAll()
        isUpdatingFilters = false
        updateFilteredTorrents()
    }

    /// Updates labels for a specific torrent in memory and prunes stale filters.
    func updateTorrentLabels(id: Int, labels: [String]) {
        if let index = torrents.firstIndex(where: { $0.id == id }) {
            torrents[index].labels = labels
        }
    }

    /// Applies an updated torrent snapshot after a rename in the detail view.
    func applyRenamedTorrent(_ updatedTorrent: Torrent) {
        if let index = torrents.firstIndex(where: { $0.id == updatedTorrent.id }) {
            torrents[index] = updatedTorrent
        }
    }

    /// Removes any selected folders, tags, or trackers that no longer exist on any torrent on the server.
    private func pruneStaleFilters() {
        guard !selectedFolders.isEmpty || !selectedTags.isEmpty || !selectedTrackers.isEmpty else {
            return
        }

        Self.prune(&selectedFolders, to: Set(filterIndex.folderCounts.keys))
        Self.prune(&selectedTags, to: Set(availableTags))
        Self.prune(&selectedTrackers, to: Set(availableTrackers))
    }

    static func prune<T: Hashable>(_ set: inout Set<T>, to valid: @autoclosure () -> Set<T>) {
        guard !set.isEmpty else { return }
        let validSet = valid()
        if !set.isSubset(of: validSet) {
            set.formIntersection(validSet)
        }
    }

    // MARK: - Polling Management

    /// Starts polling the server every `pollingInterval` seconds.
    func startPolling() {
        guard pollingTask == nil || pollingTask?.isCancelled == true else { return }

        pollingTask = Task { [weak self] in
            var isFirstIteration = true
            while !Task.isCancelled {
                let shouldShowLoading = isFirstIteration && (self?.hasLoadedOnce == false) && (self?.errorMessage == nil)
                isFirstIteration = false

                if shouldShowLoading {
                    await self?.refresh()
                } else {
                    await self?.pollOnce()
                }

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

    /// Cancels active polling to conserve battery when the app is inactive or in background.
    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    /// Handles lifecycle phase changes: cancels polling when backgrounded, resumes when active.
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

    // MARK: - Data Fetching

    /// Refreshes torrents and session stats.
    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        await pollOnce()
    }

    /// Fetches the latest torrents and session statistics in parallel.
    func pollOnce() async {
        guard let client = client else {
            return
        }

        do {
            async let fetchedTorrents = client.fetchTorrents()
            async let fetchedStats = client.fetchSessionStats()
            var (newTorrents, newStats) = try await (fetchedTorrents, fetchedStats)

            let now = Date()
            for index in newTorrents.indices {
                let id = newTorrents[index].id
                if let pending = pendingStatusByTorrentId[id] {
                    if now.timeIntervalSince(pending.timestamp) > 10 {
                        pendingStatusByTorrentId.removeValue(forKey: id)
                    } else if (pending.status == .stopped && newTorrents[index].status == .stopped) ||
                              (pending.status != .stopped && newTorrents[index].status.isRunning) {
                        pendingStatusByTorrentId.removeValue(forKey: id)
                    } else {
                        newTorrents[index].status = pending.status
                        if pending.status == .stopped {
                            newTorrents[index].rateDownload = 0
                            newTorrents[index].rateUpload = 0
                        }
                    }
                }
            }

            // Apply one complete snapshot so observers and filter pruning never see a partial poll.
            if self.torrents != newTorrents {
                self.torrents = newTorrents
            }
            if self.sessionStats != newStats {
                self.sessionStats = newStats
            }
            clearConnectionError()
            if !self.hasLoadedOnce {
                self.hasLoadedOnce = true
            }
        } catch is CancellationError {
            // Task cancelled, don't set error
        } catch {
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
            if localConnectionErrorMessage != nil {
                localConnectionErrorMessage = nil
            }
        } else if localConnectionErrorMessage != message {
            localConnectionErrorMessage = message
        }
    }

    private func clearConnectionError() {
        if localConnectionErrorMessage != nil {
            localConnectionErrorMessage = nil
        }
        if environment?.connectionErrorMessage != nil {
            environment?.connectionErrorMessage = nil
        }
    }

    private func clearAllErrors() {
        dismissActionError()
        clearConnectionError()
    }

    /// Resets state when switching to a different active server.
    func resetForNewServer() {
        let wasPolling = isPolling
        stopPolling()
        hasLoadedOnce = false
        torrents = []
        sessionStats = nil
        clearAllErrors()
        pendingStatusByTorrentId.removeAll()
        localRenamingTorrentId = nil
        resetFilters()
        if wasPolling {
            startPolling()
        } else {
            Task {
                await refresh()
            }
        }
    }

    // MARK: - Torrent Actions

    /// Toggles the running/stopped state of a torrent.
    func toggleTorrentState(torrent: Torrent) async {
        if torrent.status.isRunning {
            await stopTorrent(id: torrent.id)
        } else {
            await startTorrent(id: torrent.id)
        }
    }

    /// Starts a torrent by ID.
    func startTorrent(id: Int) async {
        guard let client = client else { return }
        let isCompleted = torrents.first(where: { $0.id == id })?.isCompleted ?? false
        let targetStatus: TorrentStatus = isCompleted ? .seed : .download
        pendingStatusByTorrentId[id] = (targetStatus, Date())
        if let index = torrents.firstIndex(where: { $0.id == id }) {
            torrents[index].status = targetStatus
        }
        do {
            try await client.startTorrents(ids: [id])
            await pollOnce()
        } catch {
            pendingStatusByTorrentId.removeValue(forKey: id)
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    /// Stops / pauses a torrent by ID.
    func stopTorrent(id: Int) async {
        guard let client = client else { return }
        pendingStatusByTorrentId[id] = (.stopped, Date())
        if let index = torrents.firstIndex(where: { $0.id == id }) {
            var updated = torrents[index]
            updated.status = .stopped
            updated.rateDownload = 0
            updated.rateUpload = 0
            torrents[index] = updated
        }
        do {
            try await client.stopTorrents(ids: [id])
            await pollOnce()
        } catch {
            pendingStatusByTorrentId.removeValue(forKey: id)
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    /// Deletes a torrent, optionally removing downloaded data.
    func deleteTorrent(id: Int, deleteLocalData: Bool) async {
        guard let client = client else { return }
        do {
            try await client.removeTorrents(ids: [id], deleteLocalData: deleteLocalData)
            torrents.removeAll { $0.id == id }
            if torrentToDelete?.id == id {
                torrentToDelete = nil
                showDeleteConfirmation = false
            }
            await pollOnce()
        } catch {
            setActionError(error.localizedDescription)
        }
    }

    /// Prepares confirmation dialog for deleting the specified torrent.
    func confirmDelete(for torrent: Torrent) {
        self.torrentToDelete = torrent
        self.showDeleteConfirmation = true
    }

    /// Renames a torrent (its single file or root folder) and refreshes from the server.
    func renameTorrent(id: Int, newName: String) async {
        guard !isAnyRenameInProgress(for: id),
              let torrent = torrents.first(where: { $0.id == id }) else {
            return
        }

        let validName: String
        switch TorrentNameValidator.validate(newName: newName, currentBaseName: torrent.name) {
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

        if let environment {
            guard environment.beginRename(torrentId: id, kind: .torrent) else { return }
        } else {
            guard localRenamingTorrentId == nil else { return }
            localRenamingTorrentId = id
        }
        defer {
            if let environment {
                environment.endRename(torrentId: id)
            } else {
                localRenamingTorrentId = nil
            }
        }

        do {
            try await client.renamePath(torrentId: id, path: torrent.name, name: validName)
            dismissActionError()
            HapticManager.shared.torrentRenamed()
            await pollOnce()
        } catch {
            setActionError(error.localizedDescription)
            HapticManager.shared.notification(.error)
        }
    }
}
