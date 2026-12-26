import Foundation
import AppKit
import UniformTypeIdentifiers

extension URL {
    /// Resolves macOS file-reference URLs (`file:///.file/id=...`) produced by NSPasteboard / NSItemProvider
    /// into real filesystem path URLs and normalizes trailing-slash differences so Set/equality checks always match.
    var resolvedFileURL: URL {
        let pathURL = (self as NSURL).filePathURL ?? self
        return URL(fileURLWithPath: pathURL.standardizedFileURL.path, isDirectory: false)
    }
}

struct FileItem: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let isHidden: Bool
    let isSymbolicLink: Bool
    let size: Int64
    let modificationDate: Date?
    let creationDate: Date?
    let typeDescription: String
    let fileExtension: String

    var id: URL { url }

    /// Folders that should be navigated into (excludes .app bundles & packages)
    var isNavigableFolder: Bool {
        isDirectory && !isPackage
    }

    var formattedSize: String {
        if isNavigableFolder {
            return "--"
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String {
        guard let date = modificationDate else { return "--" }
        return FileItem.dateFormatter.string(from: date)
    }

    var formattedCreationDate: String {
        guard let date = creationDate else { return "--" }
        return FileItem.dateFormatter.string(from: date)
    }

    var displayExtension: String {
        if isNavigableFolder { return "--" }
        return fileExtension.isEmpty ? "--" : ".\(fileExtension)"
    }

    func relativeParentPath(from root: URL) -> String {
        let rootPath = root.standardizedFileURL.path
        let parentPath = url.standardizedFileURL.deletingLastPathComponent().path
        if parentPath == rootPath {
            return "当前目录"
        }
        let prefix = rootPath.hasSuffix("/") ? rootPath : (rootPath + "/")
        if parentPath.hasPrefix(prefix) {
            return String(parentPath.dropFirst(prefix.count))
        }
        return parentPath
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    static func from(url: URL) -> FileItem? {
        let coreKeys: Set<URLResourceKey> = [
            .nameKey,
            .isDirectoryKey,
            .isPackageKey,
            .isHiddenKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .creationDateKey
        ]

        guard let values = try? url.resourceValues(forKeys: coreKeys) else {
            return nil
        }

        let name = values.name ?? url.lastPathComponent
        let isDir = values.isDirectory ?? false
        let isPkg = values.isPackage ?? false
        let isHidden = (values.isHidden ?? false) || name.hasPrefix(".")
        let isSymlink = values.isSymbolicLink ?? false
        let size = Int64(values.fileSize ?? 0)
        let modDate = values.contentModificationDate
        let createDate = values.creationDate
        let localizedType = (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]).localizedTypeDescription)
            ?? (!isDir && !url.pathExtension.isEmpty ? UTType(filenameExtension: url.pathExtension)?.localizedDescription : nil)
        let typeDesc = localizedType ?? (isDir ? "Folder" : "Document")

        let normalizedURL = url.resolvedFileURL
        return FileItem(
            url: normalizedURL,
            name: name,
            isDirectory: isDir,
            isPackage: isPkg,
            isHidden: isHidden,
            isSymbolicLink: isSymlink,
            size: size,
            modificationDate: modDate,
            creationDate: createDate,
            typeDescription: typeDesc,
            fileExtension: url.pathExtension.lowercased()
        )
    }
}

struct VolumeInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let totalCapacity: Int64
    let availableCapacity: Int64
    let isRemovable: Bool
    let isInternal: Bool

    var id: URL { url }

    var usedFraction: Double {
        guard totalCapacity > 0 else { return 0 }
        let used = max(0, totalCapacity - availableCapacity)
        return Double(used) / Double(totalCapacity)
    }

    var formattedAvailable: String {
        ByteCountFormatter.string(fromByteCount: availableCapacity, countStyle: .file)
    }

    var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: totalCapacity, countStyle: .file)
    }
}
