//
//  TorrentListView.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import SwiftUI

/// Main screen showing the list of torrents, filter bar, aggregate speeds, and server switcher.
@MainActor
struct TorrentListView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    @Bindable var viewModel: TorrentListViewModel
    @Binding var selectedTorrentId: Int?
    @State private var isPresentingServerList: Bool = false
    @State private var isPresentingAbout: Bool = false
    @State private var isPresentingTipJar: Bool = false
    @State private var isPresentingAddTorrent: Bool = false
    @State private var isShowingFilters: Bool = false

    init(
        viewModel: TorrentListViewModel,
        selectedTorrentId: Binding<Int?> = .constant(nil)
    ) {
        self.viewModel = viewModel
        self._selectedTorrentId = selectedTorrentId
    }

    init(selectedTorrentId: Binding<Int?> = .constant(nil)) {
        self.viewModel = TorrentListViewModel()
        self._selectedTorrentId = selectedTorrentId
    }

    var body: some View {
        let activeServerName = environment?.activeServer?.name ?? ""

        mainContent
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ServerSelectionMenuView(
                        servers: environment?.serverRepository.servers ?? [],
                        activeServerId: environment?.activeServer?.id,
                        onSelectServer: { server in
                            environment?.switchServer(to: server)
                        },
                        onManageServers: {
                            isPresentingServerList = true
                        },
                        onSupportLoza: {
                            isPresentingTipJar = true
                        },
                        onAbout: {
                            isPresentingAbout = true
                        }
                    )
                    .equatable()
                }

                ToolbarItem(placement: .principal) {
                    TorrentListPrincipalHeaderView(
                        serverName: activeServerName,
                        hasActiveServer: hasActiveServer,
                        viewModel: viewModel
                    )
                }

                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        TorrentListFilterButton(
                            viewModel: viewModel,
                            isShowingFilters: $isShowingFilters
                        )

                        Button {
                            isPresentingAddTorrent = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add Torrent")
                    }
                }
            }
            .sheet(isPresented: $isPresentingServerList) {
                ServerListView()
            }
            .sheet(isPresented: $isPresentingAbout) {
                NavigationStack {
                    AboutView()
                }
            }
            .sheet(isPresented: $isPresentingTipJar) {
                NavigationStack {
                    TipJarView()
                }
            }
            .sheet(isPresented: Binding(
                get: { isPresentingAddTorrent || (environment?.showAddTorrentSheet ?? false) },
                set: { newValue in
                    isPresentingAddTorrent = newValue
                    if !newValue {
                        environment?.showAddTorrentSheet = false
                        environment?.pendingMagnetURL = nil
                        environment?.pendingTorrentFileData = nil
                        environment?.pendingTorrentFileName = nil
                    }
                }
            )) {
                AddTorrentView(
                    initialMagnetOrUrl: environment?.pendingMagnetURL,
                    initialFileData: environment?.pendingTorrentFileData,
                    initialFileName: environment?.pendingTorrentFileName,
                    availableServerTags: viewModel.availableTags
                ) {
                    isPresentingAddTorrent = false
                    environment?.showAddTorrentSheet = false
                    environment?.pendingMagnetURL = nil
                    environment?.pendingTorrentFileData = nil
                    environment?.pendingTorrentFileName = nil
                    Task {
                        await viewModel.refresh()
                    }
                }
                .id(environment?.pendingTorrentFileName ?? environment?.pendingMagnetURL ?? "default")
            }
            .navigationDestination(for: Int.self) { torrentId in
                if let torrent = viewModel.torrents.first(where: { $0.id == torrentId }) {
                    TorrentDetailView(
                        torrent: torrent,
                        client: viewModel.client,
                        availableServerTags: viewModel.availableTags,
                        initialConnectionError: viewModel.connectionErrorMessage,
                        onTagsChanged: { id, newLabels in
                            viewModel.updateTorrentLabels(id: id, labels: newLabels)
                        },
                        onTorrentRenamed: { updatedTorrent in
                            viewModel.applyRenamedTorrent(updatedTorrent)
                        }
                    )
                }
            }
            .onAppear {
                if let environment {
                    viewModel.environment = environment
                }
                viewModel.startPolling()
            }
            .onDisappear {
                viewModel.stopPolling()
            }
            .onChange(of: scenePhase) { _, newPhase in
                viewModel.handleScenePhaseChange(to: newPhase)
            }
            .onChange(of: environment?.clientUpdateToken) { _, _ in
                selectedTorrentId = nil
                viewModel.resetForNewServer()
            }
    }

    // MARK: - Subviews

    private var hasConfiguredServers: Bool {
        if viewModel.client != nil {
            return true
        }
        return environment?.hasConfiguredServer ?? false
    }

    private var hasActiveServer: Bool {
        if viewModel.client != nil {
            return true
        }
        return environment?.activeServer != nil
    }

    @ViewBuilder
    private var mainContent: some View {
        if !hasConfiguredServers {
            noServersConfiguredView
        } else if !hasActiveServer {
            noActiveServerSelectedView
        } else {
            TorrentListContentView(
                viewModel: viewModel,
                selectedTorrentId: $selectedTorrentId,
                isPresentingAddTorrent: $isPresentingAddTorrent,
                isShowingFilters: $isShowingFilters
            )
        }
    }

    @ViewBuilder
    private var noServersConfiguredView: some View {
        ContentUnavailableView {
            Label("No Servers", systemImage: "server.rack")
        } description: {
            Text("Configure a Transmission server to remotely manage downloads.")
        } actions: {
            Button("Configure Server") {
                isPresentingServerList = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var noActiveServerSelectedView: some View {
        ContentUnavailableView {
            Label("No Server Selected", systemImage: "network.slash")
        } description: {
            Text("Select a server from the list to view torrents.")
        } actions: {
            Button("Select Server") {
                isPresentingServerList = true
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

// MARK: - Isolated Toolbar & Content Subviews

@MainActor
private struct TorrentListPrincipalHeaderView: View {
    let serverName: String
    let hasActiveServer: Bool
    let viewModel: TorrentListViewModel

    var body: some View {
        if hasActiveServer {
            VStack(spacing: 1) {
                if !serverName.isEmpty {
                    Text(serverName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                SpeedIndicatorView(
                    downloadSpeed: viewModel.sessionStats?.downloadSpeed ?? 0,
                    uploadSpeed: viewModel.sessionStats?.uploadSpeed ?? 0
                )
                .accessibilityIdentifier("speedIndicator")
            }
        } else if !serverName.isEmpty {
            Text(serverName)
                .font(.headline)
                .lineLimit(1)
        }
    }
}

@MainActor
private struct TorrentListFilterButton: View {
    @Bindable var viewModel: TorrentListViewModel
    @Binding var isShowingFilters: Bool

    var body: some View {
        Button {
            isShowingFilters.toggle()
        } label: {
            Image(systemName: viewModel.hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                .foregroundStyle(viewModel.hasActiveFilters ? Color.accentColor : Color.primary)
        }
        .accessibilityLabel("Filters")
        .accessibilityIdentifier("filterButton")
        .popover(isPresented: $isShowingFilters) {
            FilterPopoverView(viewModel: viewModel)
                .presentationCompactAdaptation(.popover)
        }
    }
}

@MainActor
private struct TorrentListContentView: View {
    @Environment(\.topToastInset) private var topToastInset
    @Bindable var viewModel: TorrentListViewModel
    @Binding var selectedTorrentId: Int?
    @Binding var isPresentingAddTorrent: Bool
    @Binding var isShowingFilters: Bool
    @State private var renameTarget: RenamePromptTarget?
    @State private var renameGeneration: UUID?

    var body: some View {
        List {
            if !viewModel.hasLoadedOnce {
                if let error = viewModel.connectionErrorMessage ?? viewModel.errorMessage, !viewModel.isLoading {
                    initialErrorView(message: error)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else {
                    HStack {
                        Spacer()
                        ProgressView("Loading Torrents...")
                            .padding(.vertical, 80)
                        Spacer()
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else if viewModel.isFolderGroupingEnabled && !viewModel.hasActiveSearch {
                Section {
                    folderRowItems
                    if viewModel.folderRows.isEmpty && viewModel.displayedTorrents.isEmpty {
                        if viewModel.torrents.isEmpty { emptyFilterView }
                        else { emptyFolderView }
                    } else {
                        torrentRows
                    }
                } header: {
                    TorrentFolderBreadcrumbView(items: viewModel.folderBreadcrumbs) { viewModel.openFolder($0) }
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
            } else if viewModel.displayedTorrents.isEmpty {
                emptyFilterView
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                torrentRows
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListHeaderHeight, 0)
        .contentMargins(.top, topToastInset > 0 ? topToastInset : (viewModel.isFolderGroupingEnabled && !viewModel.hasActiveSearch ? 0 : nil), for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .transaction { transaction in
            transaction.animation = nil
        }
        .confirmationDialog(
            "Delete Torrent?",
            isPresented: $viewModel.showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if let torrent = viewModel.torrentToDelete, let generation = viewModel.torrentDeletionGeneration {
                Button("Delete Torrent Only", role: .destructive) {
                    HapticManager.shared.torrentDeleted()
                    Task {
                        await viewModel.deleteTorrent(id: torrent.id, deleteLocalData: false, expectedGeneration: generation)
                    }
                }
                Button("Delete Torrent and Data", role: .destructive) {
                    HapticManager.shared.torrentDeleted()
                    Task {
                        await viewModel.deleteTorrent(id: torrent.id, deleteLocalData: true, expectedGeneration: generation)
                    }
                }
                Button("Cancel", role: .cancel) {
                    viewModel.torrentToDelete = nil
                }
            }
        } message: {
            if let torrent = viewModel.torrentToDelete {
                Text("Are you sure you want to delete \"\(torrent.name)\"?")
            }
        }
        .searchable(
            text: $viewModel.searchQuery,
            prompt: "Search Torrents..."
        )
        .background {
            TorrentFolderDeletionAlertPresenter(
                deletion: viewModel.pendingFolderDeletion,
                isBusy: viewModel.pendingFolderDeletion.map { viewModel.isFolderBusy($0.folderID) } ?? false,
                onConfirm: { id, deleteLocalData in
                    Task {
                        guard viewModel.pendingFolderDeletion?.id == id else { return }
                        await viewModel.confirmFolderDeletion(deleteLocalData: deleteLocalData)
                    }
                },
                onCancel: { id in
                    if viewModel.pendingFolderDeletion?.id == id { viewModel.cancelFolderDeletion() }
                }
            )
            .frame(width: 0, height: 0)
        }
        .onChange(of: viewModel.serverGeneration) { _, _ in
            renameTarget = nil
            renameGeneration = nil
        }
        .renameAlert(target: $renameTarget) { target, newName in
            guard let generation = renameGeneration, generation == viewModel.serverGeneration else { return }
            Task {
                await viewModel.renameTorrent(id: target.torrentId, newName: newName, expectedGeneration: generation)
            }
        }
    }

    private var torrentRows: some View {
        ForEach(viewModel.displayedTorrents) { torrent in
            let generation = viewModel.serverGeneration
            torrentRowItem(for: torrent)
                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button {
                        HapticManager.shared.torrentStateToggled()
                        Task {
                            await viewModel.toggleTorrentState(torrent: torrent, expectedGeneration: generation)
                        }
                    } label: {
                        Label(
                            torrent.status.isRunning ? "Pause" : "Start",
                            systemImage: torrent.status.isRunning ? "pause.fill" : "play.fill"
                        )
                    }
                    .tint(torrent.status.isRunning ? .orange : .green)
                    .disabled(viewModel.operationRegistry.isBusy(torrent.id))
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        viewModel.confirmDelete(for: torrent, expectedGeneration: generation)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .tint(.red)
                    .disabled(viewModel.operationRegistry.isBusy(torrent.id))

                    Button {
                        renameGeneration = generation
                        renameTarget = RenamePromptTarget(
                            kind: .torrent,
                            torrentId: torrent.id,
                            path: torrent.name,
                            currentBaseName: torrent.name
                        )
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .tint(.blue)
                    .disabled(viewModel.isAnyRenameInProgress(for: torrent.id) || viewModel.operationRegistry.isBusy(torrent.id))
                }
        }
    }

    private var folderRowItems: some View {
        ForEach(viewModel.folderRows) { row in
            Button { viewModel.openFolder(row.id) } label: {
                TorrentFolderRowView(row: row, isBusy: viewModel.isFolderBusy(row.id))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(row.id.accessibilityID)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .leading) {
                if let action = viewModel.folderControlAction(for: row.id) {
                    Button {
                        HapticManager.shared.torrentStateToggled()
                        guard let request = viewModel.prepareFolderControl(action, in: row.id, targetIDs: row.targetIDs, generation: row.generation) else { return }
                        Task { await viewModel.performFolderControl(request) }
                    } label: {
                        Label(folderControlTitle(action, count: row.count), systemImage: action == .pause ? "pause.fill" : "play.fill")
                    }
                    .tint(action == .pause ? .orange : .green)
                    .disabled(viewModel.isFolderBusy(row.id))
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    guard row.generation == viewModel.serverGeneration else { return }
                    viewModel.requestFolderDeletion(row.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(.red)
                .disabled(viewModel.isFolderBusy(row.id))
            }
        }
    }

    private func folderControlTitle(_ action: TorrentFolderControlAction, count: Int) -> String {
        if viewModel.hasActiveFilters {
            return action == .pause ? String(localized: "Pause Matches (\(count))") : String(localized: "Resume Matches (\(count))")
        }
        return action == .pause ? String(localized: "Pause All") : String(localized: "Resume All")
    }

    private var emptyFolderView: some View {
        ContentUnavailableView {
            Label("No Torrents Found", systemImage: "folder")
        } description: {
            Text("No torrents in this folder match the selected filters.")
        } actions: {
            Button("Change Filters") { isShowingFilters = true }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("changeFiltersButton")
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var isPadOrMac: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || UIDevice.current.userInterfaceIdiom == .mac
    }

    @ViewBuilder
    private func torrentRowItem(for torrent: Torrent) -> some View {
        let isRenaming = viewModel.isRenamingTorrent(id: torrent.id)
        if isPadOrMac {
            TorrentRowView(
                torrent: torrent,
                isSelected: selectedTorrentId == torrent.id,
                isRenaming: isRenaming,
                isBusy: viewModel.operationRegistry.isBusy(torrent.id),
                showsDownloadDirectory: viewModel.hasActiveSearch
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture {
                selectedTorrentId = torrent.id
            }
        } else {
            ZStack {
                NavigationLink(value: torrent.id) {
                    EmptyView()
                }
                .opacity(0)

                TorrentRowView(
                    torrent: torrent,
                    isSelected: false,
                    isRenaming: isRenaming,
                    isBusy: viewModel.operationRegistry.isBusy(torrent.id),
                    showsDownloadDirectory: viewModel.hasActiveSearch
                )
            }
        }
    }

    private func initialErrorView(message: String) -> some View {
        ContentUnavailableView {
            Label("Connection Failed", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") {
                Task {
                    await viewModel.refresh()
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var emptyFilterView: some View {
        if !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: viewModel.searchQuery)
        } else if viewModel.hasActiveFilters {
            ContentUnavailableView {
                Label("No Torrents Found", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No torrents match the selected filters.")
            } actions: {
                Button("Reset Filters") {
                    HapticManager.shared.filterSelected()
                    viewModel.resetFilters()
                }
                .buttonStyle(.bordered)
            }
        } else {
            ContentUnavailableView {
                Label("No Torrents", systemImage: "tray")
            } description: {
                Text("Download list on this server is empty.")
            } actions: {
                Button("Add Torrent") {
                    isPresentingAddTorrent = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

#Preview {
    let mock = MockTransmissionClient()
    let vm = TorrentListViewModel(client: mock)
    NavigationStack {
        TorrentListView(viewModel: vm)
    }
}
