import Foundation

struct HelpShortcut: Identifiable, Hashable {
    let id: String
    let keys: String
    let description: String

    init(keys: String, description: String) {
        self.id = "\(keys)::\(description)"
        self.keys = keys
        self.description = description
    }
}

struct HelpSection: Identifiable, Hashable {
    let id: String
    let heading: String
    let paragraphs: [String]
    let bullets: [String]
    let shortcuts: [HelpShortcut]
    let tip: String?

    init(
        id: String? = nil,
        heading: String,
        paragraphs: [String] = [],
        bullets: [String] = [],
        shortcuts: [HelpShortcut] = [],
        tip: String? = nil
    ) {
        self.id = id ?? heading
        self.heading = heading
        self.paragraphs = paragraphs
        self.bullets = bullets
        self.shortcuts = shortcuts
        self.tip = tip
    }
}

struct HelpTopic: Identifiable, Hashable {
    static let gettingStartedID = "getting-started"
    static let panesTabsID = "panes-tabs"
    static let sidebarTreeID = "sidebar-tree"
    static let fileOpsID = "file-ops"
    static let navigationSearchID = "navigation-search"
    static let powerToolsID = "power-tools"
    static let shortcutsID = "shortcuts"
    static let faqID = "faq"

    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let sections: [HelpSection]

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let lower = trimmed.lowercased()

        if title.lowercased().contains(lower) || subtitle.lowercased().contains(lower) {
            return true
        }
        for section in sections {
            if section.heading.lowercased().contains(lower) { return true }
            if section.paragraphs.contains(where: { $0.lowercased().contains(lower) }) { return true }
            if section.bullets.contains(where: { $0.lowercased().contains(lower) }) { return true }
            if let tip = section.tip, tip.lowercased().contains(lower) { return true }
            if section.shortcuts.contains(where: {
                $0.keys.lowercased().contains(lower) || $0.description.lowercased().contains(lower)
            }) {
                return true
            }
        }
        return false
    }
}

