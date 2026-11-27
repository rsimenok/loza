//
//  TorrentDetailView.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import SwiftUI

/// Detailed view showing all metrics, files, peer statistics, and controls for a single torrent.
struct TorrentDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.topToastInset) private var topToastInset
    @Environment(AppEnvironment.self) private var environment: AppEnvironment?

    @State private var viewModel: TorrentDetailViewModel
    @State private var showDeleteConfirmation: Bool = false
    @State private var hasCopiedHash: Bool = false
    @State private var renameTarget: RenamePromptTarget?
    private let sourceTorrent: Torrent
    private var onDeleted: (() -> Void)?

    init(
        torrent: Torrent,
        client: TransmissionClientProtocol? = nil,
        availableServerTags: [String] = [],
        initialConnectionError: String? = nil,
        onDeleted: (() -> Void)? = nil,
        onTagsChanged: ((Int, [String]) -> Void)? = nil,
        onTorrentRenamed: ((Torrent) -> Void)? = nil
    ) {
        let vm = TorrentDetailViewModel(
            torrent: torrent,
            client: client,
            availableServerTags: availableServerTags,
            initialConnectionError: initialConnectionError
        )
        vm.onTagsChanged = onTagsChanged
        vm.onTorrentRenamed = onTorrentRenamed
        self._viewModel = State(wrappedValue: vm)
        self.sourceTorrent = torrent
        self.onDeleted = onDeleted
    }

    init(viewModel: TorrentDetailViewModel, onDeleted: (() -> Void)? = nil) {
        self._viewModel = State(wrappedValue: viewModel)
        self.sourceTorrent = viewModel.torrent
        self.onDeleted = onDeleted
    }

    var body: some View {
        List {
            // MARK: - Section «Статус»
            statusSection

            // MARK: - Section «Швидкість та трафік»
            speedAndTrafficSection

            // MARK: - Section «Теги»
            tagsSection

            // MARK: - Section «Піри»
            peersSection

            // MARK: - Section «Файли»
            filesSection

            // MARK: - Section «Інформація»
            informationSection
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, topToastInset > 0 ? topToastInset : nil, for: .scrollContent)
        .accessibilityIdentifier("torrentDetailView")
        .navigationTitle(viewModel.torrent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // Play / Pause Button
                Button {
                    HapticManager.shared.torrentStateToggled()
                    Task {
                        await viewModel.toggleState()
                    }
                } label: {
                    Image(systemName: viewModel.torrent.status.isRunning ? "pause.fill" : "play.fill")
                }
                .tint(viewModel.torrent.status.isRunning ? .orange : .green)
                .disabled(viewModel.isMutationInProgress)
                .accessibilityLabel(viewModel.torrent.status.isRunning ? String(localized: "Pause") : String(localized: "Start"))

                // Rename Torrent Button
                Button {
                    renameTarget = RenamePromptTarget(
                        kind: .torrent,
                        torrentId: viewModel.torrent.id,
                        path: viewModel.torrent.name,
                        currentBaseName: viewModel.torrent.name
                    )
                } label: {
                    if viewModel.isRenamingTorrent {
                        ProgressView()
                    } else {
                        Image(systemName: "pencil")
                    }
                }
                .disabled(viewModel.isRenamingAny || viewModel.isMutationInProgress)
                .accessibilityLabel("Rename Torrent")

                // Delete Button
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .tint(.red)
                .disabled(viewModel.isMutationInProgress)
                .accessibilityLabel("Delete Torrent")
                .confirmationDialog(
                    "Delete Torrent?",
                    isPresented: $showDeleteConfirmation,
                    titleVisibility: .visible
                ) {
                    Button("Delete Torrent Only", role: .destructive) {
                        HapticManager.shared.torrentDeleted()
                        Task {
                            do {
                                try await viewModel.delete(deleteLocalData: false)
                                onDeleted?()
                                dismiss()
                            } catch {
                                // Error handled by viewModel.errorMessage
                            }
                        }
                    }
                    Button("Delete Torrent and Data", role: .destructive) {
                        HapticManager.shared.torrentDeleted()
                        Task {
                            do {
                                try await viewModel.delete(deleteLocalData: true)
                                onDeleted?()
                                dismiss()
                            } catch {
                                // Error handled by viewModel.errorMessage
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Are you sure you want to delete \"\(viewModel.torrent.name)\"?")
                }
            }
        }
        .refreshable {
            await viewModel.refresh()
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
        .onChange(of: sourceTorrent) { _, updated in
            viewModel.applyExternalTorrent(updated)
        }
        .renameAlert(target: $renameTarget) { target, newName in
            Task {
                switch target.kind {
                case .torrent:
                    await viewModel.renameTorrent(newName: newName)
                case .file:
                    await viewModel.renameFile(path: target.path, newName: newName)
                }
            }
        }
    }

    // MARK: - Section Views

    private var statusSection: some View {
        Section("Status") {
            // Unified Status header & Progress bar
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(viewModel.torrent.status.localizedName, systemImage: viewModel.torrent.status.systemImageName)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(viewModel.torrent.status.badgeColor.opacity(0.15))
                        .foregroundStyle(viewModel.torrent.status.badgeColor)
                        .clipShape(Capsule())

                    Spacer()

                    Text(viewModel.torrent.percentDoneString)
                        .font(.title3.bold().monospacedDigit())
                }

                ProgressView(value: min(1.0, max(0.0, viewModel.torrent.percentDone)))
                    .progressViewStyle(.linear)
                    .tint(progressTint)
            }
            .padding(.vertical, 4)

            // ETA
            LabeledContent {
                Text(viewModel.torrent.formattedETA)
                    .foregroundStyle(.primary)
            } label: {
                Label("Remaining Time (ETA)", systemImage: "clock")
            }

            // Ratio
            LabeledContent {
                Text(viewModel.torrent.formattedUploadRatio)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            } label: {
                Label("Ratio", systemImage: "arrow.triangle.swap")
            }

            // Error notice if present
            if viewModel.torrent.hasError {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tracker Message")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(viewModel.torrent.errorString)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private var speedAndTrafficSection: some View {
        Section("Speed and Traffic") {
            LabeledContent {
                Text(viewModel.torrent.formattedDownloadSpeed)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
            } label: {
                Label("Download", systemImage: "arrow.down")
            }

            LabeledContent {
                Text(viewModel.torrent.formattedUploadSpeed)
                    .monospacedDigit()
                    .foregroundStyle(.green)
            } label: {
                Label("Upload", systemImage: "arrow.up")
            }

            LabeledContent {
                Text(viewModel.torrent.formattedTotalSize)
            } label: {
                Label("Total Size", systemImage: "internaldrive")
            }

            LabeledContent {
                Text(viewModel.torrent.formattedDownloadedEver)
            } label: {
                Label("Downloaded", systemImage: "arrow.down.circle")
            }

            LabeledContent {
                Text(viewModel.torrent.formattedUploadedEver)
            } label: {
                Label("Uploaded", systemImage: "arrow.up.circle")
            }
        }
    }

    private var tagsSection: some View {
        Section("Tags") {
            TagEditorView(
                tags: Binding(
                    get: { viewModel.torrent.labels },
                    set: { viewModel.torrent.labels = $0 }
                ),
                availableServerTags: viewModel.availableServerTags,
                onTagAdded: { newTag in
                    Task {
                        await viewModel.addTag(newTag)
                    }
                },
                onTagRemoved: { removedTag in
                    Task {
                        await viewModel.removeTag(removedTag)
                    }
                }
            )
        }
    }

    private var peersSection: some View {
        Section("Peers") {
            LabeledContent {
                Text("\(viewModel.torrent.peersConnected)")
                    .monospacedDigit()
            } label: {
                Label("Connected Peers", systemImage: "person.2")
            }

            LabeledContent {
                Text("\(viewModel.torrent.peersSendingToUs)")
                    .monospacedDigit()
            } label: {
                Label("Downloading From", systemImage: "arrow.down.right")
            }

            LabeledContent {
                Text("\(viewModel.torrent.peersGettingFromUs)")
                    .monospacedDigit()
            } label: {
                Label("Seeding To", systemImage: "arrow.up.right")
            }
        }
    }

    private var filesSection: some View {
        Section("Files (\(viewModel.torrent.files.count))") {
            if viewModel.torrent.files.isEmpty {
                Text("File list is empty")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.torrent.files) { file in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: fileIconName(for: file.name))
                                .foregroundStyle(.secondary)
                                .frame(width: 20)

                            Text(file.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)

                            Spacer(minLength: 4)

                            if viewModel.renamingFilePath == file.name {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(file.percentDoneString)
                                    .font(.caption.monospacedDigit().bold())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        ProgressView(value: file.progress)
                            .progressViewStyle(.linear)
                            .tint(.accentColor)

                        HStack {
                            Text("\(file.formattedBytesCompleted) of \(file.formattedLength)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            Spacer()
                        }
                    }
                    .padding(.vertical, 2)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        renameFileButton(for: file)
                            .tint(.blue)
                    }
                    .contextMenu {
                        renameFileButton(for: file)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func renameFileButton(for file: TorrentFile) -> some View {
        Button {
            renameTarget = RenamePromptTarget(
                kind: .file,
                torrentId: viewModel.torrent.id,
                path: file.name,
                currentBaseName: TorrentNameValidator.baseName(forFilePath: file.name)
            )
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        .disabled(viewModel.isRenamingAny || viewModel.isMutationInProgress)
    }

    private var informationSection: some View {
        Section("Information") {
            // Hash with copy button
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Torrent Hash")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    if hasCopiedHash {
                        Text("Copied!")
                            .font(.caption.bold())
                            .foregroundStyle(.green)
                    }
                }

                HStack {
                    Text(viewModel.torrent.hashString.isEmpty ? "—" : viewModel.torrent.hashString)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    if !viewModel.torrent.hashString.isEmpty {
                        Button {
                            UIPasteboard.general.string = viewModel.torrent.hashString
                            hasCopiedHash = true
                            HapticManager.shared.impact(.light)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                hasCopiedHash = false
                            }
                        } label: {
                            Image(systemName: hasCopiedHash ? "checkmark.circle.fill" : "doc.on.doc")
                                .foregroundStyle(hasCopiedHash ? .green : .accentColor)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Copy Hash")
                    }
                }
            }
            .padding(.vertical, 2)

            LabeledContent {
                Text(viewModel.torrent.primaryTrackerHost ?? "—")
                    .textSelection(.enabled)
            } label: {
                Label("Tracker", systemImage: "globe")
            }

            if let comment = viewModel.torrent.trimmedComment {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "text.bubble")
                        .font(.body)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24, alignment: .center)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Comment")
                            .font(.body)
                            .foregroundStyle(.primary)

                        if let commentURL = viewModel.torrent.commentURL {
                            Link(destination: commentURL) {
                                HStack(alignment: .top, spacing: 6) {
                                    Text(comment)
                                        .font(.subheadline)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Image(systemName: "arrow.up.right.square")
                                        .font(.caption)
                                        .padding(.top, 2)
                                }
                            }
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = comment
                                    HapticManager.shared.impact(.light)
                                } label: {
                                    Label("Copy Comment", systemImage: "doc.on.doc")
                                }
                            }
                        } else {
                            Text(comment)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "folder")
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, alignment: .center)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Location")
                        .font(.body)
                        .foregroundStyle(.primary)

                    Text(viewModel.torrent.fullDownloadPath ?? "—")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(.vertical, 2)

            LabeledContent {
                Text(viewModel.torrent.formattedAddedDate)
            } label: {
                Label("Date Added", systemImage: "calendar")
            }

            LabeledContent {
                Text("\(viewModel.torrent.id)")
                    .monospacedDigit()
            } label: {
                Label("ID", systemImage: "number")
            }
        }
    }

    private var progressTint: Color {
        if viewModel.torrent.hasError {
            return .red
        }
        switch viewModel.torrent.status {
        case .seed, .seedWait:
            return Color.seedingProgress
        case .stopped:
            return Color(.tertiaryLabel)
        case .check, .checkWait:
            return .orange
        case .download, .downloadWait:
            return Color.accentColor
        }
    }

    private func fileIconName(for filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm", "m4v":
            return "film"
        case "mp3", "flac", "wav", "aac", "ogg", "m4a", "alac":
            return "music.note"
        case "iso", "img", "dmg", "cue", "bin":
            return "opticaldisc"
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz":
            return "archivebox"
        case "pdf", "epub", "mobi", "djvu":
            return "book"
        case "jpg", "jpeg", "png", "gif", "webp", "tiff", "svg":
            return "photo"
        case "txt", "nfo", "md", "log":
            return "doc.text"
        case "exe", "apk", "app", "deb", "rpm":
            return "shippingbox"
        default:
            return "doc"
        }
    }
}

#Preview {
    NavigationStack {
        TorrentDetailView(torrent: MockTransmissionClient.defaultSampleTorrents()[0])
            .environment(AppEnvironment())
    }
}
