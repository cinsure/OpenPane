import Foundation

struct ArchiveEntry: Identifiable, Hashable, Sendable {
    let id = UUID()
    let path: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let dateString: String

    var name: String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        return (trimmed as NSString).lastPathComponent
    }

    var parentPath: String {
        let trimmed = path.hasSuffix("/") ? String(path.dropLast()) : path
        let parent = (trimmed as NSString).deletingLastPathComponent
        return parent == "." ? "" : parent
    }

    var formattedSize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: uncompressedSize, countStyle: .file)
    }
}

enum ArchiveError: LocalizedError {
    case unsupportedFormat
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "暂不支持此压缩包格式。"
        case .commandFailed(let msg):
            return msg.isEmpty ? "压缩包操作失败。" : msg
        }
    }
}

final class ArchiveService {
    static let shared = ArchiveService()

    private init() {}

    static let supportedArchiveExtensions: Set<String> = [
        "zip", "jar", "ipa", "apk", "tar", "tgz", "gz", "bz2", "xz", "tbz2", "txz"
    ]

    func isArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tar.bz2") || name.hasSuffix(".tar.xz") {
            return true
        }
        let ext = url.pathExtension.lowercased()
        // Exclude plain single .gz unless it's .tar.gz
        if ext == "gz" || ext == "bz2" || ext == "xz" {
            return false
        }
        return Self.supportedArchiveExtensions.contains(ext)
    }

    private func isZipArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["zip", "jar", "ipa", "apk"].contains(ext)
    }

    // MARK: - List Archive Contents (No Extraction Needed)

    func listEntries(in archiveURL: URL) async throws -> [ArchiveEntry] {
        guard isArchive(archiveURL) else {
            throw ArchiveError.unsupportedFormat
        }

        if isZipArchive(archiveURL) {
            return try await listZipEntries(archiveURL)
        } else {
            return try await listTarEntries(archiveURL)
        }
    }

    private func listZipEntries(_ url: URL) async throws -> [ArchiveEntry] {
        // Use unzip -Z -l (zipinfo short format) or -Z -T (ISO timestamp)
        let output = try await runProcess(
            executable: "/usr/bin/zipinfo",
            arguments: ["-T", url.path]
        )

        var entries: [ArchiveEntry] = []
        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine)
            // Skip header/summary lines
            if line.hasPrefix("Archive:") || line.hasPrefix("Zip file size:") || line.contains("bytes uncompressed") {
                continue
            }
            // Format: perms version os size type method YYYYMMDD.HHMMSS path...
            // Example: -rw-r--r--  3.0 unx     1234 tx defN 20261224.113000 folder/file.txt
            let parts = line.split(maxSplits: 7, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 8 else { continue }
            let perms = String(parts[0])
            let size = Int64(parts[3]) ?? 0
            let rawDate = String(parts[6])
            let entryPath = String(parts[7])
            guard rawDate.contains(".") else { continue }

            // Ignore macOS __MACOSX resource fork noise
            if entryPath.hasPrefix("__MACOSX/") || entryPath == "__MACOSX" {
                continue
            }

            let isDir = perms.hasPrefix("d") || entryPath.hasSuffix("/")
            entries.append(ArchiveEntry(
                path: entryPath,
                isDirectory: isDir,
                uncompressedSize: size,
                dateString: formatZipDate(rawDate)
            ))
        }
        return entries
    }

    private func listTarEntries(_ url: URL) async throws -> [ArchiveEntry] {
        let output = try await runProcess(
            executable: "/usr/bin/tar",
            arguments: ["-tvf", url.path]
        )

        var entries: [ArchiveEntry] = []
        for rawLine in output.split(separator: "\n") {
            let line = String(rawLine)
            // BSD tar -tvf format: perms links user group size Mon DD HH:MM/YYYY path...
            let parts = line.split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 9 else { continue }
            let perms = String(parts[0])
            let size = Int64(parts[4]) ?? 0
            let dateStr = "\(parts[5]) \(parts[6]) \(parts[7])"
            let entryPath = String(parts[8])
            if entryPath.hasPrefix("._") || entryPath.contains("/._") { continue }
            let isDir = perms.hasPrefix("d") || entryPath.hasSuffix("/")
            entries.append(ArchiveEntry(
                path: entryPath,
                isDirectory: isDir,
                uncompressedSize: size,
                dateString: dateStr
            ))
        }
        return entries
    }

    private func formatZipDate(_ raw: String) -> String {
        // 20261224.113000 -> 2026-12-24 11:30
        guard raw.count >= 13 else { return raw }
        let chars = Array(raw)
        let y = String(chars[0..<4])
        let m = String(chars[4..<6])
        let d = String(chars[6..<8])
        let hh = String(chars[9..<11])
        let mm = String(chars[11..<13])
        return "\(y)-\(m)-\(d) \(hh):\(mm)"
    }

    // MARK: - Compress to ZIP

    func compressToZip(items: [URL], in directory: URL) async throws -> URL {
        guard !items.isEmpty else {
            throw ArchiveError.commandFailed("没有选中的文件。")
        }

        let baseName: String
        if items.count == 1 {
            let only = items[0]
            let stem = only.deletingPathExtension().lastPathComponent
            baseName = stem.isEmpty ? only.lastPathComponent : stem
        } else {
            baseName = "归档"
        }

        let destZip = FileSystemService.shared.uniqueDestinationURL(
            in: directory,
            baseName: baseName,
            fileExtension: "zip"
        )

        if items.count == 1 {
            _ = try await runProcess(
                executable: "/usr/bin/ditto",
                arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", items[0].path, destZip.path]
            )
        } else {
            // Use /usr/bin/zip from the parent directory so relative paths stay clean
            let relativeNames = items.map(\.lastPathComponent)
            _ = try await runProcess(
                executable: "/usr/bin/zip",
                arguments: ["-r", "-q", destZip.path] + relativeNames,
                workingDirectory: directory
            )
        }

        return destZip
    }

    // MARK: - Extract Archive

    func extract(archiveURL: URL, to destinationDirectory: URL, createSubfolder: Bool) async throws -> URL {
        guard isArchive(archiveURL) else {
            throw ArchiveError.unsupportedFormat
        }

        let targetDir: URL
        if createSubfolder {
            var stem = archiveURL.lastPathComponent
            for suffix in [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".txz", ".zip", ".tar", ".jar"] {
                if stem.lowercased().hasSuffix(suffix) {
                    stem = String(stem.dropLast(suffix.count))
                    break
                }
            }
            targetDir = FileSystemService.shared.uniqueDestinationURL(
                in: destinationDirectory,
                baseName: stem.isEmpty ? "解压结果" : stem
            )
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } else {
            targetDir = destinationDirectory
        }

        if isZipArchive(archiveURL) {
            _ = try await runProcess(
                executable: "/usr/bin/ditto",
                arguments: ["-x", "-k", archiveURL.path, targetDir.path]
            )
        } else {
            _ = try await runProcess(
                executable: "/usr/bin/tar",
                arguments: ["-xf", archiveURL.path, "-C", targetDir.path]
            )
        }

        return targetDir
    }

    /// Extracts a single entry to a temporary directory for QuickLook preview without unpacking the whole archive
    func extractSingleEntry(_ entryPath: String, from archiveURL: URL) async throws -> URL {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenPaneArchivePreview")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        if isZipArchive(archiveURL) {
            _ = try await runProcess(
                executable: "/usr/bin/unzip",
                arguments: ["-o", "-q", archiveURL.path, entryPath, "-d", tempRoot.path]
            )
        } else {
            _ = try await runProcess(
                executable: "/usr/bin/tar",
                arguments: ["-xf", archiveURL.path, "-C", tempRoot.path, entryPath]
            )
        }

        return tempRoot.appendingPathComponent(entryPath)
    }

    // MARK: - Process Runner

    private func runProcess(
        executable: String,
        arguments: [String],
        workingDirectory: URL? = nil
    ) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            if let cwd = workingDirectory {
                process.currentDirectoryURL = cwd
            }

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let stdout = String(data: outData, encoding: .utf8) ?? ""
            let stderr = String(data: errData, encoding: .utf8) ?? ""

            if process.terminationStatus != 0 {
                throw ArchiveError.commandFailed(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return stdout
        }.value
    }
}
