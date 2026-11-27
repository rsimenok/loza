import SwiftUI

@MainActor
struct TorrentFolderRowView: View {
    let row: TorrentFolderRow
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "folder")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            if row.id == .unknown {
                Text("No Folder")
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(verbatim: row.title)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(row.count, format: .number)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if isBusy { ProgressView().controlSize(.small) }
            else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