enum HelpCatalog {
    static let topics: [HelpTopic] = [
        HelpTopic(
            id: HelpTopic.gettingStartedID,
            title: "快速上手",
            subtitle: "认识 OpenPane 界面布局与核心操作逻辑",
            icon: "sparkles",
            sections: [
                HelpSection(
                    heading: "界面组成",
                    paragraphs: [
                        "OpenPane 是一款轻量级原生 macOS 多窗格文件管理器，结合了多栏高效管理与 Windows 资源管理器的操作直觉，自动跟随系统浅色与深色模式。"
                    ],
                    bullets: [
                        "左侧边栏（⌥⌘S）：包含「快速访问」「位置与磁盘」以及可自由自定义的「目录树」。",
                        "中央多窗格区：支持 1～4 窗格分屏，每个窗格自带多标签页、面包屑地址栏与目录过滤框。",
                        "右侧实时预览面板（⌥⌘P）：选中文件时实时查看图片、PDF、代码文本或文件夹体积详情。",
                        "底部文件暂存架（⌥⌘B）：跨目录临时收集文件，再一次性复制或移动到目标目录。"
                    ]
                ),
                HelpSection(
                    heading: "推荐起步方式",
                    bullets: [
                        "按 ⌥⌘2 或点击顶部工具栏布局图标切换左右双栏，方便在两个目录间直接拖拽或剪切粘贴。",
                        "点击侧边栏「目录树」右侧的 + 按钮，把桌面（Desktop）、项目目录等常用文件夹固定为根目录。",
                        "按 Space 快速查看文件，按 F2 行内重命名，按 ⌘Z 随时撤销误操作。"
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.panesTabsID,
            title: "多窗格与标签页",
            subtitle: "分屏布局、工作区快照与多标签高效切换",
            icon: "rectangle.split.2x2",
            sections: [
                HelpSection(
                    heading: "多窗格布局",
                    paragraphs: [
                        "通过顶部工具栏中间的布局切换器或菜单「视图与布局」，可在 5 种布局之间无缝切换。"
                    ],
                    shortcuts: [
                        HelpShortcut(keys: "⌥⌘1", description: "单窗格"),
                        HelpShortcut(keys: "⌥⌘2", description: "左右双栏"),
                        HelpShortcut(keys: "⌥⌘3", description: "上下双栏"),
                        HelpShortcut(keys: "⌥⌘4", description: "三窗格"),
                        HelpShortcut(keys: "⌥⌘5", description: "四宫格（2×2）"),
                        HelpShortcut(keys: "Tab / ⌃Tab", description: "切换活动窗格")
                    ],
                    tip: "拖动窗格间的分隔条可自由调整比例；双击分隔条可一键恢复 50/50 均分。"
                ),
                HelpSection(
                    heading: "独立多标签页",
                    bullets: [
                        "每个窗格都有独立的标签栏，点击 + 或按 ⌘T 新建标签页，按 ⌘W 关闭当前标签页。",
                        "在文件夹上右键选择「在新标签页中打开」，可不离开当前目录直接浏览目标文件夹。"
                    ]
                ),
                HelpSection(
                    heading: "工作区快照",
                    paragraphs: [
                        "点击工具栏左侧的工作区图标（叠层方框），选择「保存当前布局为工作区…」，即可保存当前分屏模式及每个窗格中打开的所有标签页路径。"
                    ],
                    tip: "你可以为不同场景（如「日常开发」「素材整理」）建立多个工作区，一键切换。"
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.sidebarTreeID,
            title: "侧边栏与自定义目录树",
            subtitle: "将桌面或任意目录添加到目录树，自由排序与管理",
            icon: "sidebar.left",
            sections: [
                HelpSection(
                    heading: "添加文件夹到目录树",
                    paragraphs: [
                        "目录树默认展示个人主目录与 Macintosh HD (/)，支持通过以下 4 种方式自由添加桌面（Desktop）或任意文件夹："
                    ],
                    bullets: [
                        "标题栏 + 按钮：点击「目录树」右侧的 +，在「常用目录」中直接勾选「桌面」「文稿」「下载」「应用程序」「iCloud 云盘」等；或选择「选择文件夹…」「添加当前目录」。",
                        "拖拽添加：直接将任意文件夹从文件窗格或访达拖入「目录树」区域松手即可。",
                        "快速访问右键：在左侧「快速访问」中右键任意条目，选择「添加到目录树」。",
                        "窗格右键：在文件列表、图标网格中右键文件夹选择「添加到目录树」，或在目录空白处右键选择「添加当前目录到目录树」。"
                    ]
                ),
                HelpSection(
                    heading: "排序、移除与恢复默认",
                    bullets: [
                        "调整顺序：右键目录树中的任意根节点，选择「上移」或「下移」。",
                        "移除目录：右键根节点选择「从目录树移除」，或在 + 菜单中取消勾选。",
                        "查看完整路径：鼠标悬停在目录树节点上会显示其完整文件系统路径。",
                        "恢复默认：点击「目录树」右侧 + →「恢复默认目录树」即可还原为默认配置。"
                    ],
                    tip: "所有目录树自定义更改会自动持久化保存，重启应用后保持不变。"
                ),
                HelpSection(
                    heading: "快速访问与磁盘",
                    bullets: [
                        "快速访问：支持右键文件夹「固定到快速访问」或「从快速访问移除」。",
                        "位置与磁盘：显示已挂载卷宗及实时可用空间进度条，外接可移动磁盘可直接点击右侧推出图标安全弹出。"
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.fileOpsID,
            title: "文件操作与剪贴板",
            subtitle: "剪切复制粘贴、行内重命名、拖放与撤销",
            icon: "doc.on.doc",
            sections: [
                HelpSection(
                    heading: "Windows 习惯键位",
                    shortcuts: [
                        HelpShortcut(keys: "Enter", description: "进入文件夹或打开选中文件"),
                        HelpShortcut(keys: "F2", description: "行内重命名（自动仅选中文件名不含扩展名）"),
                        HelpShortcut(keys: "⌘X / ⌘C / ⌘V", description: "剪切 / 复制 / 粘贴（与访达剪贴板互通）"),
                        HelpShortcut(keys: "Esc", description: "取消剪切高亮状态"),
                        HelpShortcut(keys: "⌘D", description: "创建副本"),
                        HelpShortcut(keys: "⇧⌘N", description: "新建文件夹"),
                        HelpShortcut(keys: "⌘⌫ / Delete", description: "移到废纸篓"),
                        HelpShortcut(keys: "⌘Z", description: "撤销上一次文件操作")
                    ],
                    tip: "使用 ⌘X 剪切后，源文件会呈现半透明提示，粘贴完成后自动移动到目标位置。"
                ),
                HelpSection(
                    heading: "原生拖放与新建文件",
                    bullets: [
                        "支持同一窗格内、跨窗格以及与访达或其他 macOS 应用之间的双向拖放。",
                        "同一磁盘内拖放默认执行「移动」，按住 Option (⌥) 或跨磁盘拖放默认执行「复制」。",
                        "点击工具栏「新建」图标或在目录空白处右键，可一键新建文件夹或纯文本、Markdown、JSON、Shell 脚本等常用文件。"
                    ]
                ),
                HelpSection(
                    heading: "可撤销操作",
                    paragraphs: [
                        "重命名、批量重命名、移动、新建/复制以及移到废纸篓均会记录到撤销栈中，按 ⌘Z 即可安全回退。"
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.navigationSearchID,
            title: "地址栏、过滤与视图",
            subtitle: "路径跳转、实时过滤、递归搜索与排序设置",
            icon: "magnifyingglass",
            sections: [
                HelpSection(
                    heading: "面包屑地址栏",
                    bullets: [
                        "点击面包屑中的任意父级目录名称可立即跳转。",
                        "点击地址栏右侧空白处或按 ⌘L 切换为可编辑路径输入框，支持 ~/Desktop 等波浪号路径展开，按回车直达。",
                        "鼠标悬停地址栏时可一键复制当前路径。"
                    ]
                ),
                HelpSection(
                    heading: "目录过滤与递归搜索",
                    bullets: [
                        "按 ⌘F 聚焦右侧过滤框，输入关键字即可实时筛选当前目录内容。",
                        "输入文字后点击过滤框内的文件夹放大镜图标，可切换为「递归搜索子目录」。",
                        "按 Esc 可清空过滤条件并退出搜索框。"
                    ]
                ),
                HelpSection(
                    heading: "视图模式与排序选项",
                    bullets: [
                        "工具栏右侧可切换「列表视图」与「图标网格视图」。",
                        "排序菜单支持按名称、修改日期、大小、类型升序/降序排列，并提供「文件夹始终置顶」与「显示隐藏文件（⇧⌘.）」开关。"
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.powerToolsID,
            title: "预览、压缩包与高效工具",
            subtitle: "实时预览、免解压浏览、批量重命名与暂存架",
            icon: "wand.and.stars",
            sections: [
                HelpSection(
                    heading: "右侧实时预览面板（⌥⌘P）与 QuickLook",
                    bullets: [
                        "按 ⌥⌘P 打开右侧实时预览，自动展示图片（含像素尺寸）、PDF 文档、代码/Markdown/文本内容、系统缩略图或文件夹异步体积统计。",
                        "多选文件时，右侧面板自动汇总总大小并提供复制、剪切、暂存、批量重命名等快捷按钮。",
                        "按 Space 空格键随时调用 macOS 原生 QuickLook 快速查看。"
                    ]
                ),
                HelpSection(
                    heading: "压缩包免解压浏览与压缩",
                    bullets: [
                        "支持 .zip、.tar、.tar.gz、.tgz 等常见格式，右键选择「免解压浏览压缩包…」即可查看目录树、搜索包内文件并单文件 QuickLook 预览。",
                        "右键任意文件或文件夹可一键「压缩为 ZIP」，右键压缩包可选择「解压到同名文件夹」或「解压到当前目录」。"
                    ]
                ),
                HelpSection(
                    heading: "智能批量重命名（⇧⌘R）",
                    bullets: [
                        "选中多个文件后按 ⇧⌘R 打开批量重命名窗口。",
                        "支持 4 种模式：查找替换（支持正则）、添加前后缀、编号序列、大小写与命名风格转换。",
                        "执行前自动展示新旧文件名对照并检测重名冲突，支持安全互换重命名与 ⌘Z 撤销。"
                    ]
                ),
                HelpSection(
                    heading: "文件暂存架（⌥⌘B）与终端集成",
                    bullets: [
                        "右键文件选择「加入文件暂存架」，跨多个目录收集后，在目标窗格底部一键「复制到此处」或「移动到此处」。",
                        "按 ⇧⌘K 或点击工具栏终端图标，可在当前目录打开终端（自动优先检测 Ghostty、Warp、iTerm2、Terminal）。"
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.shortcutsID,
            title: "快捷键一览",
            subtitle: "OpenPane 全量键盘快捷键速查表",
            icon: "keyboard",
            sections: [
                HelpSection(
                    heading: "文件操作",
                    shortcuts: [
                        HelpShortcut(keys: "Enter", description: "打开文件夹或文件"),
                        HelpShortcut(keys: "F2", description: "行内重命名"),
                        HelpShortcut(keys: "⇧⌘R", description: "智能批量重命名"),
                        HelpShortcut(keys: "⌘X / ⌘C / ⌘V", description: "剪切 / 复制 / 粘贴"),
                        HelpShortcut(keys: "⌘D", description: "创建副本"),
                        HelpShortcut(keys: "⇧⌘N", description: "新建文件夹"),
                        HelpShortcut(keys: "⌘⌫ / Delete", description: "移到废纸篓"),
                        HelpShortcut(keys: "⌘Z", description: "撤销上一次文件操作"),
                        HelpShortcut(keys: "⌘A", description: "全选当前目录项目"),
                        HelpShortcut(keys: "Space", description: "QuickLook 快速查看"),
                        HelpShortcut(keys: "⌘I", description: "显示简介"),
                        HelpShortcut(keys: "⌥⌘C", description: "复制完整路径"),
                        HelpShortcut(keys: "⇧⌘K", description: "在终端中打开当前目录")
                    ]
                ),
                HelpSection(
                    heading: "导航、搜索与标签页",
                    shortcuts: [
                        HelpShortcut(keys: "Backspace / ⌘↑", description: "返回上一级目录"),
                        HelpShortcut(keys: "⌘↓", description: "打开选中项"),
                        HelpShortcut(keys: "⌘[ / ⌘]", description: "后退 / 前进"),
                        HelpShortcut(keys: "⌘L", description: "编辑地址栏路径"),
                        HelpShortcut(keys: "⌘F", description: "当前目录实时过滤"),
                        HelpShortcut(keys: "⌘R", description: "刷新当前窗格"),
                        HelpShortcut(keys: "⌘T / ⌘W", description: "新建 / 关闭标签页")
                    ]
                ),
                HelpSection(
                    heading: "视图、面板与多窗格布局",
                    shortcuts: [
                        HelpShortcut(keys: "⌥⌘S", description: "显示/隐藏侧边栏"),
                        HelpShortcut(keys: "⌥⌘P", description: "显示/隐藏右侧实时预览面板"),
                        HelpShortcut(keys: "⌥⌘B", description: "显示/隐藏底部文件暂存架"),
                        HelpShortcut(keys: "⇧⌘.", description: "显示/隐藏隐藏文件"),
                        HelpShortcut(keys: "⌥⌘1 ~ ⌥⌘5", description: "切换单窗格 / 左右 / 上下 / 三窗格 / 四宫格"),
                        HelpShortcut(keys: "Tab / ⌃Tab", description: "切换活动窗格"),
                        HelpShortcut(keys: "⌘?", description: "打开 OpenPane 使用帮助")
                    ]
                )
            ]
        ),

        HelpTopic(
            id: HelpTopic.faqID,
            title: "常见问题与支持",
            subtitle: "系统权限说明、故障排查与反馈方式",
            icon: "questionmark.circle",
            sections: [
                HelpSection(
                    heading: "无法读取桌面、文稿、下载或外接磁盘？",
                    paragraphs: [
                        "macOS 会对桌面、文稿、下载以及可移动卷宗进行隐私保护。如果 OpenPane 提示无法读取目录，请在系统设置中授予权限："
                    ],
                    bullets: [
                        "打开「系统设置」→「隐私与安全性」→「文件与文件夹」，勾选 OpenPane 对应的目录权限。",
                        "若需要访问全盘受保护目录，可在「隐私与安全性」→「完全磁盘访问权限」中添加 OpenPane 并重启应用。"
                    ]
                ),
                HelpSection(
                    heading: "如何把桌面（Desktop）固定到目录树？",
                    paragraphs: [
                        "点击左侧边栏「目录树」标题右侧的 + 号，在「常用目录」中点击勾选「桌面」即可；你也可以直接将桌面文件夹拖入目录树区域，或在快速访问中右键「桌面」→「添加到目录树」。"
                    ]
                ),
                HelpSection(
                    heading: "输入路径或重命名时，快捷键会误触发吗？",
                    paragraphs: [
                        "不会。当你正在编辑地址栏、过滤框或行内重命名时，⌘C、⌘X、⌘V、⌘Z、⌘A 等快捷键会自动交给文本输入框处理，不会误操作文件。"
                    ]
                ),
                HelpSection(
                    heading: "关于与反馈",
                    bullets: [
                        "版本：OpenPane \(AboutInfo.shortVersion)（Build \(AboutInfo.buildVersion)）",
                        "开发者：\(AboutInfo.authorLine)",
                        "联系邮箱：\(AboutInfo.contactEmail)"
                    ]
                )
            ]
        )
    ]

    static func topic(withID id: String) -> HelpTopic? {
        topics.first { $0.id == id }
    }

    static func filteredTopics(matching query: String) -> [HelpTopic] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return topics }
        return topics.filter { $0.matches(query: trimmed) }
    }
}
