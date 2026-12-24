import XCTest
@testable import OpenPane

final class ArchiveServiceTests: XCTestCase {
    private var tempDir: URL!
    private let service = ArchiveService.shared

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneTests-Archive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testIsArchiveRecognition() {
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.zip")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.ZIP")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.jar")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.tar")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.tgz")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.tar.gz")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.tar.bz2")))
        XCTAssertTrue(service.isArchive(URL(fileURLWithPath: "/tmp/a.tar.xz")))

        // Plain non-tar compressed files & regular files should not be treated as browsable archives
        XCTAssertFalse(service.isArchive(URL(fileURLWithPath: "/tmp/log.gz")))
        XCTAssertFalse(service.isArchive(URL(fileURLWithPath: "/tmp/log.bz2")))
        XCTAssertFalse(service.isArchive(URL(fileURLWithPath: "/tmp/log.xz")))
        XCTAssertFalse(service.isArchive(URL(fileURLWithPath: "/tmp/readme.md")))
    }

    func testArchiveEntryProperties() {
        let fileEntry = ArchiveEntry(path: "docs/guide/intro.md", isDirectory: false, uncompressedSize: 2048, dateString: "2026-12-24 11:00")
        XCTAssertEqual(fileEntry.name, "intro.md")
        XCTAssertEqual(fileEntry.parentPath, "docs/guide")
        XCTAssertNotEqual(fileEntry.formattedSize, "--")

        let dirEntry = ArchiveEntry(path: "docs/guide/", isDirectory: true, uncompressedSize: 0, dateString: "2026-12-24 11:00")
        XCTAssertEqual(dirEntry.name, "guide")
        XCTAssertEqual(dirEntry.parentPath, "docs")
        XCTAssertEqual(dirEntry.formattedSize, "--")

        let rootEntry = ArchiveEntry(path: "README.md", isDirectory: false, uncompressedSize: 10, dateString: "")
        XCTAssertEqual(rootEntry.parentPath, "")
    }

    func testZipCompressListAndExtractWorkflow() async throws {
        let fileA = tempDir.appendingPathComponent("alpha.txt")
        let fileB = tempDir.appendingPathComponent("beta file.txt")
        try "Hello Alpha".write(to: fileA, atomically: true, encoding: .utf8)
        try "Hello Beta".write(to: fileB, atomically: true, encoding: .utf8)

        // Multi-file compress
        let zipURL = try await service.compressToZip(items: [fileA, fileB], in: tempDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipURL.path))
        XCTAssertEqual(zipURL.pathExtension, "zip")

        // List entries without extraction
        let entries = try await service.listEntries(in: zipURL)
        let names = Set(entries.map(\.name))
        XCTAssertEqual(entries.count, 2)
        XCTAssertTrue(names.contains("alpha.txt"))
        XCTAssertTrue(names.contains("beta file.txt"))

        // Extract single entry for QuickLook preview
        let alphaEntry = try XCTUnwrap(entries.first { $0.name == "alpha.txt" })
        let extractedSingle = try await service.extractSingleEntry(alphaEntry.path, from: zipURL)
        defer { try? FileManager.default.removeItem(at: extractedSingle.deletingLastPathComponent()) }
        XCTAssertEqual(try String(contentsOf: extractedSingle, encoding: .utf8), "Hello Alpha")

        // Full extract into subfolder
        let outParent = tempDir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: outParent, withIntermediateDirectories: true)
        let extractedDir = try await service.extract(archiveURL: zipURL, to: outParent, createSubfolder: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedDir.appendingPathComponent("alpha.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedDir.appendingPathComponent("beta file.txt").path))
    }

    func testTarGzListAndExtractWorkflow() async throws {
        let srcDir = tempDir.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let sample = srcDir.appendingPathComponent("hello.txt")
        try "Tar Content".write(to: sample, atomically: true, encoding: .utf8)

        let tarURL = tempDir.appendingPathComponent("bundle.tar.gz")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-czf", tarURL.path, "-C", srcDir.path, "hello.txt"]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let entries = try await service.listEntries(in: tarURL)
        XCTAssertEqual(entries.map(\.name), ["hello.txt"])

        let outDir = tempDir.appendingPathComponent("tar_out")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let extractedFolder = try await service.extract(archiveURL: tarURL, to: outDir, createSubfolder: true)
        XCTAssertEqual(extractedFolder.lastPathComponent, "bundle")
        let content = try String(contentsOf: extractedFolder.appendingPathComponent("hello.txt"), encoding: .utf8)
        XCTAssertEqual(content, "Tar Content")
    }

    func testUnsupportedFormatThrows() async {
        let txtURL = tempDir.appendingPathComponent("plain.txt")
        do {
            _ = try await service.listEntries(in: txtURL)
            XCTFail("Expected ArchiveError.unsupportedFormat")
        } catch let error as ArchiveError {
            if case .unsupportedFormat = error {
                // expected
            } else {
                XCTFail("Unexpected ArchiveError: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        do {
            _ = try await service.compressToZip(items: [], in: tempDir)
            XCTFail("Expected ArchiveError.commandFailed for empty items")
        } catch is ArchiveError {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
