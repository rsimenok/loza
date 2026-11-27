import SwiftUI

@MainActor
struct TorrentFolderBreadcrumbView: View {
    let items: [TorrentFolderBreadcrumb]
    let onSelect: (TorrentFolderID) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var breadcrumbLineHeight: CGFloat = 26

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if items.count == 1 {
                    rootLabel
                        .foregroundStyle(Color.primary)
                        .accessibilityValue(String(localized: "Current Folder"))
                        .accessibilityAddTraits(.isSelected)
                } else {
                    Button { onSelect(items.first?.id ?? .root) } label: {
                        rootLabel
                    }
                }
            }
            .frame(maxWidth: items.first?.id != .root && items.count > 1 ? 180 : nil, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel(items.first?.id == .root ? String(localized: "Folders") : (items.first?.title ?? ""))
            .accessibilityIdentifier("folderBreadcrumbRoot")

            if items.count > 1 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(items.dropFirst())) { item in
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                                Group {
                                    if item.id == items.last?.id {
                                        breadcrumbTitle(item)
                                            .foregroundStyle(Color.primary)
                                            .accessibilityValue(String(localized: "Current Folder"))
                                            .accessibilityAddTraits(.isSelected)
                                    } else {
                                        Button { onSelect(item.id) } label: {
                                            breadcrumbTitle(item)
                                        }
                                    }
                                }
                                .id(item.id)
                            }
                        }
                    }
                    .frame(height: breadcrumbLineHeight)
                    .onAppear { if let last = items.last { proxy.scrollTo(last.id, anchor: .trailing) } }
                    .onChange(of: items) { _, items in
                        if let last = items.last { proxy.scrollTo(last.id, anchor: .trailing) }
                    }
                }
            }
        }
        .font(.subheadline)
        .textCase(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: breadcrumbLineHeight)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folderBreadcrumbs")
    }

    private var rootLabel: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder")
            if let root = items.first, root.id != .root {
                Text(verbatim: root.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func breadcrumbTitle(_ item: TorrentFolderBreadcrumb) -> some View {
        if item.id == .unknown { Text("No Folder").lineLimit(1) }
        else { Text(verbatim: item.title).lineLimit(1) }
    }
}
