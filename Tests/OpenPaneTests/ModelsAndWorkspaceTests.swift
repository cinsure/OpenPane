import XCTest
@testable import OpenPane

final class ModelsAndWorkspaceTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneTests-State-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        suiteName = "OpenPaneTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDownWithError() throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - Models

    func testVolumeInfoUsedFraction() {
        let normal = VolumeInfo(
            url: URL(fileURLWithPath: "/"),
            name: "Macintosh HD",
            totalCapacity: 1000,
            availableCapacity: 250,
            isRemovable: false,
            isInternal: true
        )
        XCTAssertEqual(normal.usedFraction, 0.75, accuracy: 0.0001)

        let zeroTotal = VolumeInfo(
            url: URL(fileURLWithPath: "/Volumes/Zero"),
            name: "Zero",
            totalCapacity: 0,
            availableCapacity: 0,
            isRemovable: true,
            isInternal: false
        )
        XCTAssertEqual(zeroTotal.usedFraction, 0)
    }

    func testPaneLayoutModePaneCounts() {
        XCTAssertEqual(PaneLayoutMode.single.paneCount, 1)
        XCTAssertEqual(PaneLayoutMode.dualHorizontal.paneCount, 2)
        XCTAssertEqual(PaneLayoutMode.dualVertical.paneCount, 2)
        XCTAssertEqual(PaneLayoutMode.triple.paneCount, 3)
        XCTAssertEqual(PaneLayoutMode.quad.paneCount, 4)
    }

    func testWorkspacePresetCodableRoundTripAndFallback() throws {
        let preset = WorkspacePreset(
            name: "Dev",
            layoutMode: .triple,
            paneTabPaths: [["/tmp"], ["/Applications"], ["/Users"], ["/"]],
            activeTabIndices: [0, 0, 0, 0]
        )
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(WorkspacePreset.self, from: data)
        XCTAssertEqual(decoded.name, "Dev")
        XCTAssertEqual(decoded.layoutMode, .triple)
        XCTAssertEqual(decoded.paneTabPaths, preset.paneTabPaths)

        var bad = preset
        bad.layoutModeRaw = "unknown_mode"
        XCTAssertEqual(bad.layoutMode, .dualHorizontal)
    }

    func testTabStateProperties() {
        let rootTab = TabState(url: URL(fileURLWithPath: "/"))
        XCTAssertEqual(rootTab.title, "Macintosh HD")
        XCTAssertFalse(rootTab.canGoUp)
        XCTAssertFalse(rootTab.canGoBack)
        XCTAssertFalse(rootTab.canGoForward)

        let dirTab = TabState(url: tempDir)
        XCTAssertEqual(dirTab.title, tempDir.lastPathComponent)
        XCTAssertTrue(dirTab.canGoUp)
    }

    // MARK: - AppSettings, PaneController & WorkspaceStore (@MainActor)

    @MainActor
    func testAppSettingsPersistenceAndFavorites() {
        let settings = AppSettings(defaults: defaults)
        settings.layoutMode = .quad
        settings.sortField = .size
        settings.sortAscending = false
        settings.showHiddenFiles = true
        settings.addFavorite(tempDir)
        XCTAssertTrue(settings.isFavorite(tempDir))

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.layoutMode, .quad)
        XCTAssertEqual(reloaded.sortField, .size)
        XCTAssertFalse(reloaded.sortAscending)
        XCTAssertTrue(reloaded.showHiddenFiles)
        XCTAssertTrue(reloaded.isFavorite(tempDir))

        reloaded.removeFavorite(tempDir)
        XCTAssertFalse(reloaded.isFavorite(tempDir))
    }

    @MainActor
    func testAppSettingsFolderTreeRootsCustomizationAndPersistence() throws {
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.folderTreeRootPaths, AppSettings.defaultFolderTreeRoots())

        let subDir = tempDir.appendingPathComponent("DesktopLike")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let regularFile = tempDir.appendingPathComponent("file.txt")
        try "hello".write(to: regularFile, atomically: true, encoding: .utf8)

        // Adding a valid folder succeeds once and deduplicates on repeat
        XCTAssertTrue(settings.addFolderTreeRoot(subDir))
        XCTAssertTrue(settings.isFolderTreeRoot(subDir))
        XCTAssertFalse(settings.addFolderTreeRoot(subDir))

        // Regular files and nonexistent paths are rejected
        XCTAssertFalse(settings.addFolderTreeRoot(regularFile))
        XCTAssertFalse(settings.addFolderTreeRoot(tempDir.appendingPathComponent("MissingFolder")))

        // Reordering moves root up/down and ignores out-of-bounds offsets
        let initialCount = settings.folderTreeRootPaths.count
        XCTAssertEqual(settings.folderTreeRootPaths.last, subDir.standardizedFileURL.path)
        settings.moveFolderTreeRoot(subDir, by: -1)
        XCTAssertEqual(settings.folderTreeRootPaths[initialCount - 2], subDir.standardizedFileURL.path)
        settings.moveFolderTreeRoot(subDir, by: 100) // out of bounds no-op
        XCTAssertEqual(settings.folderTreeRootPaths[initialCount - 2], subDir.standardizedFileURL.path)

        // Persists across reload
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.folderTreeRootPaths, settings.folderTreeRootPaths)
        XCTAssertTrue(reloaded.isFolderTreeRoot(subDir))

        // Removing all persists empty list rather than reverting unexpectedly
        for path in reloaded.folderTreeRootPaths {
            reloaded.removeFolderTreeRoot(URL(fileURLWithPath: path))
        }
        XCTAssertTrue(reloaded.folderTreeRootPaths.isEmpty)
        let reloadedEmpty = AppSettings(defaults: defaults)
        XCTAssertTrue(reloadedEmpty.folderTreeRootPaths.isEmpty)

        // Reset restores defaults
        reloadedEmpty.resetFolderTreeRoots()
        XCTAssertEqual(reloadedEmpty.folderTreeRootPaths, AppSettings.defaultFolderTreeRoots())
    }

    func testHelpCatalogTopicsAndSearchFiltering() {
        XCTAssertFalse(HelpCatalog.topics.isEmpty)
        XCTAssertNotNil(HelpCatalog.topic(withID: HelpTopic.gettingStartedID))
        XCTAssertNotNil(HelpCatalog.topic(withID: HelpTopic.sidebarTreeID))
        XCTAssertNotNil(HelpCatalog.topic(withID: HelpTopic.shortcutsID))

        // Every topic must have non-empty sections
        for topic in HelpCatalog.topics {
            XCTAssertFalse(topic.title.isEmpty)
            XCTAssertFalse(topic.sections.isEmpty)
        }

        // Empty query returns all topics
        XCTAssertEqual(HelpCatalog.filteredTopics(matching: "   ").count, HelpCatalog.topics.count)

        // Searching for "桌面" or "Desktop" finds sidebar/tree & FAQ topics
        let desktopMatches = HelpCatalog.filteredTopics(matching: "Desktop")
        XCTAssertTrue(desktopMatches.contains { $0.id == HelpTopic.sidebarTreeID })

        // Searching for shortcut finds shortcuts topic
        let shortcutMatches = HelpCatalog.filteredTopics(matching: "⇧⌘R")
        XCTAssertTrue(shortcutMatches.contains { $0.id == HelpTopic.shortcutsID })

        // Nonsense query returns empty
        XCTAssertTrue(HelpCatalog.filteredTopics(matching: "__no_such_topic_xyz__").isEmpty)
    }

    @MainActor
    func testPaneControllerNavigationHistoryTabsAndFilter() throws {
        let subA = tempDir.appendingPathComponent("A")
        let subB = tempDir.appendingPathComponent("B")
        try FileManager.default.createDirectory(at: subA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: subB, withIntermediateDirectories: true)

        let settings = AppSettings(defaults: defaults)
        let pane = PaneController(id: 0, initialURL: tempDir, settings: settings)

        // Navigation & History
        pane.navigate(to: subA)
        XCTAssertEqual(pane.currentURL, subA.standardizedFileURL)
        XCTAssertTrue(pane.activeTab.canGoBack)
        XCTAssertFalse(pane.activeTab.canGoForward)

        pane.goBack()
        XCTAssertEqual(pane.currentURL, tempDir.standardizedFileURL)
        XCTAssertTrue(pane.activeTab.canGoForward)

        pane.goForward()
        XCTAssertEqual(pane.currentURL, subA.standardizedFileURL)

        // Branching history clears forward stack
        pane.goBack()
        pane.navigate(to: subB)
        XCTAssertFalse(pane.activeTab.canGoForward)

        pane.goUp()
        XCTAssertEqual(pane.currentURL, tempDir.standardizedFileURL)

        // Tabs
        pane.openNewTab(at: subA)
        XCTAssertEqual(pane.tabs.count, 2)
        XCTAssertEqual(pane.activeTabIndex, 1)
        XCTAssertEqual(pane.currentURL, subA.standardizedFileURL)

        pane.closeTab(at: 1)
        XCTAssertEqual(pane.tabs.count, 1)
        XCTAssertEqual(pane.activeTabIndex, 0)

        // Closing the only remaining tab is a safe no-op
        pane.closeTab(at: 0)
        XCTAssertEqual(pane.tabs.count, 1)

        // Filter
        let item1 = try XCTUnwrap(FileItem.from(url: subA))
        let item2 = try XCTUnwrap(FileItem.from(url: subB))
        pane.items = [item1, item2]
        pane.filterText = "a"
        XCTAssertEqual(pane.displayedItems.map(\.name), ["A"])
        pane.selectAll()
        XCTAssertEqual(pane.selectedURLs, Set([subA]))
    }

    @MainActor
    func testWorkspaceStoreLayoutStashPresetsAndUndo() async throws {
        let settings = AppSettings(defaults: defaults)
        let store = WorkspaceStore(settings: settings)

        // Layout & active pane clamping
        store.setLayout(.quad)
        XCTAssertEqual(store.visiblePanes.count, 4)
        store.setActivePane(3)
        XCTAssertEqual(store.activePaneIndex, 3)

        store.setLayout(.dualHorizontal)
        XCTAssertEqual(store.visiblePanes.count, 2)
        XCTAssertEqual(store.activePaneIndex, 1)

        store.cycleActivePane()
        XCTAssertEqual(store.activePaneIndex, 0)

        // Workspace Preset save & restore
        let dir1 = tempDir.appendingPathComponent("Workspace1")
        let dir2 = tempDir.appendingPathComponent("Workspace2")
        try FileManager.default.createDirectory(at: dir1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir2, withIntermediateDirectories: true)

        store.panes[0].navigate(to: dir1)
        store.panes[1].navigate(to: dir2)
        store.saveCurrentWorkspace(named: "Work")
        XCTAssertEqual(settings.workspacePresets.count, 1)

        store.setLayout(.single)
        store.panes[0].navigate(to: tempDir)

        let savedPreset = try XCTUnwrap(settings.workspacePresets.first)
        store.applyWorkspacePreset(savedPreset)
        XCTAssertEqual(settings.layoutMode, .dualHorizontal)
        XCTAssertEqual(store.panes[0].currentURL, dir1.standardizedFileURL)
        XCTAssertEqual(store.panes[1].currentURL, dir2.standardizedFileURL)

        // Stash Shelf + Async Transfer
        let sampleFile = dir1.appendingPathComponent("note.txt")
        try "stash me".write(to: sampleFile, atomically: true, encoding: .utf8)
        store.addToStash([sampleFile, sampleFile]) // dedupes
        XCTAssertEqual(store.stashURLs, [sampleFile.standardizedFileURL])
        XCTAssertTrue(settings.showStashShelf)

        store.setActivePane(1)
        let transferResult = await store.performTransfer(sources: [sampleFile], to: dir2, operation: .copy)
        XCTAssertEqual(transferResult?.createdURLs.count, 1)
        let copiedPath = dir2.appendingPathComponent("note.txt").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleFile.path))

        store.removeFromStash(sampleFile)
        XCTAssertTrue(store.stashURLs.isEmpty)

        // Rename + Undo + Redo
        store.renameItem(at: sampleFile, to: "renamed.txt", in: store.panes[0])
        let renamedURL = dir1.appendingPathComponent("renamed.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sampleFile.path))

        store.undoLastOperation()
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertTrue(store.canRedo)

        store.redoLastOperation()
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sampleFile.path))
    }

    @MainActor
    func testMultiSelectionModesAndKeyboardNavigation() throws {
        // Create 6 sample files: f0..f5
        var urls: [URL] = []
        var fileItems: [FileItem] = []
        for idx in 0..<6 {
            let u = tempDir.appendingPathComponent("f\(idx).txt")
            try "content \(idx)".write(to: u, atomically: true, encoding: .utf8)
            urls.append(u)
            fileItems.append(try XCTUnwrap(FileItem.from(url: u)))
        }

        // Modifier flag mapping (Windows Ctrl & macOS Cmd parity)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: []), .replace)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: .control), .toggle)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: .command), .toggle)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: .shift), .rangeReplace)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: [.control, .shift]), .rangeAdd)
        XCTAssertEqual(SelectionClickMode.from(modifierFlags: [.command, .shift]), .rangeAdd)

        XCTAssertEqual(MarqueeSelectionMode.from(modifierFlags: []), .replace)
        XCTAssertEqual(MarqueeSelectionMode.from(modifierFlags: .shift), .add)
        XCTAssertEqual(MarqueeSelectionMode.from(modifierFlags: .control), .toggle)
        XCTAssertEqual(MarqueeSelectionMode.from(modifierFlags: .command), .toggle)

        let settings = AppSettings(defaults: defaults)
        settings.showSelectionCheckboxes = true
        XCTAssertTrue(AppSettings(defaults: defaults).showSelectionCheckboxes)

        let pane = PaneController(id: 0, initialURL: tempDir, settings: settings)
        pane.items = fileItems
        pane.displayedItems = fileItems

        // 1. Plain click sets single selection & anchor
        pane.handleItemClick(urls[1], mode: .replace)
        XCTAssertEqual(pane.selectedURLs, [urls[1]])
        XCTAssertEqual(pane.selectionAnchorURL, urls[1])
        XCTAssertEqual(pane.focusedURL, urls[1])

        // 2. Shift+Click selects contiguous range [1...4] and preserves anchor at 1
        pane.handleItemClick(urls[4], mode: .rangeReplace)
        XCTAssertEqual(pane.selectedURLs, Set([urls[1], urls[2], urls[3], urls[4]]))
        XCTAssertEqual(pane.selectionAnchorURL, urls[1])

        // 3. Subsequent Shift+Click pivots around original anchor 1 -> [0...1]
        pane.handleItemClick(urls[0], mode: .rangeReplace)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[1]]))
        XCTAssertEqual(pane.selectionAnchorURL, urls[1])

        // 4. Ctrl/Cmd+Click toggles disjoint item and moves anchor to toggled item
        pane.handleItemClick(urls[3], mode: .toggle)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[1], urls[3]]))
        XCTAssertEqual(pane.selectionAnchorURL, urls[3])

        // 5. Ctrl/Cmd+Shift+Click adds contiguous range [3...5] while preserving [0, 1]
        pane.handleItemClick(urls[5], mode: .rangeAdd)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[1], urls[3], urls[4], urls[5]]))
        XCTAssertEqual(pane.selectionAnchorURL, urls[3])

        // 6. Invert selection selects only unselected item (urls[2])
        pane.invertSelection()
        XCTAssertEqual(pane.selectedURLs, Set([urls[2]]))

        // 7. Marquee selection: replace, add, toggle
        pane.applyMarqueeSelection(intersecting: Set([urls[0], urls[1]]), baseSelection: pane.selectedURLs, mode: .replace)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[1]]))

        let base = pane.selectedURLs
        pane.applyMarqueeSelection(intersecting: Set([urls[1], urls[2]]), baseSelection: base, mode: .add)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[1], urls[2]]))

        pane.applyMarqueeSelection(intersecting: Set([urls[1], urls[3]]), baseSelection: base, mode: .toggle)
        XCTAssertEqual(pane.selectedURLs, Set([urls[0], urls[3]]))

        // 8. Keyboard Shift+Arrow range extension & Home/End
        pane.handleItemClick(urls[2], mode: .replace)
        XCTAssertEqual(pane.moveSelection(delta: 1, extending: true), 3)
        XCTAssertEqual(pane.moveSelection(delta: 1, extending: true), 4)
        XCTAssertEqual(pane.selectedURLs, Set([urls[2], urls[3], urls[4]]))

        // 9. Windows Ctrl+Arrow (move focus only) + Ctrl+Space (toggle focused item)
        XCTAssertEqual(pane.moveFocusOnly(delta: -3), 1)
        XCTAssertEqual(pane.focusedURL, urls[1])
        XCTAssertEqual(pane.selectedURLs, Set([urls[2], urls[3], urls[4]])) // selection unchanged
        pane.toggleFocusedSelection()
        XCTAssertEqual(pane.selectedURLs, Set([urls[1], urls[2], urls[3], urls[4]]))

        // 10. Boundary navigation & clear selection
        XCTAssertEqual(pane.moveSelectionToBoundary(isEnd: true, extending: false), 5)
        XCTAssertEqual(pane.selectedURLs, Set([urls[5]]))
        pane.clearSelection()
        XCTAssertTrue(pane.selectedURLs.isEmpty)
        XCTAssertNil(pane.selectionAnchorURL)
        XCTAssertNil(pane.focusedURL)
    }
}
