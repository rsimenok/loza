import SwiftUI
import UIKit

/// Keeps a native alert's count and actions synchronized while its target set shrinks.
@MainActor
struct TorrentFolderDeletionAlertPresenter: UIViewControllerRepresentable {
    let deletion: PendingFolderDeletion?
    let isBusy: Bool
    let onConfirm: (UUID, Bool) -> Void
    let onCancel: (UUID) -> Void

    func makeUIViewController(context: Context) -> TorrentFolderDeletionAlertController {
        TorrentFolderDeletionAlertController()
    }

    func updateUIViewController(_ controller: TorrentFolderDeletionAlertController, context: Context) {
        controller.update(deletion: deletion, isBusy: isBusy, onConfirm: onConfirm, onCancel: onCancel)
    }

    static func dismantleUIViewController(_ controller: TorrentFolderDeletionAlertController, coordinator: Void) {
        controller.tearDown()
    }
}

@MainActor
final class TorrentFolderDeletionAlertController: UIViewController {
    private(set) var nativeAlert: UIAlertController?
    private var deletion: PendingFolderDeletion?
    private var isBusy = false
    private var onConfirm: (UUID, Bool) -> Void = { _, _ in }
    private var onCancel: (UUID) -> Void = { _ in }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentIfPossible()
    }

    func update(deletion: PendingFolderDeletion?, isBusy: Bool, onConfirm: @escaping (UUID, Bool) -> Void, onCancel: @escaping (UUID) -> Void) {
        let previousID = self.deletion?.id
        self.deletion = deletion
        self.isBusy = isBusy
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        if previousID != deletion?.id {
            let previousAlert = nativeAlert
            nativeAlert = deletion.map(makeAlert)
            if let previousAlert, previousAlert.presentingViewController != nil {
                previousAlert.dismiss(animated: false) { [weak self] in self?.presentIfPossible() }
            }
        }
        if let deletion, let alert = nativeAlert {
            var message = String(localized: "\(deletion.remainingIDs.count) torrents in \(deletion.folderTitle), including subfolders.")
            if deletion.selection != TorrentFilterSelection() {
                message += "\n\n" + String(localized: "Only torrents matching the selected filters will be deleted.")
            }
            alert.message = message
            for action in alert.actions where action.style == .destructive {
                action.isEnabled = !isBusy && !deletion.remainingIDs.isEmpty
            }
        }
        presentIfPossible()
    }

    private func makeAlert(for deletion: PendingFolderDeletion) -> UIAlertController {
        let alert = UIAlertController(title: String(localized: "Delete Torrents in Folder?"), message: nil, preferredStyle: .alert)
        let id = deletion.id
        alert.addAction(UIAlertAction(title: String(localized: "Delete Torrents Only"), style: .destructive) { [weak self] _ in
            self?.confirm(id: id, deleteLocalData: false)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Delete Torrents and Data"), style: .destructive) { [weak self] _ in
            self?.confirm(id: id, deleteLocalData: true)
        })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { [weak self] _ in
            guard let self, self.deletion?.id == id else { return }
            self.onCancel(id)
        })
        alert.view.accessibilityIdentifier = "folderDeleteAlert"
        return alert
    }

    private func confirm(id: UUID, deleteLocalData: Bool) {
        guard let deletion, deletion.id == id, !isBusy, !deletion.remainingIDs.isEmpty else { return }
        onConfirm(id, deleteLocalData)
    }

    private func presentIfPossible() {
        guard viewIfLoaded?.window != nil, !isBeingDismissed, presentedViewController == nil,
              let alert = nativeAlert, alert.presentingViewController == nil else { return }
        present(alert, animated: true)
    }

    func tearDown() {
        let id = deletion?.id
        let cancel = onCancel
        deletion = nil
        nativeAlert?.dismiss(animated: false)
        nativeAlert = nil
        if let id { Task { cancel(id) } }
    }
}
