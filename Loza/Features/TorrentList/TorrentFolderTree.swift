import Foundation

nonisolated enum TorrentFolderID: Hashable, Sendable {
    case root
    case directory(String)
    case unknown

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.root, .root), (.unknown, .unknown): true
        case (.directory(let a), .directory(let b)): a.utf8.elementsEqual(b.utf8)
        default: false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .root: hasher.combine(0)
        case .unknown: hasher.combine(1)
        case .directory(let path):
            hasher.combine(2)
            for byte in path.utf8 { hasher.combine(byte) }
        }
    }

    var path: String? {
        if case .directory(let path) = self { return path }
        return nil
    }

    var accessibilityID: String {
        switch self {
        case .root: "folder:root"
        case .directory(let path): "folder:" + path
        case .unknown: "folder:unknown"
        }
    }
}

nonisolated struct TorrentFolderNode: Equatable, Sendable {
    let id: TorrentFolderID
    let parentID: TorrentFolderID?
    var childIDs: [TorrentFolderID] = []
    var directTorrentIDs: Set<Int> = []
    var subtreeTorrentIDs: Set<Int> = []
}

nonisolated struct TorrentFolderBranch: Identifiable, Equatable, Sendable {
    let id: TorrentFolderID
    let title: String
}

nonisolated struct TorrentFolderBreadcrumb: Identifiable, Equatable, Sendable {
    let id: TorrentFolderID
    let title: String
}

nonisolated struct TorrentFolderRow: Identifiable, Equatable, Sendable {
    let id: TorrentFolderID
    let title: String
    let count: Int
    let targetIDs: Set<Int>
    let generation: UUID
}

nonisolated struct TorrentFolderTree: Equatable, Sendable {
    private var nodes: [TorrentFolderID: TorrentFolderNode] = [.root: .init(id: .root, parentID: nil)]

    static func normalize(_ path: String?) -> String? {
        guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        return (path.hasPrefix("/") ? "/" : "") + parts.joined(separator: "/")
    }

    init(torrents: [Torrent] = []) {
        for torrent in torrents {
            var ancestors: [TorrentFolderID] = [.root]
            if let path = Self.normalize(torrent.downloadDir) {
                var partial = path.hasPrefix("/") ? "/" : ""
                for part in path.split(separator: "/") {
                    partial += (partial.isEmpty || partial == "/" ? "" : "/") + part
                    let id = TorrentFolderID.directory(partial)
                    let parent = ancestors.last!
                    if nodes[id] == nil {
                        nodes[id] = .init(id: id, parentID: parent)
                        nodes[parent]?.childIDs.append(id)
                    }
                    ancestors.append(id)
                }
            } else {
                if nodes[.unknown] == nil {
                    nodes[.unknown] = .init(id: .unknown, parentID: .root)
                    nodes[.root]?.childIDs.append(.unknown)
                }
                ancestors.append(.unknown)
            }
            nodes[ancestors.last!]?.directTorrentIDs.insert(torrent.id)
            for id in ancestors { nodes[id]?.subtreeTorrentIDs.insert(torrent.id) }
        }
        for id in Array(nodes.keys) {
            nodes[id]?.childIDs.sort { lhs, rhs in
                if lhs == .unknown { return false }
                if rhs == .unknown { return true }
                let a = Self.componentName(lhs), b = Self.componentName(rhs)
                let comparison = a.localizedStandardCompare(b)
                return comparison == .orderedSame
                    ? (lhs.path ?? "").utf8.lexicographicallyPrecedes((rhs.path ?? "").utf8)
                    : comparison == .orderedAscending
            }
        }
    }

    func node(_ id: TorrentFolderID) -> TorrentFolderNode? { nodes[id] }

    /// Skip a sole wrapper branch using the complete tree, independent of filters.
    var browsingRootID: TorrentFolderID {
        guard let root = nodes[.root], root.directTorrentIDs.isEmpty,
              root.childIDs.count == 1,
              let branch = branches(in: .root).first,
              case .directory = branch.id else { return .root }
        return branch.id
    }

    func branches(in id: TorrentFolderID) -> [TorrentFolderBranch] {
        (nodes[id]?.childIDs ?? []).map { child in
            var destination = child
            var names = [Self.componentName(child)]
            while let node = nodes[destination], node.directTorrentIDs.isEmpty, node.childIDs.count == 1 {
                destination = node.childIDs[0]
                names.append(Self.componentName(destination))
            }
            return .init(id: destination, title: names.joined(separator: "/"))
        }
    }

    func breadcrumbs(to id: TorrentFolderID) -> [TorrentFolderBreadcrumb] {
        guard nodes[id] != nil else { return breadcrumbs(to: nearestExistingAncestor(of: id)) }
        var route: [TorrentFolderID] = []
        var cursor: TorrentFolderID? = id
        while let current = cursor {
            route.append(current)
            cursor = nodes[current]?.parentID
        }
        route.reverse()
        var result: [TorrentFolderBreadcrumb] = [.init(id: .root, title: "")]
        var names: [String] = []
        for current in route.dropFirst() {
            names.append(Self.componentName(current))
            if current == id || !(nodes[current]?.directTorrentIDs.isEmpty ?? true) || (nodes[current]?.childIDs.count ?? 0) != 1 {
                result.append(.init(id: current, title: names.joined(separator: "/")))
                names = []
            }
        }
        return result
    }

    func nearestExistingAncestor(of id: TorrentFolderID) -> TorrentFolderID {
        if nodes[id] != nil { return id }
        guard var path = id.path else { return .root }
        while let slash = path.lastIndex(of: "/") {
            path = String(path[..<slash])
            if path.isEmpty { break }
            let ancestor = TorrentFolderID.directory(path)
            if nodes[ancestor] != nil { return ancestor }
        }
        return .root
    }

    private static func componentName(_ id: TorrentFolderID) -> String {
        id.path?.split(separator: "/").last.map(String.init) ?? ""
    }
}
