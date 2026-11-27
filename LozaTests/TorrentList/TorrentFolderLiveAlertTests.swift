import XCTest
import UIKit
@testable import Loza

@MainActor
final class TorrentFolderLiveAlertTests: XCTestCase {
    func testPresentedNativeAlertUpdatesCountAndEnabledActionsInPlace() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        let controller = TorrentFolderDeletionAlertController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.loadViewIfNeeded()
        defer {
            controller.dismiss(animated: false)
            window.isHidden = true
            previous?.makeKeyAndVisible()
        }
        var pending = PendingFolderDeletion(
            id: UUID(), folderID: .directory("/downloads"), folderTitle: "/downloads", generation: UUID(),
            selection: .init(), originalIDs: [1,2,3,4,5,6], remainingIDs: [1,2,3,4,5,6]
        )
        controller.update(deletion: pending, isBusy: false, onConfirm: { _,_ in }, onCancel: { _ in })
        let alert = try XCTUnwrap(controller.nativeAlert)
        XCTAssertTrue(controller.presentedViewController === alert)
        XCTAssertTrue(alert.message?.hasPrefix("6 ") == true)
        pending.remainingIDs = [1]
        controller.update(deletion: pending, isBusy: false, onConfirm: { _,_ in }, onCancel: { _ in })
        XCTAssertTrue(controller.nativeAlert === alert, "Updating targets must not leave a frozen SwiftUI alert on screen")
        XCTAssertTrue(alert.message?.hasPrefix("1 ") == true)
        XCTAssertTrue(alert.actions.filter { $0.style == .destructive }.allSatisfy(\.isEnabled))
        controller.update(deletion: pending, isBusy: true, onConfirm: { _,_ in }, onCancel: { _ in })
        XCTAssertTrue(alert.actions.filter { $0.style == .destructive }.allSatisfy { !$0.isEnabled })
        pending.remainingIDs = []
        controller.update(deletion: pending, isBusy: false, onConfirm: { _,_ in }, onCancel: { _ in })
        XCTAssertTrue(alert.message?.hasPrefix("0 ") == true)
        XCTAssertTrue(alert.actions.filter { $0.style == .destructive }.allSatisfy { !$0.isEnabled })
        XCTAssertTrue(alert.actions.first { $0.style == .cancel }?.isEnabled == true)
        controller.update(deletion: nil, isBusy: false, onConfirm: { _,_ in }, onCancel: { _ in })
        XCTAssertNil(controller.nativeAlert)
    }
}
