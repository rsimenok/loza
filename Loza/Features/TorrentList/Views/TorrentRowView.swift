//
//  TorrentRowView.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import SwiftUI

/// Card representing a single torrent download/upload with real-time metrics.
@MainActor
struct TorrentRowView: View {
    let torrent: Torrent
    let isSelected: Bool
    let isRenaming: Bool
    let isBusy: Bool
    let showsDownloadDirectory: Bool

    init(
        torrent: Torrent,
        isSelected: Bool = false,
        isRenaming: Bool = false,
        isBusy: Bool = false,
        showsDownloadDirectory: Bool = false
    ) {
        self.torrent = torrent
        self.isSelected = isSelected
        self.isRenaming = isRenaming
        self.isBusy = isBusy
        self.showsDownloadDirectory = showsDownloadDirectory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: Status badge, inline rename loader & tags
            HStack {
                statusBadge
                if isRenaming || isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer(minLength: 8)
                if !torrent.labels.isEmpty {
                    rowTagsView
                }
            }

            // Title
            Text(torrent.name)
                .font(.body.weight(.semibold))
                .lineLimit(2)
                .foregroundStyle(Color(uiColor: .label))

            if showsDownloadDirectory {
                if let path = TorrentFolderTree.normalize(torrent.downloadDir) {
                    Text(verbatim: path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .accessibilityLabel(path)
                        .accessibilityIdentifier("torrentDirectory:\(torrent.id)")
                } else {
                    Text("No Folder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("torrentDirectory:\(torrent.id)")
                }
            }

            // Error description (if any)
            if torrent.hasError {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                    Text(torrent.errorString)
                        .font(.caption)
                }
                .foregroundStyle(.red)
                .lineLimit(1)
            }

            // Progress Bar (Sleek 4pt rounded capsule)
            customProgressBar

            // Primary Metrics: Percent, total size, ETA / Ratio
            HStack {
                Text("\(torrent.percentDoneString) • \(torrent.formattedTotalSize)")
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))

                Spacer()

                if torrent.status.isDownloading && torrent.eta >= 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                            .font(.caption2)
                        Text("ETA: \(torrent.formattedETA)")
                    }
                    .font(.caption)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                } else if torrent.status.isSeeding {
                    Text("Ratio: \(torrent.formattedUploadRatio)")
                        .font(.caption)
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                }
            }

            // Secondary Metrics: Speeds and Peers info
            HStack(spacing: 12) {
                if torrent.rateDownload > 0 || torrent.status.isDownloading {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down")
                            .font(.caption2.bold())
                        Text(torrent.formattedDownloadSpeed)
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(Color.accentColor)
                }

                if torrent.rateUpload > 0 || torrent.status.isSeeding {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up")
                            .font(.caption2.bold())
                        Text(torrent.formattedUploadSpeed)
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "person.2.fill")
                        .font(.caption2)
                    Text("\(torrent.peersConnected) (↓\(torrent.peersSendingToUs) • ↑\(torrent.peersGettingFromUs))")
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(Color(uiColor: .secondaryLabel))
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 2)
            }
        }
    }

    // MARK: - Subviews & Styling

    @ViewBuilder
    private var customProgressBar: some View {
        let progress = min(1.0, max(0.0, torrent.percentDone))
        Capsule()
            .fill(Color(.tertiarySystemFill))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    if progress > 0 {
                        Capsule()
                            .fill(progressTint)
                            .frame(width: max(4, proxy.size.width * CGFloat(progress)), height: 4)
                    }
                }
            }
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private var statusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)

            Text(statusTitle)
                .font(.caption2.weight(.medium))
                .foregroundStyle(statusColor)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(statusColor.opacity(0.12))
        .clipShape(Capsule())
    }

    @ViewBuilder
    private var rowTagsView: some View {
        let displayLimit = 2
        let visibleTags = Array(torrent.labels.prefix(displayLimit))
        let overflowCount = torrent.labels.count - displayLimit

        HStack(spacing: 4) {
            ForEach(visibleTags, id: \.self) { tag in
                Text(tag)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.secondarySystemFill), in: Capsule())
            }

            if overflowCount > 0 {
                Text("+\(overflowCount)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
        }
    }

    private var statusTitle: String {
        if torrent.hasError {
            return String(localized: "Error")
        }
        return torrent.status.displayTitle
    }

    private var statusColor: Color {
        if torrent.hasError {
            return .red
        }
        switch torrent.status {
        case .download:
            return .accentColor
        case .seed:
            return .green
        case .stopped:
            return .secondary
        case .check, .checkWait:
            return .orange
        case .downloadWait, .seedWait:
            return .purple
        }
    }

    private var progressTint: Color {
        if torrent.hasError {
            return .red
        }
        switch torrent.status {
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
}

#Preview {
    let samples = MockTransmissionClient.defaultSampleTorrents()
    List {
        ForEach(samples) { sample in
            TorrentRowView(torrent: sample)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
    }
    .listStyle(.plain)
}
