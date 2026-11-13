//
//  TorrentNameValidator.swift
//  Loza
//
//  Created by Roman Simenok on 13.11.2026.
//

import Foundation

/// Validation outcome for renaming a torrent or file via `torrent-rename-path`.
nonisolated enum TorrentRenameValidationResult: Equatable, Sendable {
    case valid(String)
    case unchanged
    case invalid(String)
}

/// Validates and extracts base names for Transmission `torrent-rename-path` operations.
nonisolated enum TorrentNameValidator: Sendable {
    /// Returns the editable leaf filename/folder segment for a relative file path.
    static func baseName(forFilePath path: String) -> String {
        (path as NSString).lastPathComponent
    }

    /// Validates a user-entered rename string against the current base name.
    static func validate(newName: String, currentBaseName: String) -> TorrentRenameValidationResult {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentTrimmed = currentBaseName.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty || trimmed == "." || trimmed == ".." || trimmed.contains("/") {
            return .invalid(String(localized: "Name cannot be empty or contain '/'."))
        }

        if trimmed == currentTrimmed {
            return .unchanged
        }

        return .valid(trimmed)
    }

    /// Returns true only when the input produces a valid, changed name ready for submission.
    static func canSubmit(input: String, currentBaseName: String) -> Bool {
        if case .valid = validate(newName: input, currentBaseName: currentBaseName) {
            return true
        }
        return false
    }
}
