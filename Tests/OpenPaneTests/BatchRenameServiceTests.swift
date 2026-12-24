import XCTest
@testable import OpenPane

final class BatchRenameServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneTests-BatchRename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir, FileManager.default.fileExists(atPath: tempDir.path) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    private func makeFile(_ name: String, content: String = "") throws -> FileItem {
        let url = tempDir.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return try XCTUnwrap(FileItem.from(url: url))
    }

    private func makeFolder(_ name: String) throws -> FileItem {
        let url = tempDir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return try XCTUnwrap(FileItem.from(url: url))
    }

    // MARK: - Preview Modes

    func testReplacePlainCaseAndRegex() throws {
        let items = [
            try makeFile("Photo_01.jpg"),
            try makeFile("photo_02.jpg")
        ]

        var plain = BatchRenameConfig()
        plain.mode = .replace
        plain.findText = "photo"
        plain.replaceText = "img"
        plain.caseSensitive = false
        let plainRows = BatchRenameService.preview(items: items, config: plain)
        XCTAssertEqual(plainRows.map(\.newName), ["img_01.jpg", "img_02.jpg"])
        XCTAssertTrue(plainRows.allSatisfy { !$0.hasConflict })

        var caseSens = plain
        caseSens.caseSensitive = true
        let sensRows = BatchRenameService.preview(items: items, config: caseSens)
        XCTAssertEqual(sensRows.map(\.newName), ["Photo_01.jpg", "img_02.jpg"])
        XCTAssertFalse(sensRows[0].isChanged)
        XCTAssertTrue(sensRows[1].isChanged)

        var regex = BatchRenameConfig()
        regex.mode = .replace
        regex.findText = "([A-Za-z]+)_(\\d+)"
        regex.replaceText = "$2-$1"
        regex.useRegex = true
        let regexRows = BatchRenameService.preview(items: items, config: regex)
        XCTAssertEqual(regexRows.map(\.newName), ["01-Photo.jpg", "02-photo.jpg"])
    }

    func testAffixWithAndWithoutExtensionPreservation() throws {
        let file = try makeFile("report.pdf")
        let folder = try makeFolder("v1.0")

        var preserve = BatchRenameConfig()
        preserve.mode = .affix
        preserve.prefix = "2026_"
        preserve.suffix = "_final"
        preserve.preserveExtension = true

        let rows = BatchRenameService.preview(items: [file, folder], config: preserve)
        XCTAssertEqual(rows[0].newName, "2026_report_final.pdf")
        // Folders should never split at dot as file extension
        XCTAssertEqual(rows[1].newName, "2026_v1.0_final")

        var noPreserve = preserve
        noPreserve.preserveExtension = false
        let rows2 = BatchRenameService.preview(items: [file], config: noPreserve)
        XCTAssertEqual(rows2[0].newName, "2026_report.pdf_final")
    }

    func testSequenceNumbering() throws {
        let items = [
            try makeFile("cat.png"),
            try makeFile("dog.png")
        ]

        var cfg = BatchRenameConfig()
        cfg.mode = .sequence
        cfg.baseName = "Pet"
        cfg.startIndex = 5
        cfg.paddingDigits = 3
        cfg.separator = "-"
        cfg.keepOriginalName = false

        let rows = BatchRenameService.preview(items: items, config: cfg)
        XCTAssertEqual(rows.map(\.newName), ["Pet-005.png", "Pet-006.png"])

        cfg.keepOriginalName = true
        let keptRows = BatchRenameService.preview(items: items, config: cfg)
        XCTAssertEqual(keptRows.map(\.newName), ["cat-005.png", "dog-006.png"])
    }

    func testTransformCaseStyles() throws {
        let item = try makeFile("Hello World Test.txt")

        func run(_ style: CaseTransformStyle) -> String {
            var cfg = BatchRenameConfig()
            cfg.mode = .transformCase
            cfg.caseStyle = style
            return BatchRenameService.preview(items: [item], config: cfg)[0].newName
        }

        XCTAssertEqual(run(.lower), "hello world test.txt")
        XCTAssertEqual(run(.upper), "HELLO WORLD TEST.txt")
        XCTAssertEqual(run(.title), "Hello World Test.txt")
        XCTAssertEqual(run(.snake), "hello_world_test.txt")
        XCTAssertEqual(run(.kebab), "hello-world-test.txt")

        let cjkItem = try makeFile("项目 文档 2026.md")
        var snakeCfg = BatchRenameConfig()
        snakeCfg.mode = .transformCase
        snakeCfg.caseStyle = .snake
        XCTAssertEqual(BatchRenameService.preview(items: [cjkItem], config: snakeCfg)[0].newName, "项目_文档_2026.md")
    }

    // MARK: - Conflict Detection & Execution

    func testConflictDetectionForDuplicatesExistingAndInvalidNames() throws {
        let a = try makeFile("a.txt")
        let b = try makeFile("b.txt")
        _ = try makeFile("occupied.txt")

        // Duplicate within batch
        var dupCfg = BatchRenameConfig()
        dupCfg.mode = .replace
        dupCfg.findText = "[ab]"
        dupCfg.replaceText = "same"
        dupCfg.useRegex = true
        let dupRows = BatchRenameService.preview(items: [a, b], config: dupCfg)
        XCTAssertTrue(dupRows.allSatisfy(\.hasConflict))
        XCTAssertThrowsError(try BatchRenameService.execute(rows: dupRows))

        // Collision with existing file outside batch
        var existCfg = BatchRenameConfig()
        existCfg.mode = .replace
        existCfg.findText = "a"
        existCfg.replaceText = "occupied"
        let existRows = BatchRenameService.preview(items: [a], config: existCfg)
        XCTAssertTrue(existRows[0].hasConflict)

        // Invalid slash in name
        var slashCfg = BatchRenameConfig()
        slashCfg.mode = .affix
        slashCfg.prefix = "bad/"
        let slashRows = BatchRenameService.preview(items: [a], config: slashCfg)
        XCTAssertTrue(slashRows[0].hasConflict)
    }

    func testTwoPhaseSwapSafeExecution() throws {
        let a = try makeFile("a.txt", content: "CONTENT_A")
        let b = try makeFile("b.txt", content: "CONTENT_B")

        // Construct a direct cycle: a.txt -> b.txt and b.txt -> a.txt
        let rows = [
            BatchRenamePreviewRow(id: a.url, item: a, newName: "b.txt", hasConflict: false),
            BatchRenamePreviewRow(id: b.url, item: b, newName: "a.txt", hasConflict: false)
        ]

        let pairs = try BatchRenameService.execute(rows: rows)
        XCTAssertEqual(pairs.count, 2)

        let newAContent = try String(contentsOf: tempDir.appendingPathComponent("a.txt"), encoding: .utf8)
        let newBContent = try String(contentsOf: tempDir.appendingPathComponent("b.txt"), encoding: .utf8)
        XCTAssertEqual(newAContent, "CONTENT_B")
        XCTAssertEqual(newBContent, "CONTENT_A")
    }
}
