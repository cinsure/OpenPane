import Foundation

enum TransferOperationKind: String, Sendable {
    case copy
    case move

    var title: String {
        switch self {
        case .copy: return "正在复制"
        case .move: return "正在移动"
        }
    }
}

enum ConflictDecision: Equatable, Sendable {
    case replace
    case skip
    case keepBoth
    case cancel
}

struct ConflictResolution: Equatable, Sendable {
    let decision: ConflictDecision
    let applyToAll: Bool
}

struct FileConflictInfo: Identifiable, Sendable {
    let id = UUID()
    let operation: TransferOperationKind
    let sourceURL: URL
    let destinationURL: URL
    let sourceSize: Int64
    let destinationSize: Int64
    let sourceDate: Date?
    let destinationDate: Date?
    let isDirectory: Bool
    let remainingItems: Int

    var itemName: String {
        sourceURL.lastPathComponent
    }
}

struct TransferProgressSnapshot: Identifiable, Sendable {
    let id: UUID
    let operation: TransferOperationKind
    let destinationName: String
    let currentItemName: String
    let completedItems: Int
    let totalItems: Int
    let completedBytes: Int64
    let totalBytes: Int64
    let bytesPerSecond: Double
    let isPaused: Bool

    var fractionCompleted: Double {
        if totalBytes > 0 {
            return min(1.0, max(0.0, Double(completedBytes) / Double(totalBytes)))
        }
        guard totalItems > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completedItems) / Double(totalItems)))
    }

    var estimatedSecondsRemaining: TimeInterval? {
        guard !isPaused, bytesPerSecond > 1024, totalBytes > completedBytes else { return nil }
        return Double(totalBytes - completedBytes) / bytesPerSecond
    }
}

final class TransferControl: @unchecked Sendable {
    private let lock = NSLock()
    private var _isPaused = false
    private var _isCancelled = false

    var isPaused: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isPaused
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isCancelled
    }

    func setPaused(_ paused: Bool) {
        lock.lock()
        _isPaused = paused
        lock.unlock()
    }

    func togglePause() -> Bool {
        lock.lock()
        _isPaused.toggle()
        let next = _isPaused
        lock.unlock()
        return next
    }

    func cancel() {
        lock.lock()
        _isCancelled = true
        _isPaused = false
        lock.unlock()
    }
}

struct TransferResult: Sendable {
    let createdURLs: [URL]
    let movedPairs: [(from: URL, to: URL)]
    let skippedCount: Int
    let wasCancelled: Bool
}

final class TransferService: @unchecked Sendable {
    static let shared = TransferService()

    private init() {}

