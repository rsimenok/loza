//
//  TorrentFilter.swift
//  Loza
//
//  Created by Roman Simenok on 29.10.2026.
//

import Foundation

/// Status filter categories for categorizing and displaying torrent lists.
enum TorrentStatusCategory: String, CaseIterable, Identifiable, Sendable {
    case downloading
    case seeding
    case paused
    case error

    var id: String { rawValue }

    var title: String {
        switch self {
        case .downloading:
            return String(localized: "Downloading")
        case .seeding:
            return String(localized: "Seeding")
        case .paused:
            return String(localized: "Paused")
        case .error:
            return String(localized: "Errors")
        }
    }

    var systemImage: String {
        switch self {
        case .downloading:
            return "arrow.down.circle"
        case .seeding:
            return "arrow.up.circle"
        case .paused:
            return "pause.circle"
        case .error:
            return "exclamationmark.triangle"
        }
    }

    /// Evaluates if a given torrent matches this status category.
    func matches(_ torrent: Torrent) -> Bool {
        switch self {
        case .downloading:
            return torrent.status.isDownloading
        case .seeding:
            return torrent.status.isSeeding
        case .paused:
            return torrent.status == .stopped
        case .error:
            return torrent.hasError
        }
    }
}

typealias TorrentFilter = TorrentStatusCategory

/// Folder filter option representing a normalized `downloadDir` path and its display title.
struct TorrentFolderOption: Identifiable, Hashable, Sendable {
    let path: String
    let title: String

    var id: String { path }

    /// Normalizes a raw `downloadDir` string by trimming whitespace and collapsing trailing slashes (preserving `"/"`).
    static func normalize(_ rawPath: String?) -> String? {
        guard var trimmed = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        while trimmed.count > 1 && trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    /// Builds sorted folder filter options from torrents, disambiguating colliding leaf names with parent segments.
    static func options(from torrents: [Torrent]) -> [TorrentFolderOption] {
        let uniquePaths = Set(torrents.compactMap { normalize($0.downloadDir) })
        guard !uniquePaths.isEmpty else { return [] }

        var segmentsByPath: [String: [String]] = [:]
        var depthsByPath: [String: Int] = [:]
        for path in uniquePaths {
            if path == "/" {
                segmentsByPath[path] = ["/"]
            } else {
                let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
                segmentsByPath[path] = parts.isEmpty ? [path] : parts
            }
            depthsByPath[path] = 1
        }

        func candidateTitle(for path: String) -> String {
            let segments = segmentsByPath[path] ?? [path]
            let depth = depthsByPath[path] ?? 1
            return segments.suffix(depth).joined(separator: "/")
        }

        while true {
            let grouped = Dictionary(grouping: uniquePaths, by: candidateTitle(for:))
            var expandedAny = false

            for (_, paths) in grouped where paths.count > 1 {
                for path in paths {
                    let maxDepth = segmentsByPath[path]?.count ?? 1
                    let currentDepth = depthsByPath[path] ?? 1
                    if currentDepth < maxDepth {
                        depthsByPath[path] = currentDepth + 1
                        expandedAny = true
                    }
                }
            }

            if !expandedAny {
                break
            }
        }

        // Fallback to full normalized path if any distinct paths still share the same title.
        let finalGrouped = Dictionary(grouping: uniquePaths, by: candidateTitle(for:))
        return uniquePaths
            .map { path in
                let title = candidateTitle(for: path)
                let resolvedTitle = (finalGrouped[title]?.count ?? 0) > 1 ? path : title
                return TorrentFolderOption(path: path, title: resolvedTitle)
            }
            .sorted { lhs, rhs in
                let comparison = lhs.title.localizedStandardCompare(rhs.title)
                if comparison == .orderedSame {
                    return lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
                }
                return comparison == .orderedAscending
            }
    }
}
