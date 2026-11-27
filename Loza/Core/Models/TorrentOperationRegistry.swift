import Foundation
import Observation

nonisolated enum TorrentMutationKind: Equatable, Sendable {
    case start, stop, remove, rename
}

nonisolated struct TorrentMutationToken: Equatable, Sendable {
    let id: UUID
    let generation: UUID
    let torrentIDs: Set<Int>
    let kind: TorrentMutationKind
}

@Observable
@MainActor
final class TorrentOperationRegistry {
    private(set) var generation: UUID
    private var operations: [UUID: TorrentMutationToken] = [:]

    init(generation: UUID = UUID()) { self.generation = generation }

    func acquire(ids: Set<Int>, kind: TorrentMutationKind, generation: UUID) -> TorrentMutationToken? {
        guard generation == self.generation, !ids.isEmpty,
              operations.values.allSatisfy({ $0.torrentIDs.isDisjoint(with: ids) }) else { return nil }
        let token = TorrentMutationToken(id: UUID(), generation: generation, torrentIDs: ids, kind: kind)
        operations[token.id] = token
        return token
    }

    func release(_ token: TorrentMutationToken) {
        guard token.generation == generation else { return }
        operations.removeValue(forKey: token.id)
    }

    func isBusy(_ id: Int) -> Bool { operations.values.contains { $0.torrentIDs.contains(id) } }

    func reset(for generation: UUID) {
        self.generation = generation
        operations = [:]
    }
}
