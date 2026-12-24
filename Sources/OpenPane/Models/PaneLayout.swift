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
    case size
    case kind

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .name: return "名称"
        case .dateModified: return "修改日期"
        case .size: return "大小"
        case .kind: return "类型"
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