    func executeTransfer(
        id: UUID = UUID(),
        sources: [URL],
        to destinationDirectory: URL,
        operation: TransferOperationKind,
        control: TransferControl = TransferControl(),
        onProgress: @escaping @Sendable (TransferProgressSnapshot) -> Void,
        onConflict: @escaping @Sendable (FileConflictInfo) async -> ConflictResolution
    ) async throws -> TransferResult {
        let resolvedSources = sources.map(\.resolvedFileURL)
        let stdDestDir = destinationDirectory.resolvedFileURL
        let destName = stdDestDir.path == "/" ? "Macintosh HD" : stdDestDir.lastPathComponent

        // Validate self-containment up front
        for src in resolvedSources {
            if stdDestDir.path == src.path || stdDestDir.path.hasPrefix(src.path + "/") {
                let verb = operation == .copy ? "复制" : "移动"
                throw FileSystemError.operationFailed("不能将文件夹\(verb)到其自身内部。")
            }
        }

        // Pre-scan total bytes off the main actor
        let totalBytes = await Task.detached(priority: .userInitiated) {
            Self.estimateTotalBytes(for: resolvedSources)
        }.value

        var createdURLs: [URL] = []
        var movedPairs: [(from: URL, to: URL)] = []
        var skippedCount = 0
        var rememberedDecision: ConflictDecision?

        final class ProgressTracker: @unchecked Sendable {
            private let lock = NSLock()
            let id: UUID
            let operation: TransferOperationKind
            let destName: String
            let totalItems: Int
            let totalBytes: Int64
            let startTime = Date()
            let control: TransferControl
            let onProgress: @Sendable (TransferProgressSnapshot) -> Void
            private var completedBytes: Int64 = 0
            private var completedItems: Int = 0
            private var lastEmit = Date.distantPast

            init(
                id: UUID,
                operation: TransferOperationKind,
                destName: String,
                totalItems: Int,
                totalBytes: Int64,
                control: TransferControl,
                onProgress: @escaping @Sendable (TransferProgressSnapshot) -> Void
            ) {
                self.id = id
                self.operation = operation
                self.destName = destName
                self.totalItems = totalItems
                self.totalBytes = totalBytes
                self.control = control
                self.onProgress = onProgress
            }

            func addBytes(_ delta: Int64, itemName: String, force: Bool = false) {
                lock.lock()
                completedBytes += delta
                let snap = buildSnapshotLocked(itemName: itemName, force: force)
                lock.unlock()
                if let snap { onProgress(snap) }
            }

            func incrementItems(itemName: String) {
                lock.lock()
                completedItems += 1
                let snap = buildSnapshotLocked(itemName: itemName, force: true)
                lock.unlock()
                if let snap { onProgress(snap) }
            }

            func emit(itemName: String, force: Bool = false) {
                lock.lock()
                let snap = buildSnapshotLocked(itemName: itemName, force: force)
                lock.unlock()
                if let snap { onProgress(snap) }
            }

            private func buildSnapshotLocked(itemName: String, force: Bool) -> TransferProgressSnapshot? {
                let now = Date()
                if !force && now.timeIntervalSince(lastEmit) < 0.06 {
                    return nil
                }
                lastEmit = now
                let elapsed = max(0.05, now.timeIntervalSince(startTime))
                let speed = Double(completedBytes) / elapsed
                return TransferProgressSnapshot(
                    id: id,
                    operation: operation,
                    destinationName: destName,
                    currentItemName: itemName,
                    completedItems: completedItems,
                    totalItems: totalItems,
                    completedBytes: completedBytes,
                    totalBytes: totalBytes,
                    bytesPerSecond: speed,
                    isPaused: control.isPaused
                )
            }
        }

        let tracker = ProgressTracker(
            id: id,
            operation: operation,
            destName: destName,
            totalItems: resolvedSources.count,
            totalBytes: totalBytes,
            control: control,
            onProgress: onProgress
        )

        @Sendable func waitWhilePaused(itemName: String) async {
            var notifiedPause = false
            while control.isPaused && !control.isCancelled {
                if !notifiedPause {
                    tracker.emit(itemName: itemName, force: true)
                    notifiedPause = true
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            if notifiedPause && !control.isCancelled {
                tracker.emit(itemName: itemName, force: true)
            }
        }

        tracker.emit(itemName: resolvedSources.first?.lastPathComponent ?? "", force: true)

        for (index, src) in resolvedSources.enumerated() {
            let name = src.lastPathComponent
            await waitWhilePaused(itemName: name)
            if control.isCancelled {
                return TransferResult(
                    createdURLs: createdURLs,
                    movedPairs: movedPairs,
                    skippedCount: skippedCount,
                    wasCancelled: true
                )
            }

            let fm = FileManager.default
            guard fm.fileExists(atPath: src.path) else {
                skippedCount += 1
                tracker.incrementItems(itemName: name)
                continue
            }

            // Moving into the exact same parent directory is a no-op
            if operation == .move && src.deletingLastPathComponent().resolvedFileURL == stdDestDir {
                tracker.incrementItems(itemName: name)
                continue
            }

            var targetURL = stdDestDir.appendingPathComponent(name).resolvedFileURL
            let isSameLocationCopy = (operation == .copy && targetURL == src)

            if isSameLocationCopy {
                // Pasting a copy into the exact same folder naturally creates "xxx 副本" without asking
                targetURL = FileSystemService.shared.uniqueCopyDestinationURL(for: src, in: stdDestDir).resolvedFileURL
            } else if fm.fileExists(atPath: targetURL.path) {
                let decision: ConflictDecision
                if let remembered = rememberedDecision {
                    decision = remembered
                } else {
                    let info = Self.makeConflictInfo(
                        operation: operation,
                        source: src,
                        destination: targetURL,
                        remaining: max(0, resolvedSources.count - index - 1)
                    )
                    let resolution = await onConflict(info)
                    if resolution.applyToAll && resolution.decision != .cancel {
                        rememberedDecision = resolution.decision
                    }
                    decision = resolution.decision
                }

                switch decision {
                case .cancel:
                    return TransferResult(
                        createdURLs: createdURLs,
                        movedPairs: movedPairs,
                        skippedCount: skippedCount,
                        wasCancelled: true
                    )
                case .skip:
                    skippedCount += 1
                    tracker.addBytes(Self.estimateTotalBytes(for: [src]), itemName: name, force: false)
                    tracker.incrementItems(itemName: name)
                    continue
                case .keepBoth:
                    targetURL = FileSystemService.shared.uniqueCopyDestinationURL(for: src, in: stdDestDir)
                case .replace:
                    // Move overwritten target to Trash safely if possible, else remove
                    var trashedOut: NSURL?
                    if (try? fm.trashItem(at: targetURL, resultingItemURL: &trashedOut)) == nil {
                        try fm.removeItem(at: targetURL)
                    }
                }
            }

            tracker.emit(itemName: name, force: true)

            let sameVol = FileSystemService.shared.sameVolume(src, stdDestDir)

            if operation == .move && sameVol {
                let itemBytes = Self.estimateTotalBytes(for: [src])
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.moveItem(at: src, to: targetURL)
                }.value
                FileSystemService.shared.invalidateIconCache(for: src)
                tracker.addBytes(itemBytes, itemName: name, force: false)
                movedPairs.append((src, targetURL))
            } else {
                let copySucceeded = try await Self.copyItemChunked(
                    from: src,
                    to: targetURL,
                    control: control,
                    onBytesCopied: { delta in
                        tracker.addBytes(delta, itemName: name, force: false)
                    },
                    onPauseCheck: {
                        await waitWhilePaused(itemName: name)
                    }
                )

                if !copySucceeded {
                    // Clean up partial target on cancellation
                    try? FileManager.default.removeItem(at: targetURL)
                    return TransferResult(
                        createdURLs: createdURLs,
                        movedPairs: movedPairs,
                        skippedCount: skippedCount,
                        wasCancelled: true
                    )
                }

                if operation == .move {
                    try await Task.detached(priority: .userInitiated) {
                        try FileManager.default.removeItem(at: src)
                    }.value
                    FileSystemService.shared.invalidateIconCache(for: src)
                    movedPairs.append((src, targetURL))
                } else {
                    createdURLs.append(targetURL)
                }
            }

            tracker.incrementItems(itemName: name)
        }

        return TransferResult(
            createdURLs: createdURLs,
            movedPairs: movedPairs,
            skippedCount: skippedCount,
            wasCancelled: false
        )
    }

    // MARK: - Chunked Copy Implementation

    private static func copyItemChunked(
        from source: URL,
        to destination: URL,
        control: TransferControl,
        onBytesCopied: @escaping @Sendable (Int64) -> Void,
        onPauseCheck: @escaping @Sendable () async -> Void
    ) async throws -> Bool {
        let fm = FileManager.default
        let vals = try? source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])

