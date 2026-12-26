import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct AddressBarView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let isActivePane: Bool
    let onActivate: () -> Void

    @State private var pathInput: String = ""
    @FocusState private var isPathFieldFocused: Bool
    @FocusState private var isFilterFocused: Bool
    @State private var isHoveringAddress = false
    @State private var showSearchHelper = false

    private var breadcrumbSegments: [(title: String, url: URL)] {
        let url = pane.currentURL.standardizedFileURL
        var segments: [(String, URL)] = []
        var cursor = url

        while true {
            let path = cursor.path
            if path == "/" {
                segments.append(("Macintosh HD", URL(fileURLWithPath: "/")))
                break
            }
            segments.append((cursor.lastPathComponent, cursor))
            let parent = cursor.deletingLastPathComponent()
            if parent.path == path { break }
            cursor = parent
        }
        return segments.reversed()
    }

    var body: some View {
        HStack(spacing: 6) {
            // Navigation buttons (Back + history, Forward + history, Up, Refresh)
            HStack(spacing: 2) {
                NavIconButton(symbol: "chevron.left", disabled: !pane.activeTab.canGoBack, help: "后退 (⌘[) · 右键查看历史") {
                    onActivate()
                    pane.goBack()
                }
                .contextMenu {
                    let tab = pane.activeTab
                    if tab.historyIndex > 0 {
                        ForEach((0..<tab.historyIndex).reversed(), id: \.self) { idx in
                            let histURL = tab.history[idx]
                            Button(histURL.path == "/" ? "Macintosh HD" : histURL.lastPathComponent) {
                                onActivate()
                                pane.navigateToHistory(index: idx)
                            }
                        }
                    } else {
                        Text("无后退历史")
                    }
                }

                NavIconButton(symbol: "chevron.right", disabled: !pane.activeTab.canGoForward, help: "前进 (⌘]) · 右键查看历史") {
                    onActivate()
                    pane.goForward()
                }
                .contextMenu {
                    let tab = pane.activeTab
                    if tab.historyIndex < tab.history.count - 1 {
                        ForEach((tab.historyIndex + 1)..<tab.history.count, id: \.self) { idx in
                            let histURL = tab.history[idx]
                            Button(histURL.path == "/" ? "Macintosh HD" : histURL.lastPathComponent) {
                                onActivate()
                                pane.navigateToHistory(index: idx)
                            }
                        }
                    } else {
                        Text("无前进历史")
                    }
                }

                NavIconButton(symbol: "arrow.up", disabled: !pane.activeTab.canGoUp, help: "上一级目录 (⌘↑)") {
                    onActivate()
                    pane.goUp()
                }
                NavIconButton(symbol: "arrow.clockwise", disabled: false, help: "刷新 (⌘R)") {
                    onActivate()
                    pane.reload()
                }
            }

            // Windows-style Breadcrumb (with sibling dropdown & drop target) <-> Editable Path Bar (with Tab completion)
            ZStack(alignment: .leading) {
                if pane.isEditingAddressBar {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("输入路径后按回车跳转（Tab 自动补全）…", text: $pathInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .focused($isPathFieldFocused)
                            .onSubmit {
                                commitPathInput()
                            }
                            .onExitCommand {
                                cancelPathEditing()
                            }
                            .onKeyPress(.tab) {
                                autocompletePathInput()
                                return .handled
                            }
                        Button {
                            cancelPathEditing()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                } else {
                    HStack(spacing: 0) {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 1) {
                                    ForEach(Array(breadcrumbSegments.enumerated()), id: \.offset) { idx, seg in
                                        BreadcrumbSegmentChip(
                                            title: seg.title,
                                            url: seg.url,
                                            isLast: idx == breadcrumbSegments.count - 1,
                                            onNavigate: {
                                                onActivate()
                                                pane.navigate(to: seg.url)
                                            },
                                            onDropURLs: { urls, isCopy in
                                                onActivate()
                                                workspace.handleDrop(urls: urls, onto: seg.url, copy: isCopy)
                                            }
                                        )
                                        .id(idx)

                                        // Windows Explorer-style `>` sibling subfolder dropdown trigger
                                        BreadcrumbSubfolderDropdown(
                                            parentURL: seg.url,
                                            showHidden: workspace.settings.showHiddenFiles,
                                            onSelectFolder: { target in
                                                onActivate()
                                                pane.navigate(to: target)
                                            }
                                        )
                                    }
                                }
                                .padding(.leading, 6)
                            }
                            .onChange(of: pane.currentURL) { _, _ in
                                proxy.scrollTo(breadcrumbSegments.count - 1, anchor: .trailing)
                            }
                        }

                        Color.clear
                            .frame(minWidth: 28, maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                startPathEditing()
                            }

                        if isHoveringAddress {
                            Button {
                                SystemActions.copyPaths([pane.currentURL])
                                workspace.showToast("已复制当前路径", icon: "doc.on.clipboard")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                            }
                            .buttonStyle(.plain)
                            .help("复制当前路径")

                            Button {
                                startPathEditing()
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.trailing, 7)
                            }
                            .buttonStyle(.plain)
                            .help("编辑路径 (⌘L)")
                        }
                    }
                }
            }
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        pane.isEditingAddressBar
                            ? Color.accentColor.opacity(0.75)
                            : Color(nsColor: .separatorColor),
                        lineWidth: pane.isEditingAddressBar ? 1.2 : 0.75
                    )
            )
            .onHover { isHoveringAddress = $0 }

            // Inline Filter / Advanced Search Box
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("过滤 / *.pdf / ext:…", text: $pane.filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isFilterFocused)
                    .onExitCommand {
                        pane.filterText = ""
                        isFilterFocused = false
                    }

                Button {
                    showSearchHelper.toggle()
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(
                            (pane.searchSubfolders || pane.filterText.contains(":"))
                                ? Color.accentColor
                                : Color.secondary
                        )
                }
                .buttonStyle(.plain)
                .help("高级过滤条件（通配符、类型、大小、日期、内容）")
                .popover(isPresented: $showSearchHelper, arrowEdge: .bottom) {
                    SearchFilterHelperPopover(pane: pane)
                }

                if !pane.filterText.isEmpty {
                    Button {
                        pane.searchSubfolders.toggle()
                    } label: {
                        Image(systemName: "folder.badge.questionmark")
                            .font(.system(size: 11))
                            .foregroundStyle(pane.searchSubfolders ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(pane.searchSubfolders ? "正在递归搜索子目录" : "点击切换递归搜索子目录")

                    Button {
                        pane.filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 175, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isFilterFocused ? Color.accentColor.opacity(0.75) : Color(nsColor: .separatorColor),
                        lineWidth: isFilterFocused ? 1.2 : 0.75
                    )
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: pane.isEditingAddressBar) { _, editing in
            if editing {
                pathInput = pane.currentURL.path
                DispatchQueue.main.async {
                    isPathFieldFocused = true
                }
            }
        }
        .onChange(of: pane.focusFilterTrigger) { _, _ in
            isFilterFocused = true
        }
    }

    private func startPathEditing() {
        onActivate()
        pathInput = pane.currentURL.path
        pane.isEditingAddressBar = true
        DispatchQueue.main.async {
            isPathFieldFocused = true
        }
    }

    private func cancelPathEditing() {
        pane.isEditingAddressBar = false
        isPathFieldFocused = false
    }

    private func commitPathInput() {
        let trimmed = pathInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            cancelPathEditing()
            return
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let targetURL = URL(fileURLWithPath: expanded).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir) {
            if isDir.boolValue {
                pane.navigate(to: targetURL)
            } else {
                pane.navigate(to: targetURL.deletingLastPathComponent())
                pane.selectedURLs = [targetURL]
            }
        } else {
            workspace.showToast("路径不存在：\(trimmed)", icon: "exclamationmark.triangle.fill", isError: true)
        }
        cancelPathEditing()
    }

    private func autocompletePathInput() {
        let trimmed = pathInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let fm = FileManager.default

        let searchDir: URL
        let prefix: String
        if expanded.hasSuffix("/") {
            searchDir = URL(fileURLWithPath: expanded)
            prefix = ""
        } else {
            let asURL = URL(fileURLWithPath: expanded)
            searchDir = asURL.deletingLastPathComponent()
            prefix = asURL.lastPathComponent.lowercased()
        }

        guard let entries = try? fm.contentsOfDirectory(
            at: searchDir,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let dirMatches = entries
            .filter { url in
                let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                guard vals?.isDirectory == true && vals?.isPackage != true else { return false }
                return prefix.isEmpty || url.lastPathComponent.lowercased().hasPrefix(prefix)
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        guard let first = dirMatches.first else { return }
        if dirMatches.count == 1 {
            pathInput = first.path + "/"
        } else {
            // Complete longest common prefix
            let names = dirMatches.map(\.lastPathComponent)
            var common = names[0]
            for name in names.dropFirst() {
                common = common.commonPrefix(with: name, options: .caseInsensitive)
                if common.isEmpty { break }
            }
            if common.count > prefix.count {
                pathInput = searchDir.appendingPathComponent(common).path
            } else {
                pathInput = first.path
            }
        }
    }
}

private struct BreadcrumbSegmentChip: View {
    let title: String
    let url: URL
    let isLast: Bool
    let onNavigate: () -> Void
    let onDropURLs: ([URL], Bool) -> Void

    @State private var isHovered = false
    @State private var isDropTargeted = false

    var body: some View {
        Button(action: onNavigate) {
            Text(title)
                .font(.system(size: 12, weight: isLast ? .medium : .regular))
                .foregroundStyle(isLast ? .primary : .secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            isDropTargeted
                                ? Color.accentColor.opacity(0.22)
                                : (isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.001))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            loadDroppedFileURLs(providers) { urls in
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, url) } ?? false
                onDropURLs(urls, optionHeld || isCrossVolume)
            }
            return true
        }
    }
}

