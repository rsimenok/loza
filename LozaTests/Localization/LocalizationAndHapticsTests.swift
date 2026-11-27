//
//  LocalizationAndHapticsTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 29.10.2026.
//

import Testing
import Foundation
import UIKit
@testable import Loza

struct LocalizationAndHapticsTests {

    private let expectedLanguages: Set<String> = ["en", "uk", "de", "fr", "es", "pl"]

    // MARK: - String Catalog Integrity Tests

    @Test func testFolderStringsHaveSixTranslationsAndPluralForms() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Loza/Resources/Localization/Localizable.xcstrings")
        let catalog = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let plain = ["Group by Folders", "No Folder", "Current Folder", "Change Filters", "Pause All", "Resume All",
                     "Delete Torrents in Folder?", "Delete Torrents Only", "Delete Torrents and Data",
                     "No torrents in this folder match the selected filters.", "Only torrents matching the selected filters will be deleted."]
        let plurals = ["Pause Matches (%lld)", "Resume Matches (%lld)", "%lld torrents in %@, including subfolders."]
        for key in plain + plurals {
            let entry = try #require(strings[key], "Missing folder localization: \(key)")
            let languages = try #require(entry["localizations"] as? [String: [String: Any]])
            #expect(languages["ru"] == nil)
            for language in expectedLanguages {
                let localization = try #require(languages[language], "Missing \(language) for \(key)")
                if plurals.contains(key) {
                    let variations = try #require(localization["variations"] as? [String: Any])
                    let forms = try #require(variations["plural"] as? [String: [String: Any]])
                    let required = ["uk", "pl"].contains(language) ? ["one", "few", "many", "other"] : ["one", "other"]
                    for form in required {
                        let unit = try #require(forms[form]?["stringUnit"] as? [String: String])
                        #expect(!(unit["value"] ?? "").isEmpty)
                    }
                } else {
                    let unit = try #require(localization["stringUnit"] as? [String: String])
                    #expect(!(unit["value"] ?? "").isEmpty)
                }
            }
        }
    }

    @Test func testCompiledFolderDeletionPluralization() throws {
        let appBundle = Bundle(for: KeychainService.self)
        let expected: [String: [String]] = [
            "en": ["1 torrent in /Linux, including subfolders.", "2 torrents in /Linux, including subfolders.", "5 torrents in /Linux, including subfolders."],
            "uk": ["1 торент у /Linux, включно з підпапками.", "2 торенти у /Linux, включно з підпапками.", "5 торентів у /Linux, включно з підпапками."],
            "de": ["1 Torrent in /Linux, einschließlich Unterordnern.", "2 Torrents in /Linux, einschließlich Unterordnern.", "5 Torrents in /Linux, einschließlich Unterordnern."],
            "fr": ["1 torrent dans /Linux, sous-dossiers inclus.", "2 torrents dans /Linux, sous-dossiers inclus.", "5 torrents dans /Linux, sous-dossiers inclus."],
            "es": ["1 torrent en /Linux, incluidas las subcarpetas.", "2 torrents en /Linux, incluidas las subcarpetas.", "5 torrents en /Linux, incluidas las subcarpetas."],
            "pl": ["1 torrent w /Linux, w tym w podfolderach.", "2 torrenty w /Linux, w tym w podfolderach.", "5 torrentów w /Linux, w tym w podfolderach."]
        ]
        for language in expectedLanguages {
            let path = try #require(appBundle.path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            for (index, count) in [1,2,5].enumerated() {
                let folder = "/Linux"
                let text = String(localized: "\(count) torrents in \(folder), including subfolders.", bundle: bundle, locale: Locale(identifier: language))
                #expect(text == expected[language]?[index])
            }
        }
    }

    @Test func testLocalizableCatalogIntegrity() throws {
        // Locate Localizable.xcstrings file in workspace
        let bundle = Bundle(for: KeychainService.self)
        let possibleUrls = [
            Bundle.main.url(forResource: "Localizable", withExtension: "xcstrings"),
            bundle.url(forResource: "Localizable", withExtension: "xcstrings"),
            URL(fileURLWithPath: #file)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Loza/Resources/Localization/Localizable.xcstrings")
        ].compactMap { $0 }

        guard let catalogUrl = possibleUrls.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            Issue.record("Localizable.xcstrings file not found")
            return
        }

        let data = try Data(contentsOf: catalogUrl)
        let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(jsonObject != nil)

        let version = jsonObject?["version"] as? String
        #expect(version == "1.0" || version == "1.1")

        let sourceLanguage = jsonObject?["sourceLanguage"] as? String
        #expect(sourceLanguage == "en")

        guard let strings = jsonObject?["strings"] as? [String: [String: Any]] else {
            Issue.record("No 'strings' dictionary found in Localizable.xcstrings")
            return
        }

        #expect(!strings.isEmpty)

        // Essential keys that must be present
        let requiredKeys = [
            "Torrents", "Details", "Servers", "Add Torrent", "Settings",
            "All", "Downloading", "Seeding", "Paused", "Errors",
            "Stopped", "Queued for Check", "Checking", "Queued for Download", "Queued for Seeding", "Queued", "Error",
            "Start", "Pause", "Delete", "Save", "Cancel", "Close", "Test Connection", "Paste from Clipboard", "Choose .torrent File",
            "Delete Torrent?", "Delete Torrent Only", "Delete Torrent and Data",
            "Server", "Security", "Authentication", "Diagnostics", "Trust Self-Signed Certificates",
            "No Servers", "No Server Selected", "No Torrents", "Search Torrents...",
            "No Torrent Selected", "Select a torrent from the sidebar to view details, files, and connected peers.",
            "Invalid server URL.", "Authentication failed (401 Unauthorized).", "Cannot reach server: %@",
            "%@/s", "%lld B/s",
            "About", "Free and open-source utility for remote management of your Transmission daemon.",
            "Project", "Source Code on GitHub", "Third-Party Software", "Version %@ (%@)",
            "Support Loza", "Tip Jar", "Supporter", "Restore Purchases", "Loza Supporter Club", "Monthly Supporter", "One-Time Tips", "Thank You!",
            "Show Password", "Hide Password",
            "Tracker", "Location", "Download Location", "Default (Server Settings)",
            "Reset Filters", "Folders", "Tags", "Trackers", "Filters", "No Torrents Found", "No torrents match the selected filters.",
            "Add tag...", "Suggested Tags",
            "Rename", "Rename Torrent", "Rename File", "New Name", "Enter a new name for \"%@\".", "Name cannot be empty or contain '/'.",
            "Comment", "Copy Comment"
        ]

        for key in requiredKeys {
            let entry = strings[key]
            #expect(entry != nil, "Missing required key: \(key)")

            if let localizations = entry?["localizations"] as? [String: [String: Any]] {
                for lang in expectedLanguages {
                    let langEntry = localizations[lang]
                    #expect(langEntry != nil, "Missing translation for '\(lang)' in key: \(key)")
                    let stringUnit = langEntry?["stringUnit"] as? [String: Any]
                    let value = stringUnit?["value"] as? String
                    #expect(value != nil && !value!.isEmpty, "Empty translation for '\(lang)' in key: \(key)")
                }

                // Explicitly verify Russian is NOT present
                #expect(localizations["ru"] == nil, "Russian language must be strictly excluded! Found in key: \(key)")
            }
        }
    }

    @Test func testSpeedFormattingUkrainianLocalization() throws {
        let bundle = Bundle(for: KeychainService.self)
        let possibleUrls = [
            Bundle.main.url(forResource: "Localizable", withExtension: "xcstrings"),
            bundle.url(forResource: "Localizable", withExtension: "xcstrings"),
            URL(fileURLWithPath: #file)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Loza/Resources/Localization/Localizable.xcstrings")
        ].compactMap { $0 }

        guard let catalogUrl = possibleUrls.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            Issue.record("Localizable.xcstrings file not found")
            return
        }

        let data = try Data(contentsOf: catalogUrl)
        let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let strings = jsonObject?["strings"] as? [String: [String: Any]] else {
            Issue.record("No 'strings' dictionary found")
            return
        }

        guard let speedEntry = strings["%@/s"],
              let localizations = speedEntry["localizations"] as? [String: [String: Any]],
              let ukEntry = localizations["uk"],
              let stringUnit = ukEntry["stringUnit"] as? [String: Any],
              let ukValue = stringUnit["value"] as? String else {
            Issue.record("Missing '%@/s' Ukrainian localization")
            return
        }

        // In Ukrainian, second is abbreviated as 'с' (Cyrillic \u{0441}), NOT Latin 's' (\u{0073})
        #expect(ukValue == "%@/с")
        #expect(ukValue.contains("\u{0441}"))
        #expect(!ukValue.contains("s"))

        // Test %lld B/s entry for Ukrainian and French localizations
        guard let byteSpeedEntry = strings["%lld B/s"],
              let byteLocalizations = byteSpeedEntry["localizations"] as? [String: [String: Any]],
              let ukByteEntry = byteLocalizations["uk"],
              let ukByteUnit = ukByteEntry["stringUnit"] as? [String: Any],
              let ukByteValue = ukByteUnit["value"] as? String else {
            Issue.record("Missing '%lld B/s' Ukrainian localization")
            return
        }

        #expect(ukByteValue == "%lld Б/с")
        #expect(ukByteValue.contains("\u{0411}")) // Cyrillic capital 'Б'
        #expect(ukByteValue.contains("\u{0441}")) // Cyrillic small 'с'
        #expect(!ukByteValue.contains("B"))
        #expect(!ukByteValue.contains("s"))

        // Test French localization: octets per second ("o/s")
        guard let frByteEntry = byteLocalizations["fr"],
              let frByteUnit = frByteEntry["stringUnit"] as? [String: Any],
              let frByteValue = frByteUnit["value"] as? String else {
            Issue.record("Missing '%lld B/s' French localization")
            return
        }
        #expect(frByteValue == "%lld o/s")
    }

    @Test func testInfoPlistCatalogIntegrity() throws {
        let bundle = Bundle(for: KeychainService.self)
        let possibleUrls = [
            Bundle.main.url(forResource: "InfoPlist", withExtension: "xcstrings"),
            bundle.url(forResource: "InfoPlist", withExtension: "xcstrings"),
            URL(fileURLWithPath: #file)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Loza/Resources/Localization/InfoPlist.xcstrings")
        ].compactMap { $0 }

        guard let catalogUrl = possibleUrls.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            Issue.record("InfoPlist.xcstrings file not found")
            return
        }

        let data = try Data(contentsOf: catalogUrl)
        let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(jsonObject != nil)

        let version = jsonObject?["version"] as? String
        #expect(version == "1.0" || version == "1.1")

        let sourceLanguage = jsonObject?["sourceLanguage"] as? String
        #expect(sourceLanguage == "en")

        guard let strings = jsonObject?["strings"] as? [String: [String: Any]] else {
            Issue.record("No 'strings' dictionary in InfoPlist.xcstrings")
            return
        }

        let localNetworkEntry = strings["NSLocalNetworkUsageDescription"]
        #expect(localNetworkEntry != nil)

        if let localizations = localNetworkEntry?["localizations"] as? [String: [String: Any]] {
            for lang in expectedLanguages {
                let langEntry = localizations[lang]
                #expect(langEntry != nil, "Missing '\(lang)' in NSLocalNetworkUsageDescription")
                let stringUnit = langEntry?["stringUnit"] as? [String: Any]
                let value = stringUnit?["value"] as? String
                #expect(value != nil && !value!.isEmpty, "Empty '\(lang)' in NSLocalNetworkUsageDescription")
            }

            #expect(localizations["ru"] == nil, "Russian language must be strictly excluded from InfoPlist!")
        }
    }

    // MARK: - Models & Error Localization Tests

    @Test func testTorrentStatusLocalization() {
        for status in TorrentStatus.allCases {
            #expect(!status.displayTitle.isEmpty)
            #expect(!status.localizedName.isEmpty)
        }
    }

    @Test func testTorrentFilterLocalization() {
        for filter in TorrentFilter.allCases {
            #expect(!filter.title.isEmpty)
        }
    }

    @Test func testTransmissionErrorDescriptions() {
        let dummyError = NSError(domain: "test", code: -1, userInfo: [NSLocalizedDescriptionKey: "Network timeout"])
        let errors: [TransmissionError] = [
            .invalidURL,
            .unauthorized,
            .serverUnreachable(underlying: dummyError),
            .sslCertificateUntrusted,
            .rpcError(message: "Torrent duplicate"),
            .noActiveServer,
            .decodingFailed(underlying: dummyError)
        ]

        for error in errors {
            let desc = error.errorDescription
            let suggestion = error.recoverySuggestion

            #expect(desc != nil && !desc!.isEmpty)
            #expect(suggestion != nil && !suggestion!.isEmpty)
        }
    }

    // MARK: - HapticManager Tests

    @Test @MainActor func testHapticManagerExecution() {
        let haptics = HapticManager.shared

        // Verify key action feedback methods execute without throwing/crashing
        haptics.torrentStateToggled()
        haptics.torrentDeleted()
        haptics.torrentAdded()
        haptics.torrentRenamed()
        haptics.filterSelected()
        haptics.connectionTestSucceeded()
        haptics.connectionTestFailed()
        haptics.purchaseSuccess()

        // Verify core generator wrappers
        haptics.impact(.medium)
        haptics.impact(.light)
        haptics.impact(.heavy)
        haptics.notification(.success)
        haptics.notification(.warning)
        haptics.notification(.error)
        haptics.selection()
    }
}
