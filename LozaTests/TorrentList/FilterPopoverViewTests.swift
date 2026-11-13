//
//  FilterPopoverViewTests.swift
//  LozaTests
//
//  Created by Roman Simenok on 05.11.2026.
//

import Testing
import SwiftUI
@testable import Loza

@Suite("FilterPopoverView Tests")
@MainActor
struct FilterPopoverViewTests {
    @Test("ViewModel status toggle updates selection state for filter row")
    func testStatusToggleUpdatesSelection() {
        let viewModel = TorrentListViewModel()
        #expect(viewModel.selectedStatuses.isEmpty)
        #expect(!viewModel.hasActiveFilters)

        viewModel.toggleStatus(.downloading)
        #expect(viewModel.selectedStatuses.contains(.downloading))
        #expect(viewModel.hasActiveFilters)

        viewModel.toggleStatus(.downloading)
        #expect(!viewModel.selectedStatuses.contains(.downloading))
        #expect(!viewModel.hasActiveFilters)
    }

    @Test("ViewModel folder toggle updates selection state for filter row")
    func testFolderToggleUpdatesSelection() {
        let viewModel = TorrentListViewModel()
        viewModel.torrents = [
            Torrent(id: 1, name: "Movie", downloadDir: "/downloads/Фільми"),
            Torrent(id: 2, name: "Series", downloadDir: "/downloads/Серіали")
        ]

        #expect(viewModel.availableFolders.map(\.title) == ["Серіали", "Фільми"])
        #expect(viewModel.selectedFolders.isEmpty)

        viewModel.toggleFolder("/downloads/Фільми")
        #expect(viewModel.selectedFolders == ["/downloads/Фільми"])
        #expect(viewModel.hasActiveFilters)

        let view = FilterPopoverView(viewModel: viewModel)
        #expect(view.body != nil)
    }

    @Test("FilterPopoverView initializes without runtime errors")
    func testFilterPopoverInitialization() {
        let viewModel = TorrentListViewModel()
        let view = FilterPopoverView(viewModel: viewModel)
        #expect(view.body != nil)
    }
}