private struct BreadcrumbSubfolderDropdown: View {
    let parentURL: URL
    let showHidden: Bool
    let onSelectFolder: (URL) -> Void

    @State private var isPresented = false
    @State private var isHovered = false
    @State private var subfolders: [FileItem]?

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .tertiary)
                .frame(width: 14, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(isHovered ? Color.primary.opacity(0.07) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("展开子目录列表")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let subfolders {
                    if subfolders.isEmpty {
                        Text("无子文件夹")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 1) {
                                ForEach(subfolders) { folder in
                                    Button {
                                        isPresented = false
                                        onSelectFolder(folder.url)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(nsImage: FileSystemService.shared.icon(for: folder.url, size: 15))
                                                .resizable()
                                                .frame(width: 15, height: 15)
                                            Text(folder.name)
                                                .font(.system(size: 12))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4.5)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(6)
                        }
                        .frame(minWidth: 170, maxWidth: 260, maxHeight: 280)
                    }
                } else {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("加载中…").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                    .padding(12)
                }
            }
            .task {
                subfolders = await FileSystemService.shared.listSubfolders(at: parentURL, showHidden: showHidden)
            }
        }
    }
}

private struct SearchFilterHelperPopover: View {
    @ObservedObject var pane: PaneController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("高级搜索与过滤")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                if !pane.filterText.isEmpty {
                    Button("清空") {
                        pane.filterText = ""
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.link)
                }
            }

            Toggle("递归搜索子目录", isOn: $pane.searchSubfolders)
                .font(.system(size: 12))

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("按类型")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    filterChip("图片", token: "type:image")
                    filterChip("视频", token: "type:video")
                    filterChip("文档", token: "type:doc")
                    filterChip("代码", token: "type:code")
                    filterChip("压缩包", token: "type:archive")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("按大小与日期")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    filterChip("> 10 MB", token: "size:>10mb")
                    filterChip("> 100 MB", token: "size:>100mb")
                    filterChip("今天", token: "date:today")
                    filterChip("近 7 天", token: "date:7d")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("支持语法示例")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("• 通配符：*.pdf  report_*.docx\n• 扩展名：ext:png,jpg\n• 搜内容：content:TODO")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func filterChip(_ title: String, token: String) -> some View {
        let isActive = pane.filterText.localizedCaseInsensitiveContains(token)
        return Button {
            if isActive {
                pane.filterText = pane.filterText
                    .replacingOccurrences(of: token, with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "  ", with: " ")
                    .trimmingCharacters(in: .whitespaces)
            } else {
                let prefix = pane.filterText.trimmingCharacters(in: .whitespaces)
                pane.filterText = prefix.isEmpty ? token : "\(prefix) \(token)"
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(isActive ? Color.accentColor : Color.primary.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
    }
}

private struct NavIconButton: View {
    let symbol: String
    let disabled: Bool
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.35) : Color.primary.opacity(0.8))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(!disabled && isHovered ? Color.primary.opacity(0.07) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .onHover { isHovered = $0 }
    }
}

func loadDroppedFileURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    let lock = NSLock()

    for provider in providers {
        group.enter()
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
            defer { group.leave() }
            if let urlData = data as? Data,
               let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                lock.lock()
                urls.append(url.resolvedFileURL)
                lock.unlock()
            } else if let url = data as? URL {
                lock.lock()
                urls.append(url.resolvedFileURL)
                lock.unlock()
            }
        }
    }

    group.notify(queue: .main) {
        let collected = urls
        guard !collected.isEmpty else { return }
        Task { @MainActor in
            completion(collected)
        }
    }
}
