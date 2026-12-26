import Foundation
import AppKit

enum FileSystemError: LocalizedError {
    case invalidName
    case destinationExists(String)
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidName:
            return "文件名无效，不能包含斜杠 (/) 或为空。"
        case .destinationExists(let name):
            return "目标位置已存在名为「\(name)」的项目。"
        case .operationFailed(let detail):
            return detail
        }
    }
}

final class FileSystemService {
    static let shared = FileSystemService()

    private let iconCache = NSCache<NSString, NSImage>()

    private init() {
        iconCache.countLimit = 1000
    }

    func icon(for url: URL, size: CGFloat = 18) -> NSImage {
        let key = "\(url.path)#\(Int(size))" as NSString
        if let cached = iconCache.object(forKey: key) {
            return cached
        }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: size, height: size)
        iconCache.setObject(img, forKey: key)
        return img
    }

    func invalidateIconCache(for url: URL) {
        for size in [16, 18, 20, 48, 64] {
            iconCache.removeObject(forKey: "\(url.path)#\(size)" as NSString)
        }
    }

    // MARK: - Directory Listing

    func listDirectory(
        at url: URL,
        showHidden: Bool,
        sortField: SortField,
        ascending: Bool,
        foldersOnTop: Bool
    ) async throws -> [FileItem] {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let keys: [URLResourceKey] = [
                .nameKey,
                .isDirectoryKey,
                .isPackageKey,
                .isHiddenKey,
                .isSymbolicLinkKey,
                .fileSizeKey,
                .contentModificationDateKey,
                .creationDateKey,
                .localizedTypeDescriptionKey
            ]

            let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
            let urls = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: options
            )

            var items: [FileItem] = []
            items.reserveCapacity(urls.count)
            for childURL in urls {
                if let item = FileItem.from(url: childURL) {
                    if !showHidden && item.isHidden { continue }
                    items.append(item)
                }
            }

            return Self.sort(
                items,
                by: sortField,
                ascending: ascending,
                foldersOnTop: foldersOnTop
            )
        }.value
    }

    func listSubfolders(at url: URL, showHidden: Bool) async -> [FileItem] {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            let keys: [URLResourceKey] = [
                .nameKey,
                .isDirectoryKey,
                .isPackageKey,
                .isHiddenKey,
                .isSymbolicLinkKey
            ]
            let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
            guard let urls = try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: keys,
                options: options
            ) else {
                return []
            }

            var folders: [FileItem] = []
            for childURL in urls {
                if let item = FileItem.from(url: childURL), item.isNavigableFolder {
                    if !showHidden && item.isHidden { continue }
                    folders.append(item)
                }
            }

            return folders.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }.value
    }

    func searchRecursively(
        in rootURL: URL,
        query: String,
        showHidden: Bool,
        maxResults: Int = 1000
    ) async -> [FileItem] {
        let parsed = SearchQuery.parse(query)
        guard !parsed.isEmpty else { return [] }

        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let options: FileManager.DirectoryEnumerationOptions = showHidden
                ? [.skipsPackageDescendants]
                : [.skipsHiddenFiles, .skipsPackageDescendants]

            guard let enumerator = fm.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [
                    .nameKey,
                    .isDirectoryKey,
                    .isPackageKey,
                    .isHiddenKey,
                    .fileSizeKey,
                    .contentModificationDateKey
                ],
                options: options
            ) else {
                return []
            }

            var matches: [FileItem] = []
            let now = Date()

            while let next = enumerator.nextObject() as? URL {
                if Task.isCancelled { break }
                guard let item = FileItem.from(url: next) else { continue }
                if !parsed.matchesMetadata(item, now: now) { continue }
                if parsed.requiresContentSearch && !parsed.matchesContent(of: item) { continue }
                matches.append(item)
                if matches.count >= maxResults { break }
            }
            return matches
        }.value
    }

    static func sort(
        _ items: [FileItem],
        by field: SortField,
        ascending: Bool,
        foldersOnTop: Bool
    ) -> [FileItem] {
        items.sorted { lhs, rhs in
            if foldersOnTop && lhs.isNavigableFolder != rhs.isNavigableFolder {
                return lhs.isNavigableFolder && !rhs.isNavigableFolder
            }

            let comparison: ComparisonResult
            switch field {
            case .name:
                comparison = lhs.name.localizedStandardCompare(rhs.name)
            case .dateModified:
                let d1 = lhs.modificationDate ?? .distantPast
                let d2 = rhs.modificationDate ?? .distantPast
                if d1 == d2 {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = d1 < d2 ? .orderedAscending : .orderedDescending
                }
            case .dateCreated:
                let d1 = lhs.creationDate ?? .distantPast
                let d2 = rhs.creationDate ?? .distantPast
                if d1 == d2 {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = d1 < d2 ? .orderedAscending : .orderedDescending
                }
            case .size:
                if lhs.size == rhs.size {
                    comparison = lhs.name.localizedStandardCompare(rhs.name)
                } else {
                    comparison = lhs.size < rhs.size ? .orderedAscending : .orderedDescending
                }
            case .kind:
                let kindCmp = lhs.typeDescription.localizedStandardCompare(rhs.typeDescription)
                comparison = kindCmp == .orderedSame
                    ? lhs.name.localizedStandardCompare(rhs.name)
                    : kindCmp
            case .fileExtension:
                let extCmp = lhs.fileExtension.localizedStandardCompare(rhs.fileExtension)
                comparison = extCmp == .orderedSame
                    ? lhs.name.localizedStandardCompare(rhs.name)
                    : extCmp
            }

            return ascending
                ? (comparison == .orderedAscending)
                : (comparison == .orderedDescending)
        }
    }

    // MARK: - Volumes

    func mountedVolumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeIsBrowsableKey
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let name = values.volumeName ?? url.lastPathComponent
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let available = values.volumeAvailableCapacityForImportantUsage
                ?? Int64(values.volumeAvailableCapacity ?? 0)
            return VolumeInfo(
                url: url,
                name: name,
                totalCapacity: total,
                availableCapacity: available,
                isRemovable: values.volumeIsRemovable ?? false,
                isInternal: values.volumeIsInternal ?? true
            )
        }
    }

    // MARK: - File Mutations

    func uniqueDestinationURL(in directory: URL, baseName: String, fileExtension: String? = nil) -> URL {
        let fm = FileManager.default
        func makeURL(index: Int) -> URL {
            let suffix = index == 0 ? "" : " \(index + 1)"
            let filename: String
            if let ext = fileExtension, !ext.isEmpty {
                filename = "\(baseName)\(suffix).\(ext)"
            } else {
                filename = "\(baseName)\(suffix)"
            }
            return directory.appendingPathComponent(filename)
        }

        var idx = 0
        var candidate = makeURL(index: idx)
        while fm.fileExists(atPath: candidate.path) {
            idx += 1
            candidate = makeURL(index: idx)
        }
        return candidate
    }

    func uniqueCopyDestinationURL(for source: URL, in directory: URL) -> URL {
        let fm = FileManager.default
        let originalTarget = directory.appendingPathComponent(source.lastPathComponent)
        if !fm.fileExists(atPath: originalTarget.path) {
            return originalTarget
        }

        let isDir = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let isPkg = (try? source.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        let ext = (isDir && !isPkg) ? "" : source.pathExtension
        let stem = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent

        var index = 1
        while true {
            let copySuffix = index == 1 ? " 副本" : " 副本 \(index)"
            let name = ext.isEmpty ? "\(stem)\(copySuffix)" : "\(stem)\(copySuffix).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            index += 1
        }
    }

    func createFolder(in directory: URL, preferredName: String = "新建文件夹") throws -> URL {
        let target = uniqueDestinationURL(in: directory, baseName: preferredName)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        return target
    }

    func createFile(in directory: URL, template: NewFileTemplate) throws -> URL {
        let target = uniqueDestinationURL(
            in: directory,
            baseName: template.defaultBaseName,
            fileExtension: template.rawValue
        )
        let data = template.initialContent.data(using: .utf8) ?? Data()
        FileManager.default.createFile(atPath: target.path, contents: data)
        if template == .shell {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        }
        return target
    }

    func createCustomFile(in directory: URL, name: String) throws -> URL {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw FileSystemError.invalidName
        }
        let target = directory.appendingPathComponent(trimmed)
        if FileManager.default.fileExists(atPath: target.path) {
            throw FileSystemError.destinationExists(trimmed)
        }
        FileManager.default.createFile(atPath: target.path, contents: Data())
        return target
    }

    func rename(itemAt url: URL, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            throw FileSystemError.invalidName
        }
        let destination = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        if destination.standardizedFileURL == url.standardizedFileURL {
            return url
        }
        let fm = FileManager.default
        // Allow case-only renames on case-insensitive APFS
        let isCaseOnlyChange = url.lastPathComponent.lowercased() == trimmed.lowercased()
        if !isCaseOnlyChange && fm.fileExists(atPath: destination.path) {
            throw FileSystemError.destinationExists(trimmed)
        }
        try fm.moveItem(at: url, to: destination)
        invalidateIconCache(for: url)
        return destination
    }

    func copyItems(_ sources: [URL], to directory: URL) throws -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        for src in sources {
            // Prevent copying a folder into itself
            if directory.standardizedFileURL.path.hasPrefix(src.standardizedFileURL.path + "/") {
                throw FileSystemError.operationFailed("不能将文件夹复制到其自身内部。")
            }
            let dest = uniqueCopyDestinationURL(for: src, in: directory)
            try fm.copyItem(at: src, to: dest)
            results.append(dest)
        }
        return results
    }

    func moveItems(_ sources: [URL], to directory: URL) throws -> [(from: URL, to: URL)] {
        let fm = FileManager.default
        var moved: [(URL, URL)] = []
        for src in sources {
            let standardizedSrc = src.standardizedFileURL
            let standardizedDir = directory.standardizedFileURL
            if standardizedSrc.deletingLastPathComponent() == standardizedDir {
                continue
            }
            if standardizedDir.path == standardizedSrc.path ||
                standardizedDir.path.hasPrefix(standardizedSrc.path + "/") {
                throw FileSystemError.operationFailed("不能将文件夹移动到其自身内部。")
            }
            let dest = uniqueCopyDestinationURL(for: src, in: directory)
            try fm.moveItem(at: src, to: dest)
            invalidateIconCache(for: src)
            moved.append((src, dest))
        }
        return moved
    }

    func duplicateItems(_ sources: [URL]) throws -> [URL] {
        var created: [URL] = []
        for src in sources {
            let parent = src.deletingLastPathComponent()
            let dest = uniqueCopyDestinationURL(for: src, in: parent)
            try FileManager.default.copyItem(at: src, to: dest)
            created.append(dest)
        }
        return created
    }

    func trashItems(_ urls: [URL]) throws -> [(original: URL, trashed: URL)] {
        let fm = FileManager.default
        var trashed: [(URL, URL)] = []
        for url in urls {
            var resultingURL: NSURL?
            try fm.trashItem(at: url, resultingItemURL: &resultingURL)
            invalidateIconCache(for: url)
            if let finalURL = resultingURL as URL? {
                trashed.append((url, finalURL))
            }
        }
        return trashed
    }

    func permanentlyDeleteItems(_ urls: [URL]) async throws -> Int {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var deleted = 0
            for url in urls {
                guard fm.fileExists(atPath: url.path) else { continue }
                try fm.removeItem(at: url)
                deleted += 1
            }
            return deleted
        }.value
    }

    func calculateCombinedSize(of urls: [URL]) async -> (bytes: Int64, fileCount: Int, folderCount: Int) {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            var totalBytes: Int64 = 0
            var files = 0
            var folders = 0

            for url in urls {
                if Task.isCancelled { break }
                guard let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey]) else {
                    continue
                }
                let isDir = vals.isDirectory ?? false
                let isPkg = vals.isPackage ?? false
                if isDir && !isPkg {
                    folders += 1
                    if let enumerator = fm.enumerator(
                        at: url,
                        includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isDirectoryKey, .isPackageKey],
                        options: [.skipsPackageDescendants]
                    ) {
                        while let child = enumerator.nextObject() as? URL {
                            if Task.isCancelled { break }
                            if let cv = try? child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isDirectoryKey, .isPackageKey]) {
                                if cv.isDirectory == true && cv.isPackage != true {
                                    folders += 1
                                } else if cv.isRegularFile == true {
                                    totalBytes += Int64(cv.fileSize ?? 0)
                                    files += 1
                                }
                            }
                        }
                    }
                } else {
                    files += 1
                    totalBytes += Int64(vals.fileSize ?? 0)
                }
            }
            return (totalBytes, files, folders)
        }.value
    }

    // MARK: - Attributes & Permissions

    func fileAttributesInfo(for url: URL) -> (isHidden: Bool, isLocked: Bool, posixMode: Int) {
        let vals = try? url.resourceValues(forKeys: [.isHiddenKey, .isUserImmutableKey])
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let posix = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
        return (
            isHidden: vals?.isHidden ?? url.lastPathComponent.hasPrefix("."),
            isLocked: vals?.isUserImmutable ?? false,
            posixMode: posix & 0o777
        )
    }

    func setHidden(_ hidden: Bool, for urls: [URL]) throws {
        for var url in urls {
            var values = URLResourceValues()
            values.isHidden = hidden
            try url.setResourceValues(values)
        }
    }

    func setLocked(_ locked: Bool, for urls: [URL]) throws {
        for var url in urls {
            var values = URLResourceValues()
            values.isUserImmutable = locked
            try url.setResourceValues(values)
        }
    }

    func setPosixPermissions(_ mode: Int, for urls: [URL]) throws {
        let fm = FileManager.default
        let masked = mode & 0o777
        for url in urls {
            try fm.setAttributes([.posixPermissions: masked], ofItemAtPath: url.path)
        }
    }

    func calculateDirectorySize(at url: URL) async -> (bytes: Int64, itemCount: Int) {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            guard let enumerator = fm.enumerator(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                options: [.skipsPackageDescendants]
            ) else {
                return (0, 0)
            }
            var total: Int64 = 0
            var count = 0
            while let fileURL = enumerator.nextObject() as? URL {
                if Task.isCancelled { break }
                if let vals = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   vals.isRegularFile == true {
                    total += Int64(vals.fileSize ?? 0)
                    count += 1
                }
            }
            return (total, count)
        }.value
    }

    func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let v1 = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let v2 = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        if let v1, let v2 {
            return v1.isEqual(v2)
        }
        return true
    }
}
