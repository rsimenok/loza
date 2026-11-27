import Foundation
@testable import Loza

@MainActor
final class RecordingTransmissionClient: TransmissionClientProtocol {
    nonisolated enum MutationCall: Equatable, Sendable {
        case start([Int]), stop([Int]), remove([Int], Bool), rename(Int, String, String), labels([Int], [String])
    }
    private let backing: MockTransmissionClient
    private var calls: [MutationCall] = []
    private var holdMutation = false
    private var holdFetch = false
    private var mutationGate: CheckedContinuation<Void, Never>?
    private var fetchGate: CheckedContinuation<Void, Never>?
    private var mutationWaiters: [CheckedContinuation<Void, Never>] = []
    private var fetchWaiters: [CheckedContinuation<Void, Never>] = []
    private var nextError: TransmissionError?

    init(initialTorrents: [Torrent]) {
        backing = MockTransmissionClient(initialTorrents: initialTorrents, simulatedDelayNanoseconds: 0)
    }
    func recordedCalls() async -> [MutationCall] { calls }
    func setTorrents(_ torrents: [Torrent]) async { backing.setTorrents(torrents) }
    func holdNextMutation() async { holdMutation = true }
    func holdNextFetch() async { holdFetch = true }
    func failNextMutation(with error: TransmissionError) async { nextError = error }
    func waitUntilMutationHeld() async {
        if mutationGate != nil { return }
        await withCheckedContinuation { mutationWaiters.append($0) }
    }
    func waitUntilFetchHeld() async {
        if fetchGate != nil { return }
        await withCheckedContinuation { fetchWaiters.append($0) }
    }
    func releaseMutation() async { mutationGate?.resume(); mutationGate = nil }
    func releaseFetch() async { fetchGate?.resume(); fetchGate = nil }
    private func record(_ call: MutationCall) async throws {
        calls.append(call)
        let error = nextError
        nextError = nil
        if holdMutation {
            holdMutation = false
            await withCheckedContinuation { continuation in
                mutationGate = continuation
                mutationWaiters.forEach { $0.resume() }
                mutationWaiters = []
            }
        }
        if let error { throw error }
    }
    func testConnection(config: ServerConfig, password: String?) async throws -> SessionStats {
        try await backing.testConnection(config: config, password: password)
    }
    func fetchTorrents() async throws -> [Torrent] {
        let snapshot = try await backing.fetchTorrents()
        if holdFetch {
            holdFetch = false
            await withCheckedContinuation { continuation in
                fetchGate = continuation
                fetchWaiters.forEach { $0.resume() }
                fetchWaiters = []
            }
        }
        return snapshot
    }
    func fetchSessionStats() async throws -> SessionStats { try await backing.fetchSessionStats() }
    func startTorrents(ids: [Int]) async throws {
        try await record(.start(ids.sorted()))
        try await backing.startTorrents(ids: ids)
    }
    func stopTorrents(ids: [Int]) async throws {
        try await record(.stop(ids.sorted()))
        try await backing.stopTorrents(ids: ids)
    }
    func removeTorrents(ids: [Int], deleteLocalData: Bool) async throws {
        try await record(.remove(ids.sorted(), deleteLocalData))
        try await backing.removeTorrents(ids: ids, deleteLocalData: deleteLocalData)
    }
    func addTorrent(magnetOrUrl: String?, base64Metainfo: String?, downloadDir: String?, paused: Bool?, labels: [String]?) async throws {
        try await backing.addTorrent(magnetOrUrl: magnetOrUrl, base64Metainfo: base64Metainfo, downloadDir: downloadDir, paused: paused, labels: labels)
    }
    func setTorrentLabels(ids: [Int], labels: [String]) async throws {
        try await record(.labels(ids.sorted(), labels))
        try await backing.setTorrentLabels(ids: ids, labels: labels)
    }
    func renamePath(torrentId: Int, path: String, name: String) async throws {
        try await record(.rename(torrentId, path, name))
        try await backing.renamePath(torrentId: torrentId, path: path, name: name)
    }
}
