import Foundation

enum PaneLayoutMode: String, CaseIterable, Identifiable {
    case single
    case dualHorizontal
    case dualVertical
    case triple
    case quad

    var id: String { rawValue }

    var paneCount: Int {
        switch self {
        case .single: return 1
        case .dualHorizontal, .dualVertical: return 2
        case .triple: return 3
        case .quad: return 4
        }
    }

    var displayName: String {
        switch self {
        case .single: return "单窗格"
        case .dualHorizontal: return "左右双栏"
        case .dualVertical: return "上下双栏"
        case .triple: return "三窗格"
        case .quad: return "四宫格"
        }
    }

    var symbolName: String {
        switch self {
        case .single: return "rectangle"
        case .dualHorizontal: return "rectangle.split.2x1"
        case .dualVertical: return "rectangle.split.1x2"
        case .triple: return "rectangle.split.2x2.fill"
        case .quad: return "square.grid.2x2"
        }
    }
}

enum FileViewMode: String, CaseIterable, Identifiable {
    case list
    case grid

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .list: return "列表"
        case .grid: return "图标"
        }
    }

    var symbolName: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

enum SortField: String, CaseIterable, Identifiable {
    case name
    case dateModified
    case dateCreated
    case size
    case kind
    case fileExtension

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .name: return "名称"
        case .dateModified: return "修改日期"
        case .dateCreated: return "创建日期"
        case .size: return "大小"
        case .kind: return "类型"
        case .fileExtension: return "扩展名"
        }
    }
}

enum GroupByField: String, CaseIterable, Identifiable {
    case none
    case kind
    case dateModified
    case size
    case nameInitial

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "不分组"
        case .kind: return "按类型"
        case .dateModified: return "按修改日期"
        case .size: return "按大小"
        case .nameInitial: return "按名称首字母"
        }
    }
}

enum FileTableColumn: String, CaseIterable, Identifiable {
    case dateModified
    case dateCreated
    case size
    case kind
    case fileExtension
    case relativePath

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dateModified: return "修改日期"
        case .dateCreated: return "创建日期"
        case .size: return "大小"
        case .kind: return "类型"
        case .fileExtension: return "扩展名"
        case .relativePath: return "所在位置"
        }
    }

    var defaultWidth: CGFloat {
        switch self {
        case .dateModified: return 145
        case .dateCreated: return 145
        case .size: return 86
        case .kind: return 115
        case .fileExtension: return 74
        case .relativePath: return 180
        }
    }

    var minWidth: CGFloat {
        switch self {
        case .dateModified, .dateCreated: return 100
        case .size: return 64
        case .kind: return 70
        case .fileExtension: return 54
        case .relativePath: return 100
        }
    }

    var sortField: SortField? {
        switch self {
        case .dateModified: return .dateModified
        case .dateCreated: return .dateCreated
        case .size: return .size
        case .kind: return .kind
        case .fileExtension: return .fileExtension
        case .relativePath: return nil
        }
    }

    static let defaultVisibleRawValues: [String] = [
        FileTableColumn.dateModified.rawValue,
        FileTableColumn.size.rawValue,
        FileTableColumn.kind.rawValue
    ]
}

enum GridSizePreset: String, CaseIterable, Identifiable {
    case medium
    case large
    case extraLarge

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .medium: return "中图标"
        case .large: return "大图标"
        case .extraLarge: return "超大图标"
        }
    }

    var iconSize: Double {
        switch self {
        case .medium: return 56
        case .large: return 84
        case .extraLarge: return 124
        }
    }
}

struct FileGroupSection: Identifiable, Equatable {
    let id: String
    let title: String
    let items: [FileItem]
}

