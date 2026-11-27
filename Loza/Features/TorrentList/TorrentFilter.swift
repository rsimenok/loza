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

nonisolated struct TorrentFilterSelection: Equatable, Sendable {
    var statuses: Set<TorrentStatusCategory> = []
    var tags: Set<String> = []
    var trackers: Set<String> = []

    func matches(_ torrent: Torrent) -> Bool {
        (statuses.isEmpty || statuses.contains { $0.matches(torrent) }) &&
        (tags.isEmpty || !tags.isDisjoint(with: torrent.labels)) &&
        (trackers.isEmpty || !trackers.isDisjoint(with: torrent.trackerHosts))
    }
}

/// Prepared filter metadata. Reading a row's count never scans the torrent array.
struct TorrentFilterIndex: Equatable {
    struct Entry: Equatable {
        let tags: Set<String>
        let trackers: Set<String>
    }

    var entries: [Entry] = []
    var tags: [String] = []
    var trackers: [String] = []
    var statusCounts: [TorrentStatusCategory: Int] = [:]
    var tagCounts: [String: Int] = [:]
    var trackerCounts: [String: Int] = [:]

    init(torrents: [Torrent] = []) {
        entries.reserveCapacity(torrents.count)
        var availableTags = Set<String>()
        var availableTrackers = Set<String>()

        for torrent in torrents {
            let tags = Set(torrent.labels)
            let trackers = torrent.trackerHosts
            entries.append(Entry(tags: tags, trackers: trackers))

            for status in TorrentStatusCategory.allCases where status.matches(torrent) {
                statusCounts[status, default: 0] += 1
            }
            for tag in tags {
                // Count each torrent once per raw label, preserving existing matching semantics.
                tagCounts[tag, default: 0] += 1
                let title = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    availableTags.insert(title)
                }
            }
            for tracker in trackers {
                trackerCounts[tracker, default: 0] += 1
                let title = tracker.trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty {
                    availableTrackers.insert(title)
                }
            }
        }

        tags = availableTags.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        trackers = availableTrackers.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
