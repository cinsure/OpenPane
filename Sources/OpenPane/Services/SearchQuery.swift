import Foundation

/// Structured search & filter query supporting Windows Explorer-like wildcards and filters:
/// - Plain terms: `report`, `"project notes"`
/// - Wildcards: `*.pdf`, `img_?.png`, `report_*.docx`
/// - Extensions: `ext:pdf`, `ext:png,jpg,webp`
/// - Types: `type:folder`, `type:file`, `type:image`, `type:video`, `type:audio`, `type:code`, `type:archive`, `type:doc`
/// - Size: `size:>10mb`, `size:<500kb`, `size:>=1gb`
/// - Date: `date:today`, `date:7d`, `date:30d`, `date:>2026-01-01`, `date:<2026-06-01`
/// - Text content: `content:keyword`
struct SearchQuery: Equatable, Sendable {
    enum ComparisonOp: Equatable, Sendable {
        case greaterThan
        case greaterOrEqual
        case lessThan
        case lessOrEqual
        case equal
    }

    struct SizeFilter: Equatable, Sendable {
        let op: ComparisonOp
        let bytes: Int64
    }

    enum DateFilter: Equatable, Sendable {
        case today
        case withinDays(Int)
        case after(Date)
        case before(Date)
    }

    enum TypeCategory: String, CaseIterable, Equatable, Sendable {
        case folder
        case file
        case image
        case video
        case audio
        case code
        case archive
        case doc
    }

    var namePatterns: [String] = []
    var extensions: Set<String> = []
    var typeCategories: [TypeCategory] = []
    var sizeFilters: [SizeFilter] = []
    var dateFilters: [DateFilter] = []
    var contentTerms: [String] = []

    var isEmpty: Bool {
        namePatterns.isEmpty &&
        extensions.isEmpty &&
        typeCategories.isEmpty &&
        sizeFilters.isEmpty &&
        dateFilters.isEmpty &&
        contentTerms.isEmpty
    }

    var requiresContentSearch: Bool {
        !contentTerms.isEmpty
    }

