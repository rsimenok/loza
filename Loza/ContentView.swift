//
//  ContentView.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import SwiftUI

private struct TopToastInsetEnvironmentKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Additional top scroll-content inset needed on compact layouts when the top error toast pill is visible.
    var topToastInset: CGFloat {
        get { self[TopToastInsetEnvironmentKey.self] }
        set { self[TopToastInsetEnvironmentKey.self] = newValue }
    }
}

private struct TopToastHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    nonisolated static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@MainActor
struct ContentView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var listViewModel = TorrentListViewModel()
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var selectedTorrentId: Int?
    @State private var topToastHeight: CGFloat = 0

    var body: some View {
        let activeActionError = listViewModel.actionErrorMessage ?? environment.actionErrorMessage
        let activeConnectionError = listViewModel.hasLoadedOnce
            ? (listViewModel.connectionErrorMessage ?? environment.connectionErrorMessage)
            : nil
        let toastPlacement: ErrorToastPlacement = horizontalSizeClass == .compact ? .top : .bottom
        let computedTopInset: CGFloat = (toastPlacement == .top && topToastHeight > 0)
            ? topToastHeight + 12
            : 0

        NavigationSplitView(columnVisibility: $columnVisibility) {
            TorrentListView(
                viewModel: listViewModel,
                selectedTorrentId: $selectedTorrentId
            )
            .navigationSplitViewColumnWidth(min: 340, ideal: 400, max: 500)
        } detail: {
            TorrentSplitDetailColumnView(
                viewModel: listViewModel,
                selectedTorrentId: $selectedTorrentId
            )
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: listViewModel.torrents.map(\.id)) { _, ids in
            if let selectedTorrentId, !ids.contains(selectedTorrentId) {
                self.selectedTorrentId = nil
            }
        }
        .environment(\.topToastInset, computedTopInset)
        .overlay(alignment: toastPlacement == .top ? .top : .bottom) {
            ErrorToastOverlayView(
                actionError: activeActionError,
                connectionError: activeConnectionError,
                isRetryingConnection: listViewModel.isLoading,
                placement: toastPlacement,
                onDismissActionError: {
                    listViewModel.dismissActionError()
                    environment.dismissActionError()
                },
                onRetryConnection: {
                    Task {
                        await listViewModel.refresh()
                    }
                }
            )
        }
        .onPreferenceChange(TopToastHeightPreferenceKey.self) { newHeight in
            topToastHeight = newHeight
        }
        .onChange(of: activeActionError == nil && activeConnectionError == nil) { _, isEmpty in
            if isEmpty {
                topToastHeight = 0
            }
        }
        .animation(.spring(duration: 0.25), value: activeActionError)
        .animation(.spring(duration: 0.25), value: activeConnectionError)
        .animation(.spring(duration: 0.25), value: computedTopInset)
    }
}

private enum ErrorToastPlacement {
    case top
    case bottom
}

@MainActor
private struct ErrorToastOverlayView: View {
    let actionError: String?
    let connectionError: String?
    let isRetryingConnection: Bool
    let placement: ErrorToastPlacement
    let onDismissActionError: () -> Void
    let onRetryConnection: () -> Void

    @State private var actionDragOffsetY: CGFloat = 0

    var body: some View {
        if actionError != nil || connectionError != nil {
            VStack(spacing: 8) {
                if placement == .top {
                    connectionPill
                    actionPill
                } else {
                    actionPill
                    connectionPill
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: TopToastHeightPreferenceKey.self,
                        value: placement == .top ? proxy.size.height : 0
                    )
                }
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 16)
            .padding(.top, placement == .top ? 56 : 0)
            .padding(.bottom, placement == .bottom ? 12 : 0)
            .onChange(of: placement) { _, _ in
                actionDragOffsetY = 0
            }
        }
    }

    @ViewBuilder
    private var actionPill: some View {
        if let actionError {
            let transitionEdge: Edge = placement == .top ? .top : .bottom
            let clampedOffsetY = placement == .top
                ? min(0, actionDragOffsetY)
                : max(0, actionDragOffsetY)

            ErrorToastPill(message: actionError, lineLimit: 3) {
                Button {
                    onDismissActionError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("dismissErrorToastButton")
            }
            .accessibilityIdentifier("actionErrorToastPill")
            .offset(y: clampedOffsetY)
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        let isValidDirection = placement == .top
                            ? value.translation.height < 0
                            : value.translation.height > 0
                        if isValidDirection {
                            actionDragOffsetY = value.translation.height
                        }
                    }
                    .onEnded { value in
                        let shouldDismiss = placement == .top
                            ? (value.translation.height < -16 || value.predictedEndTranslation.height < -28)
                            : (value.translation.height > 16 || value.predictedEndTranslation.height > 28)
                        if shouldDismiss {
                            actionDragOffsetY = 0
                            onDismissActionError()
                        } else {
                            withAnimation(.spring(duration: 0.2)) {
                                actionDragOffsetY = 0
                            }
                        }
                    }
            )
            .transition(.move(edge: transitionEdge).combined(with: .opacity))
            .onChange(of: actionError) { _, _ in
                actionDragOffsetY = 0
            }
        }
    }

    @ViewBuilder
    private var connectionPill: some View {
        if let connectionError {
            let transitionEdge: Edge = placement == .top ? .top : .bottom

            ErrorToastPill(message: connectionError, lineLimit: 2) {
                Button {
                    onRetryConnection()
                } label: {
                    if isRetryingConnection {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Try Again")
                    }
                }
                .font(.caption.bold())
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
                .disabled(isRetryingConnection)
                .accessibilityIdentifier("retryConnectionToastButton")
            }
            .accessibilityIdentifier("connectionErrorToastPill")
            .transition(.move(edge: transitionEdge).combined(with: .opacity))
        }
    }
}

@MainActor
private struct ErrorToastPill<Trailing: View>: View {
    let message: String
    let lineLimit: Int
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)

            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(lineLimit)
                .frame(maxWidth: .infinity, alignment: .leading)

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            shape
                .fill(.ultraThinMaterial)
                .overlay {
                    shape.fill(Color.red.opacity(0.14))
                }
        }
        .overlay {
            shape.strokeBorder(Color.red.opacity(0.35), lineWidth: 1)
        }
        .clipShape(shape)
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

@MainActor
private struct TorrentSplitDetailColumnView: View {
    let viewModel: TorrentListViewModel
    @Binding var selectedTorrentId: Int?

    var body: some View {
        if let selectedTorrentId,
           let torrent = viewModel.torrents.first(where: { $0.id == selectedTorrentId }) {
            TorrentDetailView(
                torrent: torrent,
                client: viewModel.client,
                availableServerTags: viewModel.availableTags,
                initialConnectionError: viewModel.connectionErrorMessage,
                onDeleted: {
                    if self.selectedTorrentId == torrent.id { self.selectedTorrentId = nil }
                },
                onTagsChanged: { id, newLabels in
                    viewModel.updateTorrentLabels(id: id, labels: newLabels)
                },
                onTorrentRenamed: { updatedTorrent in
                    viewModel.applyRenamedTorrent(updatedTorrent)
                }
            )
            .id(selectedTorrentId)
        } else {
            ContentUnavailableView(
                String(localized: "No Torrent Selected"),
                systemImage: "arrow.down.circle",
                description: Text("Select a torrent from the sidebar to view details, files, and connected peers.")
            )
        }
    }
}

#Preview {
    ContentView()
        .environment(AppEnvironment())
}
