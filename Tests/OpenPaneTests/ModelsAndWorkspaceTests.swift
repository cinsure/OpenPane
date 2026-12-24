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
    func testWorkspaceStoreLayoutStashPresetsAndUndo() throws {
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

        // Stash Shelf
        let sampleFile = dir1.appendingPathComponent("note.txt")
        try "stash me".write(to: sampleFile, atomically: true, encoding: .utf8)
        store.addToStash([sampleFile, sampleFile]) // dedupes
        XCTAssertEqual(store.stashURLs, [sampleFile.standardizedFileURL])
        XCTAssertTrue(settings.showStashShelf)

        store.setActivePane(1)
        store.applyStashToActivePane(move: false)
        let copiedPath = dir2.appendingPathComponent("note.txt").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleFile.path))

        store.removeFromStash(sampleFile)
        XCTAssertTrue(store.stashURLs.isEmpty)

        // Rename + Undo
        store.renameItem(at: sampleFile, to: "renamed.txt", in: store.panes[0])
        let renamedURL = dir1.appendingPathComponent("renamed.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sampleFile.path))

        store.undoLastOperation()
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))
    }
}
