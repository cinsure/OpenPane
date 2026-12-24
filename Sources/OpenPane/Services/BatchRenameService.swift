import Foundation

enum BatchRenameMode: String, CaseIterable, Identifiable {
    case replace = "查找替换"
    case affix = "添加前后缀"
    case sequence = "编号序列"
    case transformCase = "大小写转换"

    var id: String { rawValue }
}

enum CaseTransformStyle: String, CaseIterable, Identifiable {
    case lower = "全小写 (abc)"
    case upper = "全大写 (ABC)"
    case title = "首字母大写 (Abc Def)"
    case snake = "下划线 (abc_def)"
    case kebab = "短横线 (abc-def)"

    var id: String { rawValue }
}

struct BatchRenameConfig {
    var mode: BatchRenameMode = .replace

    // Replace
    var findText: String = ""
    var replaceText: String = ""
    var useRegex: Bool = false
    var caseSensitive: Bool = false

    // Affix
    var prefix: String = ""
    var suffix: String = ""

    // Sequence
    var baseName: String = "File"
    var startIndex: Int = 1
    var paddingDigits: Int = 3
    var separator: String = "_"
    var keepOriginalName: Bool = false

    // Case
    var caseStyle: CaseTransformStyle = .lower

    // Common
    var preserveExtension: Bool = true
}

struct BatchRenamePreviewRow: Identifiable {
    let id: URL
    let item: FileItem
    let newName: String
    let hasConflict: Bool

    var isChanged: Bool {
        newName != item.name
    }
}

enum BatchRenameService {
    static func preview(items: [FileItem], config: BatchRenameConfig) -> [BatchRenamePreviewRow] {
        var proposed: [(FileItem, String)] = []
        proposed.reserveCapacity(items.count)

        for (offset, item) in items.enumerated() {
            let newName = computeNewName(for: item, index: offset, config: config)
            proposed.append((item, newName))
        }

        // Detect collisions among target names (case-insensitive for APFS safety)
        var nameCounts: [String: Int] = [:]
        for (item, newName) in proposed {
            let key = item.url.deletingLastPathComponent().path + "/" + newName.lowercased()
            nameCounts[key, default: 0] += 1
        }

        let sourceSet = Set(items.map { $0.url.standardizedFileURL.path.lowercased() })

        return proposed.map { item, newName in
            let sanitized = newName.trimmingCharacters(in: .whitespacesAndNewlines)
            let invalid = sanitized.isEmpty || sanitized.contains("/")
            let parent = item.url.deletingLastPathComponent()
            let key = parent.path + "/" + sanitized.lowercased()
            let duplicateInBatch = (nameCounts[key] ?? 0) > 1

            let destPath = parent.appendingPathComponent(sanitized).standardizedFileURL.path
            let existsOutsideBatch = !sourceSet.contains(destPath.lowercased())
                && FileManager.default.fileExists(atPath: destPath)

            return BatchRenamePreviewRow(
                id: item.url,
                item: item,
                newName: sanitized,
                hasConflict: invalid || duplicateInBatch || existsOutsideBatch
            )
        }
    }

    static func execute(rows: [BatchRenamePreviewRow]) throws -> [(from: URL, to: URL)] {
        let active = rows.filter { $0.isChanged }
        guard !active.isEmpty else { return [] }
        if let conflict = active.first(where: \.hasConflict) {
            throw FileSystemError.destinationExists(conflict.newName)
        }

        let fm = FileManager.default
        // Two-phase rename via temp UUID names to safely handle swap/cycle renames (e.g., a->b, b->a)
        var staged: [(original: URL, temp: URL, final: URL)] = []

        do {
            for row in active {
                let parent = row.item.url.deletingLastPathComponent()
                let tempURL = parent.appendingPathComponent(".openpane_rename_\(UUID().uuidString)")
                let finalURL = parent.appendingPathComponent(row.newName)
                try fm.moveItem(at: row.item.url, to: tempURL)
                staged.append((row.item.url, tempURL, finalURL))
            }

            var completed: [(from: URL, to: URL)] = []
            for entry in staged {
                try fm.moveItem(at: entry.temp, to: entry.final)
                FileSystemService.shared.invalidateIconCache(for: entry.original)
                completed.append((entry.original, entry.final))
            }
            return completed
        } catch {
            // Best-effort rollback of any staged items
            for entry in staged.reversed() {
                if fm.fileExists(atPath: entry.temp.path) {
                    try? fm.moveItem(at: entry.temp, to: entry.original)
                }
            }
            throw error
        }
    }

    private static func computeNewName(for item: FileItem, index: Int, config: BatchRenameConfig) -> String {
        let shouldSplitExt = config.preserveExtension && !item.isNavigableFolder && !item.fileExtension.isEmpty
        let stem = shouldSplitExt
            ? (item.name as NSString).deletingPathExtension
            : item.name
        let ext = shouldSplitExt ? ".\(item.url.pathExtension)" : ""

        let transformedStem: String
        switch config.mode {
        case .replace:
            guard !config.findText.isEmpty else { return item.name }
            var options: String.CompareOptions = []
            if config.useRegex { options.insert(.regularExpression) }
            if !config.caseSensitive { options.insert(.caseInsensitive) }
            transformedStem = stem.replacingOccurrences(of: config.findText, with: config.replaceText, options: options)

        case .affix:
            transformedStem = "\(config.prefix)\(stem)\(config.suffix)"

        case .sequence:
            let num = config.startIndex + index
            let digits = max(1, min(config.paddingDigits, 8))
            let padded = String(format: "%0\(digits)d", num)
            if config.keepOriginalName {
                transformedStem = "\(stem)\(config.separator)\(padded)"
            } else {
                let base = config.baseName.isEmpty ? "File" : config.baseName
                transformedStem = "\(base)\(config.separator)\(padded)"
            }

        case .transformCase:
            switch config.caseStyle {
            case .lower:
                transformedStem = stem.lowercased()
            case .upper:
                transformedStem = stem.uppercased()
            case .title:
                transformedStem = stem.localizedCapitalized
            case .snake:
                transformedStem = stem
                    .replacingOccurrences(of: "[^a-zA-Z0-9\\u{4e00}-\\u{9fff}]+", with: "_", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
                    .lowercased()
            case .kebab:
                transformedStem = stem
                    .replacingOccurrences(of: "[^a-zA-Z0-9\\u{4e00}-\\u{9fff}]+", with: "-", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                    .lowercased()
            }
        }

        return transformedStem + ext
    }
}