    static func parse(_ raw: String) -> SearchQuery {
        var query = SearchQuery()
        let tokens = tokenize(raw)

        for token in tokens {
            let lower = token.lowercased()
            if lower.hasPrefix("ext:") {
                let value = String(lower.dropFirst(4))
                let parts = value.split(separator: ",").map {
                    $0.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                }.filter { !$0.isEmpty }
                query.extensions.formUnion(parts)
            } else if lower.hasPrefix("type:") {
                let value = String(lower.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let cat = parseTypeCategory(value) {
                    query.typeCategories.append(cat)
                }
            } else if lower.hasPrefix("size:") {
                let value = String(lower.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let sf = parseSizeFilter(value) {
                    query.sizeFilters.append(sf)
                }
            } else if lower.hasPrefix("date:") {
                let value = String(lower.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let df = parseDateFilter(value) {
                    query.dateFilters.append(df)
                }
            } else if lower.hasPrefix("content:") {
                let value = String(token.dropFirst(8)).trimmingCharacters(in: .whitespaces)
                if !value.isEmpty {
                    query.contentTerms.append(value.lowercased())
                }
            } else if !token.isEmpty {
                query.namePatterns.append(lower)
            }
        }

        return query
    }

    func matchesMetadata(_ item: FileItem, now: Date = Date()) -> Bool {
        let lowerName = item.name.lowercased()

        // Name / wildcard patterns (all must match)
        for pattern in namePatterns {
            if pattern.contains("*") || pattern.contains("?") {
                if !Self.wildcardMatch(text: lowerName, pattern: pattern) {
                    return false
                }
            } else {
                if !lowerName.contains(pattern) {
                    return false
                }
            }
        }

        // Extension filter (OR across comma-separated extensions)
        if !extensions.isEmpty {
            if item.isNavigableFolder || !extensions.contains(item.fileExtension) {
                return false
            }
        }

        // Type category filter (OR across categories if multiple specified)
        if !typeCategories.isEmpty {
            let matchedAny = typeCategories.contains { Self.itemMatchesCategory(item, category: $0) }
            if !matchedAny { return false }
        }

        // Size filters (all must match; folders excluded when size filter is active)
        if !sizeFilters.isEmpty {
            if item.isNavigableFolder { return false }
            for sf in sizeFilters {
                switch sf.op {
                case .greaterThan: if !(item.size > sf.bytes) { return false }
                case .greaterOrEqual: if !(item.size >= sf.bytes) { return false }
                case .lessThan: if !(item.size < sf.bytes) { return false }
                case .lessOrEqual: if !(item.size <= sf.bytes) { return false }
                case .equal: if !(item.size == sf.bytes) { return false }
                }
            }
        }

        // Date filters (all must match)
        if !dateFilters.isEmpty {
            guard let modDate = item.modificationDate else { return false }
            let cal = Calendar.current
            for df in dateFilters {
                switch df {
                case .today:
                    if !cal.isDate(modDate, inSameDayAs: now) { return false }
                case .withinDays(let days):
                    guard let cutoff = cal.date(byAdding: .day, value: -days, to: now) else { continue }
                    if modDate < cutoff { return false }
                case .after(let date):
                    if modDate < date { return false }
                case .before(let date):
                    if modDate > date { return false }
                }
            }
        }

        return true
    }

    func matchesContent(of item: FileItem, maxBytesToRead: Int = 2 * 1024 * 1024) -> Bool {
        guard !contentTerms.isEmpty else { return true }
        guard !item.isNavigableFolder, item.size > 0 else { return false }
        guard let handle = try? FileHandle(forReadingFrom: item.url) else { return false }
        defer { try? handle.close() }

        let data = handle.readData(ofLength: maxBytesToRead)
        guard !data.isEmpty else { return false }
        // Skip binary files containing NUL bytes in the first 4 KB
        let sampleLen = min(data.count, 4096)
        if data.prefix(sampleLen).contains(0) {
            return false
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return false
        }
        let lowerText = text.lowercased()
        return contentTerms.allSatisfy { lowerText.contains($0) }
    }

    // MARK: - Helpers

    private static func tokenize(_ raw: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false

        for ch in raw {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch.isWhitespace && !inQuotes {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    static func wildcardMatch(text: String, pattern: String) -> Bool {
        let t = Array(text)
        let p = Array(pattern)
        var ti = 0
        var pi = 0
        var starIdx = -1
        var matchIdx = 0

        while ti < t.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == t[ti]) {
                ti += 1
                pi += 1
            } else if pi < p.count && p[pi] == "*" {
                starIdx = pi
                matchIdx = ti
                pi += 1
            } else if starIdx != -1 {
                pi = starIdx + 1
                matchIdx += 1
                ti = matchIdx
            } else {
                return false
            }
        }

        while pi < p.count && p[pi] == "*" {
            pi += 1
        }
        return pi == p.count
    }

    private static func parseTypeCategory(_ value: String) -> TypeCategory? {
        switch value {
        case "folder", "dir", "directory", "文件夹": return .folder
        case "file", "文件": return .file
        case "image", "img", "photo", "图片": return .image
        case "video", "movie", "视频": return .video
        case "audio", "music", "音频": return .audio
        case "code", "source", "代码": return .code
        case "archive", "zip", "压缩包": return .archive
        case "doc", "document", "文档": return .doc
        default: return nil
        }
    }

    private static func parseSizeFilter(_ value: String) -> SizeFilter? {
        var s = value
        let op: ComparisonOp
        if s.hasPrefix(">=") {
            op = .greaterOrEqual
            s.removeFirst(2)
        } else if s.hasPrefix("<=") {
            op = .lessOrEqual
            s.removeFirst(2)
        } else if s.hasPrefix(">") {
            op = .greaterThan
            s.removeFirst(1)
        } else if s.hasPrefix("<") {
            op = .lessThan
            s.removeFirst(1)
        } else if s.hasPrefix("=") {
            op = .equal
            s.removeFirst(1)
        } else {
            op = .greaterOrEqual
        }

        let trimmed = s.trimmingCharacters(in: .whitespaces).lowercased()
        guard !trimmed.isEmpty else { return nil }

        let multiplier: Double
        let numberPart: String
        if trimmed.hasSuffix("gb") {
            multiplier = 1_000_000_000
            numberPart = String(trimmed.dropLast(2))
        } else if trimmed.hasSuffix("g") {
            multiplier = 1_000_000_000
            numberPart = String(trimmed.dropLast(1))
        } else if trimmed.hasSuffix("mb") {
            multiplier = 1_000_000
            numberPart = String(trimmed.dropLast(2))
        } else if trimmed.hasSuffix("m") {
            multiplier = 1_000_000
            numberPart = String(trimmed.dropLast(1))
        } else if trimmed.hasSuffix("kb") {
            multiplier = 1_000
            numberPart = String(trimmed.dropLast(2))
        } else if trimmed.hasSuffix("k") {
            multiplier = 1_000
            numberPart = String(trimmed.dropLast(1))
        } else if trimmed.hasSuffix("b") {
            multiplier = 1
            numberPart = String(trimmed.dropLast(1))
        } else {
            multiplier = 1
            numberPart = trimmed
        }

        guard let num = Double(numberPart), num >= 0 else { return nil }
        return SizeFilter(op: op, bytes: Int64(num * multiplier))
    }

    private static func parseDateFilter(_ value: String) -> DateFilter? {
        if value == "today" || value == "今天" {
            return .today
        }
        if value.hasSuffix("d"), let days = Int(value.dropLast()), days > 0 {
            return .withinDays(days)
        }
        if value == "week" || value == "7days" {
            return .withinDays(7)
        }
        if value == "month" || value == "30days" {
            return .withinDays(30)
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        if value.hasPrefix(">"), let d = formatter.date(from: String(value.dropFirst())) {
            return .after(d)
        }
        if value.hasPrefix("<"), let d = formatter.date(from: String(value.dropFirst())) {
            return .before(d)
        }
        if let d = formatter.date(from: value) {
            return .after(d)
        }
        return nil
    }

    private static let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "heif", "gif", "bmp", "tif", "tiff", "svg", "icns", "psd", "raw"]
    private static let videoExts: Set<String> = ["mp4", "mov", "mkv", "avi", "webm", "m4v", "wmv", "flv", "ts"]
    private static let audioExts: Set<String> = ["mp3", "wav", "m4a", "aac", "flac", "ogg", "opus", "aiff", "wma"]
    private static let codeExts: Set<String> = ["swift", "py", "js", "ts", "tsx", "jsx", "c", "h", "cpp", "hpp", "m", "mm", "rs", "go", "java", "kt", "rb", "php", "html", "css", "scss", "json", "yaml", "yml", "toml", "xml", "sql", "sh", "zsh", "bash"]
    private static let archiveExts: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "iso"]
    private static let docExts: Set<String> = ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt", "md", "markdown", "rtf", "csv", "epub"]

    private static func itemMatchesCategory(_ item: FileItem, category: TypeCategory) -> Bool {
        switch category {
        case .folder: return item.isNavigableFolder
        case .file: return !item.isNavigableFolder
        case .image: return !item.isNavigableFolder && imageExts.contains(item.fileExtension)
        case .video: return !item.isNavigableFolder && videoExts.contains(item.fileExtension)
        case .audio: return !item.isNavigableFolder && audioExts.contains(item.fileExtension)
        case .code: return !item.isNavigableFolder && codeExts.contains(item.fileExtension)
        case .archive: return !item.isNavigableFolder && archiveExts.contains(item.fileExtension)
        case .doc: return !item.isNavigableFolder && docExts.contains(item.fileExtension)
        }
    }
}
