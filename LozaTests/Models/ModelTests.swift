//
//  ModelTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 29.10.2026.
//

import Testing
import Foundation
@testable import Loza

struct ModelTests {

    // MARK: - ServerConfig Tests

    @Test func testServerConfigEncodingDecoding() throws {
        let server = ServerConfig(
            id: UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!,
            name: "Home NAS",
            scheme: .https,
            host: "nas.local",
            port: 9091,
            rpcPath: "/transmission/rpc",
            trustSelfSignedCertificates: true,
            username: "admin"
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(server)
        let decoded = try JSONDecoder().decode(ServerConfig.self, from: data)

        #expect(decoded.id == server.id)
        #expect(decoded.name == "Home NAS")
        #expect(decoded.scheme == .https)
        #expect(decoded.host == "nas.local")
        #expect(decoded.port == 9091)
        #expect(decoded.rpcPath == "/transmission/rpc")
        #expect(decoded.trustSelfSignedCertificates == true)
        #expect(decoded.username == "admin")
        #expect(decoded.url?.absoluteString == "https://nas.local:9091/transmission/rpc")
        #expect(decoded.displayAddress == "https://nas.local:9091")
    }

    // MARK: - TorrentStatus Tests

    @Test func testTorrentStatusValuesAndProperties() throws {
        #expect(TorrentStatus.stopped.rawValue == 0)
        #expect(TorrentStatus.checkWait.rawValue == 1)
        #expect(TorrentStatus.check.rawValue == 2)
        #expect(TorrentStatus.downloadWait.rawValue == 3)
        #expect(TorrentStatus.download.rawValue == 4)
        #expect(TorrentStatus.seedWait.rawValue == 5)
        #expect(TorrentStatus.seed.rawValue == 6)

        #expect(!TorrentStatus.stopped.isRunning)
        #expect(TorrentStatus.download.isRunning)
        #expect(TorrentStatus.download.isDownloading)
        #expect(TorrentStatus.seed.isSeeding)
        #expect(TorrentStatus.check.isChecking)

        #expect(TorrentStatus.stopped.systemImageName == "pause.fill")
        #expect(TorrentStatus.download.systemImageName == "arrow.down.circle.fill")
        #expect(TorrentStatus.seed.systemImageName == "arrow.up.circle.fill")
    }

    @Test func testTorrentStatusDecodingFallback() throws {
        // Known status
        let json = "4".data(using: .utf8)!
        let status = try JSONDecoder().decode(TorrentStatus.self, from: json)
        #expect(status == .download)

        // Unknown future status code should safely fallback to stopped
        let unknownJson = "99".data(using: .utf8)!
        let fallbackStatus = try JSONDecoder().decode(TorrentStatus.self, from: unknownJson)
        #expect(fallbackStatus == .stopped)
    }

    // MARK: - TorrentFile Tests

    @Test func testTorrentFileProgressAndFormatting() throws {
        let file = TorrentFile(
            id: 0,
            name: "ubuntu-24.04-desktop-amd64.iso",
            bytesCompleted: 1_000_000_000,
            length: 2_000_000_000,
            wanted: true,
            priority: 1
        )

        #expect(file.progress == 0.5)
        #expect(file.percentDoneString == "50.0%")
        #expect(file.fileExtension == "iso")
        #expect(!file.formattedLength.isEmpty)
        #expect(!file.formattedBytesCompleted.isEmpty)
    }

    // MARK: - Torrent Tests

    @Test func testTorrentDecodingFromRPCPayload() throws {
        let json = """
        {
            "id": 42,
            "name": "Ubuntu 24.04 LTS",
            "status": 4,
            "rateDownload": 1048576,
            "rateUpload": 524288,
            "percentDone": 0.654,
            "totalSize": 4294967296,
            "eta": 3665,
            "errorString": "",
            "peersConnected": 25,
            "peersSendingToUs": 10,
            "peersGettingFromUs": 5,
            "uploadedEver": 1073741824,
            "downloadedEver": 2807693312,
            "uploadRatio": 0.38,
            "files": [
                {
                    "bytesCompleted": 2807693312,
                    "length": 4294967296,
                    "name": "ubuntu.iso"
                }
            ]
        }
        """.data(using: .utf8)!

        let torrent = try JSONDecoder().decode(Torrent.self, from: json)

        #expect(torrent.id == 42)
        #expect(torrent.name == "Ubuntu 24.04 LTS")
        #expect(torrent.status == .download)
        #expect(torrent.percentDone == 0.654)
        #expect(torrent.percentDoneString == "65.4%")
        #expect(!torrent.hasError)
        #expect(!torrent.isCompleted)
        #expect(torrent.files.count == 1)
        #expect(torrent.files.first?.id == 0)
        #expect(torrent.formattedETA == "1h 1m")
        #expect(!torrent.formattedDownloadSpeed.isEmpty)
        #expect(!torrent.formattedUploadSpeed.isEmpty)
    }

    @Test func testTorrentETAFormatting() {
        #expect(Torrent.formatETA(-1) == "—")
        #expect(Torrent.formatETA(-2) == "—")
        #expect(Torrent.formatETA(0) == "0s")
        #expect(Torrent.formatETA(45) == "45s")
        #expect(Torrent.formatETA(125) == "2m 5s")
        #expect(Torrent.formatETA(3720) == "1h 2m")
        #expect(Torrent.formatETA(90000) == "1d 1h")
    }

    @Test func testTorrentSpeedAndBytesZeroNumericFormatting() {
        let zeroBytes = Torrent.formatBytes(0)
        let zeroSpeed = Torrent.formatSpeed(0)

        #expect(zeroBytes.contains("0"))
        #expect(!zeroBytes.localizedCaseInsensitiveContains("zero"))
        #expect(!zeroBytes.localizedCaseInsensitiveContains("нуль"))

        #expect(zeroSpeed.contains("0"))
        #expect(!zeroSpeed.localizedCaseInsensitiveContains("zero"))
        #expect(!zeroSpeed.localizedCaseInsensitiveContains("нуль"))
    }

    @Test func testTorrentSpeedFormattingRanges() {
        let zeroSpeed = Torrent.formatSpeed(0)
        #expect(zeroSpeed.contains("0"))
        #expect(zeroSpeed.contains("/s") || zeroSpeed.contains("/с"))

        let smallSpeed = Torrent.formatSpeed(512)
        #expect(smallSpeed.contains("512"))
        #expect(smallSpeed.contains("/s") || smallSpeed.contains("/с"))

        let oneKBSpeed = Torrent.formatSpeed(1024)
        #expect(oneKBSpeed.contains("1"))
        #expect(oneKBSpeed.contains("/s") || oneKBSpeed.contains("/с"))

        let negativeSpeed = Torrent.formatSpeed(-100)
        #expect(negativeSpeed.contains("0"))
    }

    // MARK: - Torrent Tracker & Download Directory Tests

    @Test func testTorrentTrackerAndDownloadDirDecoding() throws {
        let json = """
        {
            "id": 101,
            "name": "Beef (Season 1)",
            "downloadDir": "/downloads/Series",
            "trackers": [
                {
                    "id": 1,
                    "announce": "https://toloka.to/announce",
                    "tier": 0
                },
                {
                    "id": 2,
                    "announce": "udp://tracker.opentrackr.org:1337/announce",
                    "tier": 1
                }
            ]
        }
        """.data(using: .utf8)!

        let torrent = try JSONDecoder().decode(Torrent.self, from: json)
        #expect(torrent.id == 101)
        #expect(torrent.name == "Beef (Season 1)")
        #expect(torrent.downloadDir == "/downloads/Series")
        #expect(torrent.trackers.count == 2)
        #expect(torrent.trackers[0].announce == "https://toloka.to/announce")
        #expect(torrent.trackers[0].tier == 0)
        #expect(torrent.primaryTrackerHost == "toloka.to")
        #expect(torrent.fullDownloadPath == "/downloads/Series/Beef (Season 1)")
    }

    @Test func testTorrentPrimaryTrackerHostVariations() {
        // UDP announce
        let udpTracker = TorrentTracker(id: 1, announce: "udp://tracker.opentrackr.org:1337/announce")
        let udpTorrent = Torrent(id: 1, name: "Test", trackers: [udpTracker])
        #expect(udpTorrent.primaryTrackerHost == "tracker.opentrackr.org")

        // HTTPS announce
        let httpsTracker = TorrentTracker(id: 2, announce: "https://nyaa.si:443/announce")
        let httpsTorrent = Torrent(id: 2, name: "Test", trackers: [httpsTracker])
        #expect(httpsTorrent.primaryTrackerHost == "nyaa.si")

        // Empty trackers
        let emptyTorrent = Torrent(id: 3, name: "Test", trackers: [])
        #expect(emptyTorrent.primaryTrackerHost == nil)

        // Whitespace only announce
        let blankTracker = TorrentTracker(id: 4, announce: "   ")
        let blankTorrent = Torrent(id: 4, name: "Test", trackers: [blankTracker])
        #expect(blankTorrent.primaryTrackerHost == nil)
    }

    @Test func testTorrentFullDownloadPathFormatting() {
        // Normal path without trailing slash
        let normal = Torrent(id: 1, name: "Movie.mkv", downloadDir: "/volume1/downloads")
        #expect(normal.fullDownloadPath == "/volume1/downloads/Movie.mkv")

        // Trailing slash normalized
        let trailing = Torrent(id: 2, name: "Movie.mkv", downloadDir: "/volume1/downloads/")
        #expect(trailing.fullDownloadPath == "/volume1/downloads/Movie.mkv")

        // Nil or empty downloadDir
        let nilDir = Torrent(id: 3, name: "Movie.mkv", downloadDir: nil)
        #expect(nilDir.fullDownloadPath == nil)

        let emptyDir = Torrent(id: 4, name: "Movie.mkv", downloadDir: "   ")
        #expect(emptyDir.fullDownloadPath == nil)
    }

    @Test func testTorrentLabelsAndTrackerHostsDecoding() throws {
        let json = """
        {
            "id": 10,
            "name": "Big Buck Bunny",
            "labels": ["Animation", "OpenSource"],
            "trackers": [
                { "id": 1, "announce": "udp://tracker.openbittorrent.com:80/announce" },
                { "id": 2, "announce": "https://torrent.ubuntu.com/announce" }
            ]
        }
        """.data(using: .utf8)!

        let torrent = try JSONDecoder().decode(Torrent.self, from: json)
        #expect(torrent.labels == ["Animation", "OpenSource"])
        #expect(torrent.trackerHosts.contains("tracker.openbittorrent.com"))
        #expect(torrent.trackerHosts.contains("torrent.ubuntu.com"))
    }

    // MARK: - SessionStats Tests

    @Test func testSessionStatsDecoding() throws {
        let json = """
        {
            "downloadSpeed": 2048000,
            "uploadSpeed": 512000,
            "torrentCount": 12,
            "activeTorrentCount": 4,
            "pausedTorrentCount": 8
        }
        """.data(using: .utf8)!

        let stats = try JSONDecoder().decode(SessionStats.self, from: json)

        #expect(stats.downloadSpeed == 2048000)
        #expect(stats.uploadSpeed == 512000)
        #expect(stats.torrentCount == 12)
        #expect(stats.activeTorrentCount == 4)
        #expect(stats.pausedTorrentCount == 8)
        #expect(!stats.formattedDownloadSpeed.isEmpty)
        #expect(!stats.formattedUploadSpeed.isEmpty)
        #expect(stats.formattedSpeedSummary.contains("↓"))
        #expect(stats.formattedSpeedSummary.contains("↑"))
    }

    // MARK: - TorrentAddArguments Tests

    @Test func testTorrentAddArgumentsWithLabelsEncoding() throws {
        let args = TorrentAddArguments(
            filename: "magnet:?xt=urn:btih:test",
            labels: ["linux", "distro"]
        )
        let encoder = JSONEncoder()
        let data = try encoder.encode(args)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(json?["filename"] as? String == "magnet:?xt=urn:btih:test")
        #expect(json?["labels"] as? [String] == ["linux", "distro"])
    }

    @Test func testTorrentAddArgumentsNilLabelsEncoding() throws {
        let args = TorrentAddArguments(filename: "magnet:?xt=urn:btih:test", labels: nil)
        let encoder = JSONEncoder()
        let data = try encoder.encode(args)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(json?["labels"] == nil)
    }

    // MARK: - TorrentSetArguments Tests

    @Test func testTorrentSetArgumentsEncoding() throws {
        let args = TorrentSetArguments(ids: [42, 43], labels: ["media", "series"])
        let encoder = JSONEncoder()
        let data = try encoder.encode(args)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(json?["ids"] as? [Int] == [42, 43])
        #expect(json?["labels"] as? [String] == ["media", "series"])
    }

    @Test func testTorrentSetArgumentsNilLabelsEncoding() throws {
        let args = TorrentSetArguments(ids: [42])
        let encoder = JSONEncoder()
        let data = try encoder.encode(args)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        #expect(json?["ids"] as? [Int] == [42])
        #expect(json?["labels"] == nil)
    }

    // MARK: - TorrentNameValidator Tests

    @Test func testTorrentNameValidatorBaseNameExtraction() {
        #expect(TorrentNameValidator.baseName(forFilePath: "MyAlbum/CD 1/01.flac") == "01.flac")
        #expect(TorrentNameValidator.baseName(forFilePath: "ubuntu.iso") == "ubuntu.iso")
        #expect(TorrentNameValidator.baseName(forFilePath: "Folder/Sub/") == "Sub")
    }

    @Test func testTorrentNameValidatorRules() {
        #expect(TorrentNameValidator.validate(newName: "  new.iso  ", currentBaseName: "old.iso") == .valid("new.iso"))
        #expect(TorrentNameValidator.validate(newName: "  old.iso ", currentBaseName: "old.iso") == .unchanged)

        for badName in ["", "   ", "\n\t", ".", "..", "sub/file.iso", "/leading.iso"] {
            if case .invalid = TorrentNameValidator.validate(newName: badName, currentBaseName: "old.iso") {
                // expected
            } else {
                Issue.record("Expected invalid result for '\(badName)'")
            }
            #expect(!TorrentNameValidator.canSubmit(input: badName, currentBaseName: "old.iso"))
        }

        #expect(!TorrentNameValidator.canSubmit(input: " old.iso ", currentBaseName: "old.iso"))
        #expect(TorrentNameValidator.canSubmit(input: " new.iso ", currentBaseName: "old.iso"))
    }

    @Test func testTorrentCommentDecodingAndRoundTrip() throws {
        let withCommentJSON = """
        {
            "id": 10,
            "name": "Sample",
            "comment": "https://toloka.to/p2138405"
        }
        """.data(using: .utf8)!
        let decodedWithComment = try JSONDecoder().decode(Torrent.self, from: withCommentJSON)
        #expect(decodedWithComment.comment == "https://toloka.to/p2138405")

        let roundTrippedData = try JSONEncoder().encode(decodedWithComment)
        let roundTripped = try JSONDecoder().decode(Torrent.self, from: roundTrippedData)
        #expect(roundTripped.comment == "https://toloka.to/p2138405")

        let missingCommentJSON = """
        {
            "id": 11,
            "name": "Missing"
        }
        """.data(using: .utf8)!
        let decodedMissing = try JSONDecoder().decode(Torrent.self, from: missingCommentJSON)
        #expect(decodedMissing.comment == "")

        let nullCommentJSON = """
        {
            "id": 12,
            "name": "Null",
            "comment": null
        }
        """.data(using: .utf8)!
        let decodedNull = try JSONDecoder().decode(Torrent.self, from: nullCommentJSON)
        #expect(decodedNull.comment == "")
    }

    @Test func testTorrentCommentURLDetection() {
        let directURL = Torrent(id: 1, name: "A", comment: "https://toloka.to/p2138405")
        #expect(directURL.trimmedComment == "https://toloka.to/p2138405")
        #expect(directURL.commentURL?.absoluteString == "https://toloka.to/p2138405")

        let paddedURL = Torrent(id: 2, name: "B", comment: "  https://ubuntu.com/download/desktop \n")
        #expect(paddedURL.trimmedComment == "https://ubuntu.com/download/desktop")
        #expect(paddedURL.commentURL?.absoluteString == "https://ubuntu.com/download/desktop")

        let embeddedURL = Torrent(id: 3, name: "C", comment: "Release: http://example.org/t/42 — enjoy")
        #expect(embeddedURL.trimmedComment == "Release: http://example.org/t/42 — enjoy")
        #expect(embeddedURL.commentURL?.absoluteString == "http://example.org/t/42")

        let plainText = Torrent(id: 4, name: "D", comment: "Created by mktorrent 1.1")
        #expect(plainText.trimmedComment == "Created by mktorrent 1.1")
        #expect(plainText.commentURL == nil)

        let filenameText = Torrent(id: 5, name: "E", comment: "ubuntu-24.04.iso")
        #expect(filenameText.trimmedComment == "ubuntu-24.04.iso")
        #expect(filenameText.commentURL == nil)

        let nonHTTPSchemes = [
            Torrent(id: 6, name: "F", comment: "ftp://files.example.com/a.iso"),
            Torrent(id: 7, name: "G", comment: "mailto:user@example.com"),
            Torrent(id: 8, name: "H", comment: "file:///tmp/a")
        ]
        for torrent in nonHTTPSchemes {
            #expect(torrent.trimmedComment != nil)
            #expect(torrent.commentURL == nil)
        }

        let empty = Torrent(id: 9, name: "I", comment: "")
        #expect(empty.trimmedComment == nil)
        #expect(empty.commentURL == nil)

        let whitespaceOnly = Torrent(id: 10, name: "J", comment: "   \n\t")
        #expect(whitespaceOnly.trimmedComment == nil)
        #expect(whitespaceOnly.commentURL == nil)
    }

    @Test func testTorrentCommentURLRequiresExplicitHTTPScheme() {
        for text in ["README.md", "archive.zip", "clip.mov", "install.sh", "script.py", "episode.tv", "site.io", "main.ai", "README.com"] {
            let torrent = Torrent(id: 20, name: "K", comment: text)
            #expect(torrent.trimmedComment == text)
            #expect(torrent.commentURL == nil, "Text '\(text)' without explicit scheme should not become a synthesized URL")
        }

        let bareDomainBeforeRealURL = Torrent(
            id: 21,
            name: "L",
            comment: "See site.io — https://toloka.to/p2138405"
        )
        #expect(bareDomainBeforeRealURL.commentURL?.absoluteString == "https://toloka.to/p2138405")
    }
}
