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
    private let preferences: UserDefaults
    static let groupingPreferenceKey = "torrentList.groupByFolders"
    var isFolderGroupingEnabled: Bool = false {
        didSet {
            guard oldValue != isFolderGroupingEnabled else { return }
            preferences.set(isFolderGroupingEnabled, forKey: Self.groupingPreferenceKey)
            if !isFolderGroupingEnabled { currentFolderID = .root; cancelFolderDeletion() }
            updateFolderPresentation()
        }
    }
    private(set) var currentFolderID: TorrentFolderID = .root
    private(set) var folderRows: [TorrentFolderRow] = []
    private(set) var displayedTorrents: [Torrent] = []
    private(set) var folderBreadcrumbs: [TorrentFolderBreadcrumb] = []
    private(set) var pendingFolderDeletion: PendingFolderDeletion?
    @ObservationIgnored private var folderTree = TorrentFolderTree()
    @ObservationIgnored private var directorySignature: [Int: TorrentFolderID] = [:]
    @ObservationIgnored private var standaloneGeneration = UUID()
    @ObservationIgnored private var pollRevision: UInt64 = 0
    @ObservationIgnored private var lastAppliedPollRevision: UInt64 = 0
    private let localOperations = TorrentOperationRegistry()
    var operationRegistry: TorrentOperationRegistry { environment?.torrentOperations ?? localOperations }
    var serverGeneration: UUID { environment?.clientUpdateToken ?? standaloneGeneration }
    var hasActiveSearch: Bool { !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var filterSelection: TorrentFilterSelection {
        .init(statuses: selectedStatuses, tags: selectedTags, trackers: selectedTrackers)
    }
    var torrentToDelete: Torrent?
    private(set) var torrentDeletionGeneration: UUID?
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
        pollingInterval: TimeInterval = 2.5,
        preferences: UserDefaults = .standard
    ) {
        self.explicitClient = client
        self.environment = environment
        self.pollingInterval = pollingInterval
        self.preferences = preferences
        self.isFolderGroupingEnabled = preferences.bool(forKey: Self.groupingPreferenceKey)
        localOperations.reset(for: standaloneGeneration)
    }

    deinit {
        pollingTask?.cancel()
    }

    // MARK: - Computed Properties

    /// Indicates whether any filter is currently applied.
    var hasActiveFilters: Bool {
        !selectedStatuses.isEmpty || !selectedTags.isEmpty || !selectedTrackers.isEmpty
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
        let signature = Dictionary(uniqueKeysWithValues: torrents.map {
            ($0.id, TorrentFolderTree.normalize($0.downloadDir).map(TorrentFolderID.directory) ?? .unknown)
        })
        if signature != directorySignature {
            directorySignature = signature
            folderTree = TorrentFolderTree(torrents: torrents)
            currentFolderID = folderTree.nearestExistingAncestor(of: currentFolderID)
        }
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
            $0.labels == $1.labels && $0.trackers == $1.trackers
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
        refreshPendingFolderDeletion()
        updateFilteredTorrents()
    }

    /// Materialize the list once per data/selection change; view reads only return the stored result.
    private func updateFilteredTorrents() {
        guard !isUpdatingFilters else { return }
        if hasActiveSearch { cancelFolderDeletion() }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        filteredTorrents = sortedTorrentIndices.compactMap { index in
            let torrent = torrents[index]
            let entry = filterIndex.entries[index]
            let matchesStatus = selectedStatuses.isEmpty || selectedStatuses.contains { $0.matches(torrent) }
            guard matchesStatus else { return nil }

            let matchesTags = selectedTags.isEmpty || !entry.tags.isDisjoint(with: selectedTags)
            guard matchesTags else { return nil }

            let matchesTrackers = selectedTrackers.isEmpty || !entry.trackers.isDisjoint(with: selectedTrackers)
            guard matchesTrackers else { return nil }

            guard trimmedQuery.isEmpty || torrent.name.localizedCaseInsensitiveContains(trimmedQuery) else { return nil }
            return torrent
        }
        updateFolderPresentation()
    }

    func openFolder(_ id: TorrentFolderID) {
        guard folderTree.node(id) != nil else { return }
        currentFolderID = id
        updateFolderPresentation()
    }

    func matchingTorrentIDs(in folderID: TorrentFolderID) -> Set<Int> {
        let subtree = folderTree.node(folderID)?.subtreeTorrentIDs ?? []
        return Set(torrents.lazy.filter { subtree.contains($0.id) && self.filterSelection.matches($0) }.map(\.id))
    }

    private func updateFolderPresentation() {
        guard isFolderGroupingEnabled, !hasActiveSearch else {
            if !folderRows.isEmpty { folderRows = [] }
            if !folderBreadcrumbs.isEmpty { folderBreadcrumbs = [] }
            if displayedTorrents != filteredTorrents { displayedTorrents = filteredTorrents }
            return
        }
        let rootID = folderTree.browsingRootID
        var breadcrumbs = folderTree.breadcrumbs(to: currentFolderID)
        if !breadcrumbs.contains(where: { $0.id == rootID }) {
            currentFolderID = rootID
            breadcrumbs = folderTree.breadcrumbs(to: rootID)
        }
        let matchingIDs = Set(filteredTorrents.map(\.id))
        let nextRows: [TorrentFolderRow] = folderTree.branches(in: currentFolderID).compactMap { branch in
            let ids = (folderTree.node(branch.id)?.subtreeTorrentIDs ?? []).intersection(matchingIDs)
            return ids.isEmpty ? nil : .init(id: branch.id, title: branch.title, count: ids.count, targetIDs: ids, generation: serverGeneration)
        }
        if folderRows != nextRows { folderRows = nextRows }
        let nextBreadcrumbs = Array(breadcrumbs.drop(while: { $0.id != rootID }))
        if folderBreadcrumbs != nextBreadcrumbs { folderBreadcrumbs = nextBreadcrumbs }
        let direct = folderTree.node(currentFolderID)?.directTorrentIDs ?? []
        let nextTorrents = filteredTorrents.filter { direct.contains($0.id) }
        if displayedTorrents != nextTorrents { displayedTorrents = nextTorrents }
    }

    /// Returns the number of torrents matching the given status category.
    func count(forStatus status: TorrentStatusCategory) -> Int {
        filterIndex.statusCounts[status, default: 0]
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

    /// Resets all status, tag, and tracker filters.
    func resetFilters() {
        isUpdatingFilters = true
        selectedStatuses.removeAll()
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

    /// Removes any selected tags or trackers that no longer exist on any torrent on the server.
    private func pruneStaleFilters() {
        guard !selectedTags.isEmpty || !selectedTrackers.isEmpty else {
            return
        }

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
        let generation = serverGeneration
        isLoading = true
        defer { if generation == serverGeneration { isLoading = false } }
        await pollOnce()
    }

    /// Fetches the latest torrents and session statistics in parallel.
    func pollOnce() async {
        guard let client = client else {
            return
        }

        let generation = serverGeneration
        pollRevision &+= 1
        let revision = pollRevision
        do {
            async let fetchedTorrents = client.fetchTorrents()
            async let fetchedStats = client.fetchSessionStats()
            var (newTorrents, newStats) = try await (fetchedTorrents, fetchedStats)
            guard generation == serverGeneration, !Task.isCancelled, revision >= lastAppliedPollRevision else { return }
            lastAppliedPollRevision = revision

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
            guard generation == serverGeneration, !Task.isCancelled, revision >= lastAppliedPollRevision else { return }
            lastAppliedPollRevision = revision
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
        standaloneGeneration = UUID()
        localOperations.reset(for: standaloneGeneration)
        currentFolderID = .root
        cancelFolderDeletion()
        searchQuery = ""
        torrentToDelete = nil
        torrentDeletionGeneration = nil
        showDeleteConfirmation = false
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

    func folderControlAction(for id: TorrentFolderID) -> TorrentFolderControlAction? {
        guard isFolderGroupingEnabled, !hasActiveSearch else { return nil }
        let ids = matchingTorrentIDs(in: id)
        return TorrentFolderControlAction.preferred(for: torrents.filter { ids.contains($0.id) })
    }

    func isFolderBusy(_ id: TorrentFolderID) -> Bool {
        (folderTree.node(id)?.subtreeTorrentIDs ?? []).contains { operationRegistry.isBusy($0) }
    }

    func prepareFolderControl(_ action: TorrentFolderControlAction, in id: TorrentFolderID, targetIDs: Set<Int>, generation: UUID) -> TorrentFolderControlRequest? {
        guard generation == serverGeneration, id != .root, isFolderGroupingEnabled, !hasActiveSearch,
              !isFolderBusy(id), let client else { return nil }
        let ids = targetIDs.intersection(matchingTorrentIDs(in: id))
        guard !ids.isEmpty else { return nil }
        return .init(folderID: id, action: action, targetIDs: ids, selection: filterSelection, generation: generation, client: client)
    }

    func performFolderControl(_ request: TorrentFolderControlRequest) async {
        guard request.generation == serverGeneration, isFolderGroupingEnabled, !hasActiveSearch,
              !isFolderBusy(request.folderID) else { return }
        let subtree = folderTree.node(request.folderID)?.subtreeTorrentIDs ?? []
        let eligible = Set(torrents.lazy.filter { subtree.contains($0.id) && request.selection.matches($0) }.map(\.id))
        let ids = request.targetIDs.intersection(eligible)
        let generation = request.generation
        let action = request.action
        let client = request.client
        let registry = operationRegistry
        guard let token = registry.acquire(ids: ids, kind: action == .pause ? .stop : .start, generation: generation) else { return }
        defer { registry.release(token) }

        let timestamp = Date()
        let updated = torrents.map { torrent in
            guard ids.contains(torrent.id) else { return torrent }
            var torrent = torrent
            let status: TorrentStatus = action == .pause ? .stopped : (torrent.isCompleted ? .seed : .download)
            pendingStatusByTorrentId[torrent.id] = (status, timestamp)
            torrent.status = status
            if action == .pause { torrent.rateDownload = 0; torrent.rateUpload = 0 }
            return torrent
        }
        torrents = updated
        do {
            if action == .pause { try await client.stopTorrents(ids: ids.sorted()) }
            else { try await client.startTorrents(ids: ids.sorted()) }
            guard generation == serverGeneration else { return }
            await pollOnce()
        } catch {
            guard generation == serverGeneration else { return }
            for id in ids { pendingStatusByTorrentId.removeValue(forKey: id) }
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    func requestFolderDeletion(_ id: TorrentFolderID) {
        guard id != .root, isFolderGroupingEnabled, !hasActiveSearch, !isFolderBusy(id) else { return }
        let ids = matchingTorrentIDs(in: id)
        guard !ids.isEmpty else { return }
        pendingFolderDeletion = .init(
            id: UUID(), folderID: id, folderTitle: id.path ?? String(localized: "No Folder"),
            generation: serverGeneration, selection: filterSelection, originalIDs: ids, remainingIDs: ids
        )
    }

    func cancelFolderDeletion() { pendingFolderDeletion = nil }

    private func refreshPendingFolderDeletion() {
        guard var pending = pendingFolderDeletion else { return }
        guard pending.generation == serverGeneration else { cancelFolderDeletion(); return }
        let subtree = folderTree.node(pending.folderID)?.subtreeTorrentIDs ?? []
        let eligible = Set(torrents.lazy.filter { subtree.contains($0.id) && pending.selection.matches($0) }.map(\.id))
        pending.remainingIDs.formIntersection(eligible)
        if pending != pendingFolderDeletion { pendingFolderDeletion = pending }
    }

    func confirmFolderDeletion(deleteLocalData: Bool) async {
        refreshPendingFolderDeletion()
        guard isFolderGroupingEnabled, !hasActiveSearch, let pending = pendingFolderDeletion,
              pending.generation == serverGeneration, !isFolderBusy(pending.folderID), let client else { return }
        let registry = operationRegistry
        let ids = pending.remainingIDs
        guard let token = registry.acquire(ids: ids, kind: .remove, generation: pending.generation) else { return }
        defer { registry.release(token) }
        cancelFolderDeletion()
        do {
            try await client.removeTorrents(ids: ids.sorted(), deleteLocalData: deleteLocalData)
            guard pending.generation == serverGeneration else { return }
            torrents.removeAll { ids.contains($0.id) }
            await pollOnce()
            HapticManager.shared.torrentDeleted()
        } catch {
            guard pending.generation == serverGeneration else { return }
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    /// Toggles the running/stopped state of a torrent.
    func toggleTorrentState(torrent: Torrent, expectedGeneration: UUID? = nil) async {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
        if torrent.status.isRunning {
            await stopTorrent(id: torrent.id, expectedGeneration: expectedGeneration ?? serverGeneration)
        } else {
            await startTorrent(id: torrent.id, expectedGeneration: expectedGeneration ?? serverGeneration)
        }
    }

    /// Starts a torrent by ID.
    func startTorrent(id: Int, expectedGeneration: UUID? = nil) async {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
        guard let client = client else { return }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [id], kind: .start, generation: generation) else { return }
        defer { registry.release(token) }
        let isCompleted = torrents.first(where: { $0.id == id })?.isCompleted ?? false
        let targetStatus: TorrentStatus = isCompleted ? .seed : .download
        pendingStatusByTorrentId[id] = (targetStatus, Date())
        if let index = torrents.firstIndex(where: { $0.id == id }) {
            torrents[index].status = targetStatus
        }
        do {
            try await client.startTorrents(ids: [id])
            guard generation == serverGeneration else { return }
            await pollOnce()
        } catch {
            guard generation == serverGeneration else { return }
            pendingStatusByTorrentId.removeValue(forKey: id)
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    /// Stops / pauses a torrent by ID.
    func stopTorrent(id: Int, expectedGeneration: UUID? = nil) async {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
        guard let client = client else { return }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [id], kind: .stop, generation: generation) else { return }
        defer { registry.release(token) }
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
            guard generation == serverGeneration else { return }
            await pollOnce()
        } catch {
            guard generation == serverGeneration else { return }
            pendingStatusByTorrentId.removeValue(forKey: id)
            setActionError(error.localizedDescription)
            await pollOnce()
        }
    }

    /// Deletes a torrent, optionally removing downloaded data.
    func deleteTorrent(id: Int, deleteLocalData: Bool, expectedGeneration: UUID? = nil) async {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
        guard let client = client else { return }
        let generation = serverGeneration
        let registry = operationRegistry
        guard let token = registry.acquire(ids: [id], kind: .remove, generation: generation) else { return }
        defer { registry.release(token) }
        do {
            try await client.removeTorrents(ids: [id], deleteLocalData: deleteLocalData)
            guard generation == serverGeneration else { return }
            torrents.removeAll { $0.id == id }
            if torrentToDelete?.id == id {
                torrentToDelete = nil
                showDeleteConfirmation = false
            }
            await pollOnce()
        } catch {
            guard generation == serverGeneration else { return }
            setActionError(error.localizedDescription)
        }
    }

    /// Prepares confirmation dialog for deleting the specified torrent.
    func confirmDelete(for torrent: Torrent, expectedGeneration: UUID? = nil) {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
        self.torrentToDelete = torrent
        self.torrentDeletionGeneration = serverGeneration
        self.showDeleteConfirmation = true
    }

    /// Renames a torrent (its single file or root folder) and refreshes from the server.
    func renameTorrent(id: Int, newName: String, expectedGeneration: UUID? = nil) async {
        guard expectedGeneration == nil || expectedGeneration == serverGeneration else { return }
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

        let generation = serverGeneration
        let registry = operationRegistry
        var localToken: TorrentMutationToken?
        if let environment {
            guard environment.beginRename(torrentId: id, kind: .torrent) else { return }
        } else {
            guard localRenamingTorrentId == nil,
                  let token = registry.acquire(ids: [id], kind: .rename, generation: generation) else { return }
            localToken = token
            localRenamingTorrentId = id
        }
        defer {
            if let environment {
                environment.endRename(torrentId: id, generation: generation)
            } else {
                if let localToken { registry.release(localToken) }
                if generation == serverGeneration { localRenamingTorrentId = nil }
            }
        }

        do {
            try await client.renamePath(torrentId: id, path: torrent.name, name: validName)
            guard generation == serverGeneration else { return }
            dismissActionError()
            HapticManager.shared.torrentRenamed()
            await pollOnce()
        } catch {
            guard generation == serverGeneration else { return }
            setActionError(error.localizedDescription)
            HapticManager.shared.notification(.error)
        }
    }
}
