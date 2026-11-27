import XCTest
import UIKit

@MainActor
final class TorrentFolderNavigationUITests: XCTestCase {
    private let linuxID = "folder:/volume1/Downloads/Linux"

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launchFolderApp(largeType: Bool = false, singleRoot: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting-mock", "--uitesting-folders", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if singleRoot { app.launchArguments.append("--uitesting-single-folder-root") }
        if largeType {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue]
        }
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["filterButton"].waitForExistence(timeout: 5))
        app.descendants(matching: .any)["filterButton"].tap()
        let toggle = app.switches["groupByFoldersToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        toggle.tap()
        XCTAssertTrue(toggle.exists, "Grouping toggle must keep the existing popover open")
        app.otherElements["PopoverDismissRegion"].tap()
        if singleRoot {
            XCTAssertTrue(app.staticTexts["Arch Linux"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons[linuxID].exists)
        } else {
            XCTAssertTrue(app.buttons[linuxID].waitForExistence(timeout: 5))
        }
        return app
    }

    func testSingleRootOpensContentsAndReturnsWithoutExtraFolderLevel() {
        let app = launchFolderApp(singleRoot: true)
        let root = app.descendants(matching: .any)["folderBreadcrumbRoot"]
        XCTAssertTrue(root.label.contains("volume1/Downloads/Linux"))
        XCTAssertFalse(app.staticTexts["Folders"].exists)
        app.buttons["folder:/volume1/Downloads/Linux/Ubuntu"].tap()
        XCTAssertTrue(app.staticTexts["Ubuntu Desktop"].waitForExistence(timeout: 3))
        XCTAssertTrue(root.isEnabled)
        root.tap()
        XCTAssertTrue(app.staticTexts["Arch Linux"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons[linuxID].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Automatically selected single folder root"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testFolderToggleKeepsPopoverAndNativeSearch() {
        let app = launchFolderApp()
        app.buttons[linuxID].tap()
        XCTAssertTrue(app.buttons["folderBreadcrumbRoot"].waitForExistence(timeout: 3))
        let row = app.buttons["folder:/volume1/Downloads/Linux/Ubuntu"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        if !app.searchFields.firstMatch.exists { row.swipeDown() }
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 3))
        app.buttons["folderBreadcrumbRoot"].tap()
        XCTAssertTrue(app.buttons[linuxID].waitForExistence(timeout: 3))
    }

    func testFolderHeaderOmitsGenericTitleAndFitsItsContents() {
        let app = launchFolderApp()
        let header = app.descendants(matching: .any)["folderBreadcrumbs"]
        XCTAssertTrue(header.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Folders"].exists)
        XCTAssertLessThanOrEqual(header.frame.height, 40, "The section header includes 6 points of padding above and below its text line")
    }

    func testFolderNavigationAndFilteredEmptyState() {
        let app = launchFolderApp()
        app.buttons[linuxID].tap()
        app.buttons["folder:/volume1/Downloads/Linux/Ubuntu"].tap()
        XCTAssertTrue(app.staticTexts["Ubuntu Desktop"].waitForExistence(timeout: 3))
        app.descendants(matching: .any)["filterButton"].tap()
        let office = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Office (")).firstMatch
        if !office.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(office.waitForExistence(timeout: 3))
        office.tap()
        app.otherElements["PopoverDismissRegion"].tap()
        XCTAssertTrue(app.buttons["changeFiltersButton"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["folderBreadcrumbRoot"].exists)
        app.buttons["changeFiltersButton"].tap()
        app.buttons["Reset Filters"].tap()
        XCTAssertTrue(app.staticTexts["Ubuntu Desktop"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons[linuxID].exists, "Reset must preserve the open Ubuntu folder")
    }

    func testFolderSwipeAlertCancelDoesNotRemoveRow() {
        let app = launchFolderApp()
        let row = app.buttons[linuxID]
        row.swipeLeft()
        app.buttons["Delete"].tap()
        let alert = app.alerts["Delete Torrents in Folder?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.buttons["Delete Torrents Only"].exists)
        XCTAssertTrue(alert.buttons["Delete Torrents and Data"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
    }

    func testGlobalSearchShowsOtherRootAndRestoresFolder() {
        let app = launchFolderApp()
        app.buttons[linuxID].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("Ubuntu")
        XCTAssertTrue(app.staticTexts["Ubuntu Archive"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["torrentDirectory:7"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["folderBreadcrumbRoot"].exists)
        app.staticTexts["Ubuntu Archive"].tap()
        XCTAssertTrue(app.buttons["Delete Torrent"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(search.value as? String, "Ubuntu")
        search.tap()
        let queryLength = (search.value as? String)?.count ?? 0
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: queryLength))
        XCTAssertTrue(app.buttons["folder:/volume1/Downloads/Linux/Ubuntu"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons[linuxID].exists)
    }

    func testSearchCardShowsDirectoryAndUnknownFallback() {
        let app = launchFolderApp()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Arch")
        let unknown = app.staticTexts["torrentDirectory:8"]
        XCTAssertTrue(unknown.waitForExistence(timeout: 3))
        XCTAssertEqual(unknown.label, "No Folder")
        XCTAssertEqual(app.staticTexts["torrentDirectory:6"].label, "/volume1/Downloads/Linux")
    }

    func testSearchResultsHaveOnlyTorrentActions() {
        let app = launchFolderApp()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Ubuntu")
        let result = app.staticTexts["Ubuntu Archive"]
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons[linuxID].exists)
        XCTAssertFalse(app.buttons["folderBreadcrumbRoot"].exists)
        result.swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Delete Torrent Only"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.alerts["Delete Torrents in Folder?"].exists)
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        else { app.buttons["close"].tap() }
    }

    func testFolderNavigationAtAccessibilityTextSize() {
        let app = launchFolderApp(largeType: true)
        app.buttons[linuxID].tap()
        let root = app.buttons["folderBreadcrumbRoot"]
        XCTAssertTrue(root.waitForExistence(timeout: 3))
        XCTAssertTrue(root.isHittable)
        let header = app.descendants(matching: .any)["folderBreadcrumbs"]
        XCTAssertLessThanOrEqual(header.frame.height, root.frame.height * 2 + 12, "The breadcrumb header should grow only as needed for accessibility text")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Folder navigation at accessibility size"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        root.tap()
        XCTAssertTrue(app.buttons[linuxID].waitForExistence(timeout: 3))
    }
}