enum FileGrouping {
    static func group(_ items: [FileItem], by field: GroupByField, now: Date = Date()) -> [FileGroupSection] {
        guard field != .none else {
            return [FileGroupSection(id: "all", title: "", items: items)]
        }

        let calendar = Calendar.current
        var bucketOrder: [(key: String, title: String, rank: Int)] = []
        var buckets: [String: [FileItem]] = [:]

        for item in items {
            let descriptor = bucketDescriptor(for: item, by: field, calendar: calendar, now: now)
            if buckets[descriptor.key] == nil {
                bucketOrder.append(descriptor)
                buckets[descriptor.key] = []
            }
            buckets[descriptor.key, default: []].append(item)
        }

        let sortedOrder: [(key: String, title: String, rank: Int)]
        switch field {
        case .dateModified, .size:
            sortedOrder = bucketOrder.sorted { $0.rank < $1.rank }
        case .kind:
            sortedOrder = bucketOrder.sorted { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        case .nameInitial:
            sortedOrder = bucketOrder.sorted { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        case .none:
            sortedOrder = bucketOrder
        }

        return sortedOrder.compactMap { entry in
            guard let groupItems = buckets[entry.key], !groupItems.isEmpty else { return nil }
            return FileGroupSection(id: entry.key, title: entry.title, items: groupItems)
        }
    }

    private static func bucketDescriptor(
        for item: FileItem,
        by field: GroupByField,
        calendar: Calendar,
        now: Date
    ) -> (key: String, title: String, rank: Int) {
        switch field {
        case .none:
            return ("all", "", 0)

        case .kind:
            if item.isNavigableFolder {
                return ("folder", "文件夹", 0)
            }
            let desc = item.typeDescription.isEmpty ? "其他文件" : item.typeDescription
            return ("kind:\(desc)", desc, 1)

        case .dateModified:
            guard let date = item.modificationDate else {
                return ("date:unknown", "未知日期", 99)
            }
            if calendar.isDateInToday(date) {
                return ("date:today", "今天", 0)
            }
            if calendar.isDateInYesterday(date) {
                return ("date:yesterday", "昨天", 1)
            }
            if let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: now), date >= sevenDaysAgo {
                return ("date:week", "过去 7 天", 2)
            }
            if let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: now), date >= thirtyDaysAgo {
                return ("date:month", "过去 30 天", 3)
            }
            if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
                return ("date:year", "今年早些时候", 4)
            }
            return ("date:earlier", "更早以前", 5)

        case .size:
            if item.isNavigableFolder {
                return ("size:folder", "文件夹", 0)
            }
            let mb: Int64 = 1_000_000
            let gb: Int64 = 1_000_000_000
            switch item.size {
            case 0:
                return ("size:empty", "空文件 (0 B)", 6)
            case 1..<(100_000):
                return ("size:tiny", "微小 (< 100 KB)", 5)
            case 100_000..<(1 * mb):
                return ("size:small", "小 (100 KB – 1 MB)", 4)
            case (1 * mb)..<(16 * mb):
                return ("size:medium", "中 (1 MB – 16 MB)", 3)
            case (16 * mb)..<(128 * mb):
                return ("size:large", "大 (16 MB – 128 MB)", 2)
            case (128 * mb)..<(1 * gb):
                return ("size:huge", "巨大 (128 MB – 1 GB)", 1)
            default:
                return ("size:gigantic", "超大 (> 1 GB)", 0)
            }

        case .nameInitial:
            let trimmed = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = trimmed.first else {
                return ("init:#", "#", 2)
            }
            let upper = String(first).uppercased()
            if let scalar = upper.unicodeScalars.first {
                if CharacterSet.decimalDigits.contains(scalar) {
                    return ("init:0-9", "0–9", 0)
                }
                if scalar.value >= 65 && scalar.value <= 90 {
                    return ("init:\(upper)", upper, 1)
                }
                if scalar.value >= 0x4E00 && scalar.value <= 0x9FFF {
                    return ("init:cjk", "中文 / 汉字", 2)
                }
            }
            return ("init:#", "符号与其他", 3)
        }
    }
}

enum NewFileTemplate: String, CaseIterable, Identifiable {
    case text = "txt"
    case markdown = "md"
    case json = "json"
    case shell = "sh"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .text: return "文本文档 (.txt)"
        case .markdown: return "Markdown (.md)"
        case .json: return "JSON 文件 (.json)"
        case .shell: return "Shell 脚本 (.sh)"
        }
    }

    var defaultBaseName: String {
        switch self {
        case .text: return "新建文本文档"
        case .markdown: return "新建笔记"
        case .json: return "data"
        case .shell: return "script"
        }
    }

    var initialContent: String {
        switch self {
        case .text: return ""
        case .markdown: return "# 标题\n\n"
        case .json: return "{\n  \n}\n"
        case .shell: return "#!/usr/bin/env bash\nset -euo pipefail\n\n"
        }
    }
}
