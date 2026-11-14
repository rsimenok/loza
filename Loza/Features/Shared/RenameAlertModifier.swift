//
//  RenameAlertModifier.swift
//  Loza
//
//  Created by Roman Simenok on 13.11.2026.
//

import SwiftUI

/// Identifies whether a rename prompt targets the torrent itself or an individual file inside it.
enum RenameTargetKind: Equatable, Sendable {
    case torrent
    case file
}

/// Target metadata driving the shared rename confirmation alert.
struct RenamePromptTarget: Identifiable, Equatable, Sendable {
    let id: String
    let kind: RenameTargetKind
    let torrentId: Int
    let path: String
    let currentBaseName: String

    init(kind: RenameTargetKind, torrentId: Int, path: String, currentBaseName: String) {
        self.id = "\(kind == .torrent ? "torrent" : "file")-\(torrentId)-\(path)"
        self.kind = kind
        self.torrentId = torrentId
        self.path = path
        self.currentBaseName = currentBaseName
    }
}

/// Shared native alert with validation for renaming a torrent or file.
private struct RenameAlertModifier: ViewModifier {
    @Binding var target: RenamePromptTarget?
    let onConfirm: (RenamePromptTarget, String) -> Void

    @State private var draftName: String = ""

    private var alertTitle: LocalizedStringKey {
        target?.kind == .file ? "Rename File" : "Rename Torrent"
    }

    func body(content: Content) -> some View {
        content
            .alert(
                alertTitle,
                isPresented: Binding(
                    get: { target != nil },
                    set: { isPresented in
                        if !isPresented {
                            target = nil
                        }
                    }
                ),
                presenting: target
            ) { activeTarget in
                TextField("New Name", text: $draftName)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)

                Button("Cancel", role: .cancel) {
                    target = nil
                }

                Button("Rename") {
                    let submittedName = draftName
                    target = nil
                    onConfirm(activeTarget, submittedName)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    !TorrentNameValidator.canSubmit(
                        input: draftName,
                        currentBaseName: activeTarget.currentBaseName
                    )
                )
            } message: { activeTarget in
                Text("Enter a new name for \"\(activeTarget.currentBaseName)\".")
            }
            .onChange(of: target) { _, newTarget in
                if let newTarget {
                    draftName = newTarget.currentBaseName
                }
            }
    }
}

extension View {
    /// Presents a shared rename alert bound to `target` and invokes `onConfirm` on valid submission.
    func renameAlert(
        target: Binding<RenamePromptTarget?>,
        onConfirm: @escaping (RenamePromptTarget, String) -> Void
    ) -> some View {
        modifier(RenameAlertModifier(target: target, onConfirm: onConfirm))
    }
}