        if vals?.isSymbolicLink == true {
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.copyItem(at: source, to: destination)
            }.value
            return true
        }

        if vals?.isDirectory == true {
            try await Task.detached(priority: .userInitiated) {
                let attrs = try? FileManager.default.attributesOfItem(atPath: source.path)
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true, attributes: nil)
                if let posix = attrs?[.posixPermissions] {
                    try? FileManager.default.setAttributes([.posixPermissions: posix], ofItemAtPath: destination.path)
                }
            }.value

            let children = try await Task.detached(priority: .userInitiated) {
                try FileManager.default.contentsOfDirectory(
                    at: source,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
                    options: []
                )
            }.value

            for child in children {
                await onPauseCheck()
                if control.isCancelled { return false }
                let childDest = destination.appendingPathComponent(child.lastPathComponent)
                let ok = try await copyItemChunked(
                    from: child,
                    to: childDest,
                    control: control,
                    onBytesCopied: onBytesCopied,
                    onPauseCheck: onPauseCheck
                )
                if !ok { return false }
            }
            return true
        }

        // Regular file: stream in 1 MB chunks so large files stay responsive, pausable, and cancellable
        let chunkSize = 1024 * 1024
        guard let reader = try? FileHandle(forReadingFrom: source) else {
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.copyItem(at: source, to: destination)
            }.value
            let size = Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            onBytesCopied(size)
            return true
        }
        defer { try? reader.close() }

        guard fm.createFile(atPath: destination.path, contents: nil, attributes: nil),
              let writer = try? FileHandle(forWritingTo: destination) else {
            throw FileSystemError.operationFailed("无法创建目标文件「\(destination.lastPathComponent)」。")
        }
        defer { try? writer.close() }

        while true {
            await onPauseCheck()
            if control.isCancelled {
                return false
            }

            let chunk = try await Task.detached(priority: .userInitiated) { () -> Data in
                if let data = try reader.read(upToCount: chunkSize) {
                    if !data.isEmpty {
                        try writer.write(contentsOf: data)
                    }
                    return data
                }
                return Data()
            }.value

            if chunk.isEmpty { break }
            onBytesCopied(Int64(chunk.count))
        }

        // Preserve modification date and POSIX permissions
        if let srcAttrs = try? fm.attributesOfItem(atPath: source.path) {
            var preserved: [FileAttributeKey: Any] = [:]
            if let modDate = srcAttrs[.modificationDate] { preserved[.modificationDate] = modDate }
            if let posix = srcAttrs[.posixPermissions] { preserved[.posixPermissions] = posix }
            if !preserved.isEmpty {
                try? fm.setAttributes(preserved, ofItemAtPath: destination.path)
            }
        }

        return true
    }

    private static func estimateTotalBytes(for urls: [URL]) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for url in urls {
            guard let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]) else {
                continue
            }
            if vals.isDirectory == true && vals.isSymbolicLink != true {
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                    options: []
                ) {
                    while let child = enumerator.nextObject() as? URL {
                        if let cv = try? child.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                           cv.isRegularFile == true {
                            total += Int64(cv.fileSize ?? 0)
                        }
                    }
                }
            } else {
                total += Int64(vals.fileSize ?? 0)
            }
        }
        return total
    }

    private static func makeConflictInfo(
        operation: TransferOperationKind,
        source: URL,
        destination: URL,
        remaining: Int
    ) -> FileConflictInfo {
        let srcVals = try? source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey, .isPackageKey])
        let dstVals = try? destination.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let isDir = (srcVals?.isDirectory ?? false) && !(srcVals?.isPackage ?? false)
        return FileConflictInfo(
            operation: operation,
            sourceURL: source,
            destinationURL: destination,
            sourceSize: Int64(srcVals?.fileSize ?? 0),
            destinationSize: Int64(dstVals?.fileSize ?? 0),
            sourceDate: srcVals?.contentModificationDate,
            destinationDate: dstVals?.contentModificationDate,
            isDirectory: isDir,
            remainingItems: remaining
        )
    }
}
