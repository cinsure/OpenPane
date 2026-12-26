import XCTest
@testable import OpenPane

final class ExplorerFeaturesTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneTests-Explorer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        suiteName = "OpenPaneTests.Explorer.\(UUID().uuidString)"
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

    // MARK: - Advanced Search Query

    func testSearchQueryWildcardsExtensionsTypesSizesAndContent() throws {
        let pdfURL = tempDir.appendingPathComponent("report_2026.pdf")
        let imgURL = tempDir.appendingPathComponent("img_1.png")
        let swiftURL = tempDir.appendingPathComponent("AppMain.swift")
        let bigURL = tempDir.appendingPathComponent("large.bin")
        let subFolder = tempDir.appendingPathComponent("Docs")

        try "hello pdf".write(to: pdfURL, atomically: true, encoding: .utf8)
        try Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]).write(to: imgURL) // contains NUL byte -> binary
        try "let marker = \"OpenPane_Secret_Token\"\n".write(to: swiftURL, atomically: true, encoding: .utf8)
        try Data(repeating: 0x41, count: 4096).write(to: bigURL)
        try FileManager.default.createDirectory(at: subFolder, withIntermediateDirectories: true)

        let pdf = try XCTUnwrap(FileItem.from(url: pdfURL))
        let img = try XCTUnwrap(FileItem.from(url: imgURL))
        let swift = try XCTUnwrap(FileItem.from(url: swiftURL))
        let big = try XCTUnwrap(FileItem.from(url: bigURL))
        let folder = try XCTUnwrap(FileItem.from(url: subFolder))
        let all = [pdf, img, swift, big, folder]

        // Wildcards
        let qWild = SearchQuery.parse("report_*.pdf")
        XCTAssertEqual(all.filter { qWild.matchesMetadata($0) }.map(\.name), ["report_2026.pdf"])

        let qSingleChar = SearchQuery.parse("img_?.png")
        XCTAssertEqual(all.filter { qSingleChar.matchesMetadata($0) }.map(\.name), ["img_1.png"])

        // Extension filter
        let qExt = SearchQuery.parse("ext:pdf,swift")
        XCTAssertEqual(Set(all.filter { qExt.matchesMetadata($0) }.map(\.name)), ["report_2026.pdf", "AppMain.swift"])

        // Type filter
        let qImage = SearchQuery.parse("type:image")
        XCTAssertEqual(all.filter { qImage.matchesMetadata($0) }.map(\.name), ["img_1.png"])

        let qCode = SearchQuery.parse("type:code")
        XCTAssertEqual(all.filter { qCode.matchesMetadata($0) }.map(\.name), ["AppMain.swift"])

        let qFolder = SearchQuery.parse("type:folder")
        XCTAssertEqual(all.filter { qFolder.matchesMetadata($0) }.map(\.name), ["Docs"])

        // Size filter
        let qSize = SearchQuery.parse("size:>2kb")
        XCTAssertEqual(all.filter { qSize.matchesMetadata($0) }.map(\.name), ["large.bin"])

        // Date filter (all newly created today)
        let qToday = SearchQuery.parse("date:today")
        XCTAssertEqual(all.filter { qToday.matchesMetadata($0) }.count, 5)

        // Content search matches text file and skips binary files cleanly
        let qContent = SearchQuery.parse("content:openpane_secret_token")
        XCTAssertTrue(qContent.requiresContentSearch)
        let contentHits = all.filter { qContent.matchesMetadata($0) && qContent.matchesContent(of: $0) }
        XCTAssertEqual(contentHits.map(\.name), ["AppMain.swift"])
    }

    // MARK: - File Grouping

    func testFileGroupingByKindSizeAndNameInitial() throws {
        let dir = tempDir.appendingPathComponent("AlphaDir")
        let f1 = tempDir.appendingPathComponent("123_num.txt")
        let f2 = tempDir.appendingPathComponent("beta.txt")
        let f3 = tempDir.appendingPathComponent("empty.dat")

        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(repeating: 0x61, count: 200_000).write(to: f1)
        try "small".write(to: f2, atomically: true, encoding: .utf8)
        try Data().write(to: f3)

        let items = try [dir, f1, f2, f3].map { try XCTUnwrap(FileItem.from(url: $0)) }

        let none = FileGrouping.group(items, by: .none)
        XCTAssertEqual(none.count, 1)
        XCTAssertEqual(none[0].items.count, 4)

        let byKind = FileGrouping.group(items, by: .kind)
        XCTAssertEqual(byKind.first?.title, "文件夹")

        let bySize = FileGrouping.group(items, by: .size)
        XCTAssertTrue(bySize.contains { $0.title.contains("空文件") })
        XCTAssertTrue(bySize.contains { $0.title.contains("文件夹") })

        let byInit = FileGrouping.group(items, by: .nameInitial)
        XCTAssertEqual(byInit.first?.title, "0–9")
        XCTAssertTrue(byInit.contains { $0.title == "A" })
        XCTAssertTrue(byInit.contains { $0.title == "B" })
    }

    // MARK: - Async Transfer Service & Conflict Resolutions

    func testTransferServiceConflictSkipKeepBothReplaceAndApplyToAll() async throws {
        let srcDir = tempDir.appendingPathComponent("src")
        let dstDir = tempDir.appendingPathComponent("dst")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)

        let aSrc = srcDir.appendingPathComponent("a.txt")
        let bSrc = srcDir.appendingPathComponent("b.txt")
        let aDst = dstDir.appendingPathComponent("a.txt")
        let bDst = dstDir.appendingPathComponent("b.txt")

        try "NEW_A".write(to: aSrc, atomically: true, encoding: .utf8)
        try "NEW_B".write(to: bSrc, atomically: true, encoding: .utf8)
        try "OLD_A".write(to: aDst, atomically: true, encoding: .utf8)
        try "OLD_B".write(to: bDst, atomically: true, encoding: .utf8)

        // 1. Skip with applyToAll -> only prompted once, both skipped, old contents preserved
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var value = 0
            func inc() { lock.lock(); value += 1; lock.unlock() }
        }
        let promptCounter = Counter()
        let skipRes = try await TransferService.shared.executeTransfer(
            sources: [aSrc, bSrc],
            to: dstDir,
            operation: .copy,
            onProgress: { _ in },
            onConflict: { _ in
                promptCounter.inc()
                return ConflictResolution(decision: .skip, applyToAll: true)
            }
        )
        XCTAssertEqual(promptCounter.value, 1)
        XCTAssertEqual(skipRes.skippedCount, 2)
        XCTAssertTrue(skipRes.createdURLs.isEmpty)
        XCTAssertEqual(try String(contentsOf: aDst, encoding: .utf8), "OLD_A")

        // 2. Keep Both -> creates "a 副本.txt"
        let keepRes = try await TransferService.shared.executeTransfer(
            sources: [aSrc],
            to: dstDir,
            operation: .copy,
            onProgress: { _ in },
            onConflict: { _ in ConflictResolution(decision: .keepBoth, applyToAll: false) }
        )
        XCTAssertEqual(keepRes.createdURLs.count, 1)
        XCTAssertEqual(keepRes.createdURLs[0].lastPathComponent, "a 副本.txt")
        XCTAssertEqual(try String(contentsOf: keepRes.createdURLs[0], encoding: .utf8), "NEW_A")
        XCTAssertEqual(try String(contentsOf: aDst, encoding: .utf8), "OLD_A")

        // 3. Replace -> overwrites target with new content
        let replaceRes = try await TransferService.shared.executeTransfer(
            sources: [aSrc],
            to: dstDir,
            operation: .copy,
            onProgress: { _ in },
            onConflict: { _ in ConflictResolution(decision: .replace, applyToAll: false) }
        )
        XCTAssertEqual(replaceRes.createdURLs, [aDst.standardizedFileURL])
        XCTAssertEqual(try String(contentsOf: aDst, encoding: .utf8), "NEW_A")

        // 4. Cancel on conflict -> stops immediately
        let cancelRes = try await TransferService.shared.executeTransfer(
            sources: [bSrc],
            to: dstDir,
            operation: .move,
            onProgress: { _ in },
            onConflict: { _ in ConflictResolution(decision: .cancel, applyToAll: false) }
        )
        XCTAssertTrue(cancelRes.wasCancelled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bSrc.path))
    }

    // MARK: - Permanent Delete, Combined Size & Attributes

    func testPermanentDeleteCombinedSizeAndAttributes() async throws {
        let folder = tempDir.appendingPathComponent("Pack")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f1 = folder.appendingPathComponent("one.txt")
        let f2 = tempDir.appendingPathComponent("two.txt")
        try Data(repeating: 0x31, count: 100).write(to: f1)
        try Data(repeating: 0x32, count: 250).write(to: f2)

        // Combined size across folder + standalone file
        let combined = await FileSystemService.shared.calculateCombinedSize(of: [folder, f2])
        XCTAssertEqual(combined.bytes, 350)
        XCTAssertEqual(combined.fileCount, 2)
        XCTAssertEqual(combined.folderCount, 1)

        // Attributes & POSIX permissions
        try FileSystemService.shared.setPosixPermissions(0o755, for: [f2])
        try FileSystemService.shared.setHidden(true, for: [f2])
        let attrs = FileSystemService.shared.fileAttributesInfo(for: f2)
        XCTAssertEqual(attrs.posixMode, 0o755)
        XCTAssertTrue(attrs.isHidden)

        // Permanent delete removes files directly
        let deleted = try await FileSystemService.shared.permanentlyDeleteItems([folder, f2])
        XCTAssertEqual(deleted, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: f2.path))
    }

    // MARK: - Tabs, History & Settings Persistence

    @MainActor
    func testAdvancedTabsHistoryAndSettingsPersistence() throws {
        let dirA = tempDir.appendingPathComponent("A")
        let dirB = tempDir.appendingPathComponent("B")
        let dirC = tempDir.appendingPathComponent("C")
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirC, withIntermediateDirectories: true)

        let settings = AppSettings(defaults: defaults)
        settings.groupBy = .dateModified
        settings.gridIconSize = 112
        settings.toggleColumn(.fileExtension)
        settings.autoRevealInTree = true

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.groupBy, .dateModified)
        XCTAssertEqual(reloaded.gridIconSize, 112)
        XCTAssertTrue(reloaded.isColumnVisible(.fileExtension))
        XCTAssertTrue(reloaded.autoRevealInTree)

        let pane = PaneController(id: 0, initialURL: dirA, settings: settings)
        pane.navigate(to: dirB)
        pane.navigate(to: dirC)
        XCTAssertEqual(pane.activeTab.history.count, 3)

        // Direct history jump
        pane.navigateToHistory(index: 0)
        XCTAssertEqual(pane.currentURL, dirA.standardizedFileURL)

        // Duplicate, reorder, close right, reopen closed tab
        pane.openNewTab(at: dirB)
        pane.openNewTab(at: dirC)
        XCTAssertEqual(pane.tabs.count, 3)

        pane.moveTab(from: 2, to: 0)
        XCTAssertEqual(pane.tabs[0].currentURL, dirC.standardizedFileURL)

        pane.closeTabsToRight(of: 0)
        XCTAssertEqual(pane.tabs.count, 1)
        XCTAssertEqual(pane.closedTabURLs.count, 2)

        XCTAssertTrue(pane.reopenClosedTab())
        XCTAssertEqual(pane.tabs.count, 2)

        pane.duplicateTab(at: 0)
        XCTAssertEqual(pane.tabs.count, 3)
        pane.closeOtherTabs(keeping: 0)
        XCTAssertEqual(pane.tabs.count, 1)
    }

    // MARK: - Regression Tests: Multi-File Drag Pasteboard Resolution & New Item Inline Rename

    @MainActor
    func testMultiFileDragFileReferenceResolutionAndMoveIntoFolder() async throws {
        let targetFolder = tempDir.appendingPathComponent("TargetFolder")
        try FileManager.default.createDirectory(at: targetFolder, withIntermediateDirectories: true)

        var draggedFileRefs: [URL] = []
        for idx in 1...3 {
            let f = tempDir.appendingPathComponent("multi_\(idx).txt")
            try "payload \(idx)".write(to: f, atomically: true, encoding: .utf8)
            // Simulate macOS AppKit drag pasteboard encoding file URLs as file:///.file/id=...
            let cfRef = CFURLCreateFileReferenceURL(kCFAllocatorDefault, f as CFURL, nil)?.takeRetainedValue()
            let refURL = try XCTUnwrap(cfRef as URL?)
            draggedFileRefs.append(refURL)
        }

        let resolved = draggedFileRefs.map(\.resolvedFileURL)
        XCTAssertEqual(resolved.count, 3)
        for url in resolved {
            XCTAssertFalse((url as NSURL).isFileReferenceURL(), "Dragged file-reference URL must resolve to real path URL")
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }

        let settings = AppSettings(defaults: defaults)
        let store = WorkspaceStore(settings: settings)
        store.panes[0].navigate(to: tempDir)

        // Even if raw file-reference URLs are passed straight into performTransfer, it resolves & moves all 3 files
        let result = await store.performTransfer(
            sources: draggedFileRefs,
            to: targetFolder,
            operation: .move,
            targetPane: store.panes[0]
        )
        XCTAssertEqual(result?.movedPairs.count, 3)
        XCTAssertEqual(result?.skippedCount, 0)

        for idx in 1...3 {
            XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("multi_\(idx).txt").path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: targetFolder.appendingPathComponent("multi_\(idx).txt").path))
        }
    }

    @MainActor
    func testCreateNewFolderAndFileImmediatelyInsertsSelectsAndQueuesInlineRename() throws {
        let settings = AppSettings(defaults: defaults)
        let store = WorkspaceStore(settings: settings)
        let pane = store.panes[0]
        pane.navigate(to: tempDir)
        pane.filterText = "nonmatching_filter"

        // Creating a new folder clears filter, inserts item immediately, selects it, and sets pendingRenameURL
        store.createNewFolder(in: pane)
        let pendingFolder = try XCTUnwrap(pane.pendingRenameURL)
        XCTAssertEqual(pane.filterText, "")
        XCTAssertTrue(pane.displayedItems.contains(where: { $0.url == pendingFolder }))
        XCTAssertEqual(pane.selectedURLs, [pendingFolder])
        XCTAssertEqual(pane.focusedURL, pendingFolder)

        // Directory URL normalization matches regardless of trailing slash
        let dirWithSlash = URL(fileURLWithPath: pendingFolder.path, isDirectory: true)
        let dirWithoutSlash = URL(fileURLWithPath: pendingFolder.path, isDirectory: false)
        XCTAssertEqual(dirWithSlash.resolvedFileURL, dirWithoutSlash.resolvedFileURL)

        // Creating a new file behaves identically
        store.createNewFile(template: .text, in: pane)
        let pendingFile = try XCTUnwrap(pane.pendingRenameURL)
        XCTAssertTrue(pendingFile.lastPathComponent.hasSuffix(".txt"))
        XCTAssertTrue(pane.displayedItems.contains(where: { $0.url == pendingFile }))
        XCTAssertEqual(pane.selectedURLs, [pendingFile])
    }
}
