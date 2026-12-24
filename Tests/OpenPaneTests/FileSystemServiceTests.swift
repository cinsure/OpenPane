import XCTest
@testable import OpenPane

final class FileSystemServiceTests: XCTestCase {
    private var tempDir: URL!
    private let service = FileSystemService.shared

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneTests-FS-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    @discardableResult
    private func createFile(relativePath: String, content: String = "hello") throws -> URL {
        let url = tempDir.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @discardableResult
    private func createSubdir(_ name: String) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Directory Listing & Sorting

    func testListDirectoryRespectsHiddenAndFoldersOnTop() async throws {
        try createFile(relativePath: "alpha.txt", content: "a")
        try createFile(relativePath: ".secret", content: "hidden")
        try createSubdir("zeta_folder")
        try createSubdir(".hidden_dir")

        let visible = try await service.listDirectory(
            at: tempDir,
            showHidden: false,
            sortField: .name,
            ascending: true,
            foldersOnTop: true
        )
        XCTAssertEqual(visible.map(\.name), ["zeta_folder", "alpha.txt"])

        let visibleNoFoldersTop = try await service.listDirectory(
            at: tempDir,
            showHidden: false,
            sortField: .name,
            ascending: true,
            foldersOnTop: false
        )
        XCTAssertEqual(visibleNoFoldersTop.map(\.name), ["alpha.txt", "zeta_folder"])

        let allItems = try await service.listDirectory(
            at: tempDir,
            showHidden: true,
            sortField: .name,
            ascending: true,
            foldersOnTop: true
        )
        XCTAssertEqual(Set(allItems.map(\.name)), Set([".hidden_dir", "zeta_folder", ".secret", "alpha.txt"]))
        // Folders should appear before regular files
        let firstTwoAreDirs = allItems.prefix(2).allSatisfy(\.isNavigableFolder)
        XCTAssertTrue(firstTwoAreDirs)
    }

    func testSortBySizeAndDescending() async throws {
        try createFile(relativePath: "small.txt", content: "1")
        try createFile(relativePath: "medium.txt", content: String(repeating: "a", count: 100))
        try createFile(relativePath: "large.txt", content: String(repeating: "b", count: 500))

        let asc = try await service.listDirectory(
            at: tempDir,
            showHidden: false,
            sortField: .size,
            ascending: true,
            foldersOnTop: true
        )
        XCTAssertEqual(asc.map(\.name), ["small.txt", "medium.txt", "large.txt"])

        let desc = try await service.listDirectory(
            at: tempDir,
            showHidden: false,
            sortField: .size,
            ascending: false,
            foldersOnTop: true
        )
        XCTAssertEqual(desc.map(\.name), ["large.txt", "medium.txt", "small.txt"])
    }

    func testSortByDateModified() throws {
        let now = Date()
        let old = FileItem(
            url: tempDir.appendingPathComponent("old.txt"),
            name: "old.txt",
            isDirectory: false,
            isPackage: false,
            isHidden: false,
            isSymbolicLink: false,
            size: 10,
            modificationDate: now.addingTimeInterval(-3600),
            creationDate: nil,
            typeDescription: "Plain Text",
            fileExtension: "txt"
        )
        let recent = FileItem(
            url: tempDir.appendingPathComponent("recent.txt"),
            name: "recent.txt",
            isDirectory: false,
            isPackage: false,
            isHidden: false,
            isSymbolicLink: false,
            size: 10,
            modificationDate: now,
            creationDate: nil,
            typeDescription: "Plain Text",
            fileExtension: "txt"
        )

        let sortedDesc = FileSystemService.sort([old, recent], by: .dateModified, ascending: false, foldersOnTop: true)
        XCTAssertEqual(sortedDesc.map(\.name), ["recent.txt", "old.txt"])
    }

    func testListSubfoldersOnlyReturnsNavigableFolders() async throws {
        try createFile(relativePath: "note.txt")
        try createSubdir("Bravo")
        try createSubdir("Alpha")
        try createSubdir(".HiddenFolder")

        let folders = await service.listSubfolders(at: tempDir, showHidden: false)
        XCTAssertEqual(folders.map(\.name), ["Alpha", "Bravo"])

        let foldersWithHidden = await service.listSubfolders(at: tempDir, showHidden: true)
        XCTAssertEqual(foldersWithHidden.map(\.name), [".HiddenFolder", "Alpha", "Bravo"])
    }

    func testSearchRecursively() async throws {
        try createFile(relativePath: "root_report.md")
        try createFile(relativePath: "sub/nested/Report_2026.txt")
        try createFile(relativePath: "sub/other.txt")
        try createFile(relativePath: ".hidden/secret_report.txt")

        let matches = await service.searchRecursively(in: tempDir, query: "report", showHidden: false)
        XCTAssertEqual(Set(matches.map(\.name)), Set(["root_report.md", "Report_2026.txt"]))

        let matchesWithHidden = await service.searchRecursively(in: tempDir, query: "report", showHidden: true)
        XCTAssertEqual(Set(matchesWithHidden.map(\.name)), Set(["root_report.md", "Report_2026.txt", "secret_report.txt"]))

        let limited = await service.searchRecursively(in: tempDir, query: "report", showHidden: true, maxResults: 1)
        XCTAssertEqual(limited.count, 1)

        let empty = await service.searchRecursively(in: tempDir, query: "   ", showHidden: false)
        XCTAssertTrue(empty.isEmpty)
    }

    // MARK: - Unique URL Generation & Creation

    func testUniqueDestinationURLAndCreateFolder() throws {
        let first = try service.createFolder(in: tempDir, preferredName: "Project")
        let second = try service.createFolder(in: tempDir, preferredName: "Project")
        let third = try service.createFolder(in: tempDir, preferredName: "Project")

        XCTAssertEqual(first.lastPathComponent, "Project")
        XCTAssertEqual(second.lastPathComponent, "Project 2")
        XCTAssertEqual(third.lastPathComponent, "Project 3")
        XCTAssertTrue(FileManager.default.fileExists(atPath: third.path))
    }

    func testCreateFileFromTemplates() throws {
        let mdURL = try service.createFile(in: tempDir, template: .markdown)
        XCTAssertEqual(mdURL.pathExtension, "md")
        let mdContent = try String(contentsOf: mdURL, encoding: .utf8)
        XCTAssertEqual(mdContent, NewFileTemplate.markdown.initialContent)

        let shURL = try service.createFile(in: tempDir, template: .shell)
        XCTAssertEqual(shURL.pathExtension, "sh")
        let attrs = try FileManager.default.attributesOfItem(atPath: shURL.path)
        let perms = attrs[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o755)

        let secondSh = try service.createFile(in: tempDir, template: .shell)
        XCTAssertEqual(secondSh.lastPathComponent, "script 2.sh")
    }

    func testCreateCustomFileValidation() throws {
        let created = try service.createCustomFile(in: tempDir, name: "hello.swift")
        XCTAssertTrue(FileManager.default.fileExists(atPath: created.path))

        XCTAssertThrowsError(try service.createCustomFile(in: tempDir, name: "hello.swift")) { error in
            guard case FileSystemError.destinationExists = error else {
                return XCTFail("Expected destinationExists, got \(error)")
            }
        }
        XCTAssertThrowsError(try service.createCustomFile(in: tempDir, name: "   ")) { error in
            guard case FileSystemError.invalidName = error else {
                return XCTFail("Expected invalidName, got \(error)")
            }
        }
        XCTAssertThrowsError(try service.createCustomFile(in: tempDir, name: "bad/name.txt")) { error in
            guard case FileSystemError.invalidName = error else {
                return XCTFail("Expected invalidName, got \(error)")
            }
        }
    }

    // MARK: - Rename, Copy, Move, Duplicate

    func testRenameNormalCaseOnlyAndErrors() throws {
        let original = try createFile(relativePath: "hello.txt", content: "content")
        let existing = try createFile(relativePath: "taken.txt", content: "other")

        // Case-only rename on APFS
        let cased = try service.rename(itemAt: original, to: "Hello.txt")
        XCTAssertEqual(cased.lastPathComponent, "Hello.txt")

        // Normal rename
        let renamed = try service.rename(itemAt: cased, to: "world.txt")
        XCTAssertEqual(renamed.lastPathComponent, "world.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))

        // Collision error
        XCTAssertThrowsError(try service.rename(itemAt: renamed, to: existing.lastPathComponent)) { error in
            guard case FileSystemError.destinationExists = error else {
                return XCTFail("Expected destinationExists, got \(error)")
            }
        }

        // Invalid name error
        XCTAssertThrowsError(try service.rename(itemAt: renamed, to: "a/b.txt")) { error in
            guard case FileSystemError.invalidName = error else {
                return XCTFail("Expected invalidName, got \(error)")
            }
        }
    }

    func testCopyMoveDuplicateAndSelfContainmentGuard() throws {
        let srcDir = try createSubdir("src")
        let dstDir = try createSubdir("dst")
        let file = try createFile(relativePath: "src/doc.txt", content: "hello")

        // Duplicate in place
        let dups = try service.duplicateItems([file])
        XCTAssertEqual(dups.count, 1)
        XCTAssertEqual(dups[0].lastPathComponent, "doc 副本.txt")

        let dups2 = try service.duplicateItems([file])
        XCTAssertEqual(dups2[0].lastPathComponent, "doc 副本 2.txt")

        // Copy to destination
        let copied = try service.copyItems([file], to: dstDir)
        XCTAssertEqual(copied.count, 1)
        XCTAssertEqual(copied[0].lastPathComponent, "doc.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        // Move to destination (should auto-suffix since doc.txt already exists in dst)
        let moved = try service.moveItems([file], to: dstDir)
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(moved[0].to.lastPathComponent, "doc 副本.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))

        // Moving into same directory is a no-op
        let sameMove = try service.moveItems([moved[0].to], to: dstDir)
        XCTAssertTrue(sameMove.isEmpty)

        // Prevent copying/moving folder into itself
        let childDir = try createSubdir("src/nested")
        XCTAssertThrowsError(try service.copyItems([srcDir], to: childDir))
        XCTAssertThrowsError(try service.moveItems([srcDir], to: childDir))
        XCTAssertThrowsError(try service.moveItems([srcDir], to: srcDir))
    }

    func testCalculateDirectorySize() async throws {
        try createFile(relativePath: "a.bin", content: String(repeating: "x", count: 10))
        try createFile(relativePath: "sub/b.bin", content: String(repeating: "y", count: 25))

        let stats = await service.calculateDirectorySize(at: tempDir)
        XCTAssertEqual(stats.bytes, 35)
        XCTAssertEqual(stats.itemCount, 2)
    }
}
