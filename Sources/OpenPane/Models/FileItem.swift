import Foundation
import AppKit
import UniformTypeIdentifiers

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

        return FileItem(
            url: url,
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
