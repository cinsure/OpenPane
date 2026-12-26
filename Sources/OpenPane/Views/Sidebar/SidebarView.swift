import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SidebarView: View {
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var settings: AppSettings

    @State private var showFavorites = true
    @State private var showVolumes = true
    @State private var showFolderTree = true
    @State private var isFolderTreeDropTargeted = false

    private let homeURL = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    favoritesSection
                    volumesSection
                    folderTreeSection
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
            }
            .onChange(of: workspace.treeRevealRequest) { _, request in
                guard let request else { return }
                showFolderTree = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        scrollProxy.scrollTo(request.url.standardizedFileURL.path, anchor: .center)
                    }
                }
            }
        }
        .frame(minWidth: 205, idealWidth: 235, maxWidth: 320)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
    }

    // MARK: - Favorites

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            sectionHeader("快速访问", isExpanded: $showFavorites)

            if showFavorites {
                ForEach(settings.favoritePaths, id: \.self) { path in
                    let url = URL(fileURLWithPath: path)
                    let isSelected = workspace.activePane.currentURL.standardizedFileURL == url.standardizedFileURL
                    SidebarItemRow(
                        title: friendlyTitle(for: url),
                        icon: favoriteIcon(for: url),
                        isSelected: isSelected,
                        onSelect: {
                            workspace.activePane.navigate(to: url)
                        },
                        onDropFiles: { droppedURLs in
                            let optionHeld = NSEvent.modifierFlags.contains(.option)
                            let isCrossVol = droppedURLs.first.map { !FileSystemService.shared.sameVolume($0, url) } ?? false
                            workspace.handleDrop(urls: droppedURLs, onto: url, copy: optionHeld || isCrossVol)
                        }
                    )
                    .contextMenu {
                        Button("在新标签页中打开") {
                            workspace.activePane.openNewTab(at: url)
                        }
                        Button("在终端中打开") {
                            SystemActions.openInTerminal(directory: url)
                        }
                        Divider()
                        Button(settings.isFolderTreeRoot(url) ? "从目录树移除" : "添加到目录树") {
                            toggleFolderTreeRoot(url)
                        }
                        Button("从快速访问移除", role: .destructive) {
                            settings.removeFavorite(url)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Volumes

    private var volumesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionHeader("位置与磁盘", isExpanded: $showVolumes)

            if showVolumes {
                ForEach(workspace.volumes) { vol in
                    let isSelected = workspace.activePane.currentURL.standardizedFileURL == vol.url.standardizedFileURL
                    Button {
                        workspace.activePane.navigate(to: vol.url)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Image(nsImage: FileSystemService.shared.icon(for: vol.url, size: 16))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                Text(vol.name)
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                                if vol.isRemovable {
                                    Button {
                                        do {
                                            try SystemActions.ejectVolume(vol.url)
                                            workspace.showToast("已推出「\(vol.name)」", icon: "eject.fill")
                                        } catch {
                                            workspace.showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
                                        }
                                    } label: {
                                        Image(systemName: "eject.fill")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("推出磁盘")
                                }
                            }
                            if vol.totalCapacity > 0 {
                                HStack(spacing: 6) {
                                    GeometryReader { barGeo in
                                        ZStack(alignment: .leading) {
                                            Capsule()
                                                .fill(Color.primary.opacity(0.1))
                                            Capsule()
                                                .fill(vol.usedFraction > 0.9 ? Color.orange : Color.accentColor.opacity(0.75))
                                                .frame(width: max(4, barGeo.size.width * vol.usedFraction))
                                        }
                                    }
                                    .frame(height: 4)

                                    Text("\(vol.formattedAvailable) 可用")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                }
                                .padding(.leading, 24)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Windows-style Directory Tree

    private var folderTreeSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            folderTreeHeader

            if showFolderTree {
                if settings.folderTreeRootPaths.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("暂无目录，点击上方 + 或拖入文件夹添加")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            Button("选择文件夹…") {
                                pickFolderForTree()
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.link)

                            Button("恢复默认") {
                                settings.resetFolderTreeRoots()
                                workspace.showToast("已恢复默认目录树", icon: "arrow.counterclockwise")
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.link)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                } else {
                    let rootPaths = settings.folderTreeRootPaths
                    ForEach(Array(rootPaths.enumerated()), id: \.element) { index, path in
                        let url = URL(fileURLWithPath: path).standardizedFileURL
                        FolderTreeNodeView(
                            url: url,
                            displayName: folderTreeDisplayName(for: url),
                            depth: 0,
                            initiallyExpanded: url == homeURL,
                            isRoot: true,
                            canMoveUp: index > 0,
                            canMoveDown: index < rootPaths.count - 1,
                            onMoveUp: {
                                settings.moveFolderTreeRoot(url, by: -1)
                            },
                            onMoveDown: {
                                settings.moveFolderTreeRoot(url, by: 1)
                            },
                            onRemoveRoot: {
                                settings.removeFolderTreeRoot(url)
                                workspace.showToast("已从目录树移除「\(folderTreeDisplayName(for: url))」", icon: "folder.badge.minus")
                            },
                            workspace: workspace,
                            showHidden: settings.showHiddenFiles
                        )
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isFolderTreeDropTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isFolderTreeDropTargeted ? Color.accentColor.opacity(0.55) : Color.clear,
                    style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                )
        )
        .onDrop(of: [.fileURL], isTargeted: $isFolderTreeDropTargeted) { providers in
            loadDroppedURLs(providers) { urls in
                addDroppedFoldersToTree(urls)
            }
            return true
        }
    }

    private var folderTreeHeader: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showFolderTree.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text("目录树")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                showFolderTree = true
                workspace.revealCurrentDirectoryInTree()
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(settings.autoRevealInTree ? Color.accentColor : Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("在目录树中定位并展开当前目录")

            Menu {
                Toggle("导航时自动展开定位当前目录", isOn: $settings.autoRevealInTree)

                Divider()

                Button {
                    pickFolderForTree()
                } label: {
                    Label("选择文件夹…", systemImage: "folder.badge.plus")
                }

                let activeURL = workspace.activePane.currentURL.standardizedFileURL
                let activeInTree = settings.isFolderTreeRoot(activeURL)
                Button {
                    toggleFolderTreeRoot(activeURL)
                } label: {
                    Label(
                        activeInTree
                            ? "移除当前目录（\(folderTreeDisplayName(for: activeURL))）"
                            : "添加当前目录（\(folderTreeDisplayName(for: activeURL))）",
                        systemImage: activeInTree ? "minus.circle" : "plus.circle"
                    )
                }

                Divider()

                Section("常用目录") {
                    ForEach(commonTreeFolders, id: \.path) { candidate in
                        Toggle(
                            folderTreeDisplayName(for: candidate),
                            isOn: Binding(
                                get: { settings.isFolderTreeRoot(candidate) },
                                set: { _ in toggleFolderTreeRoot(candidate) }
                            )
                        )
                    }
                }

                Divider()

                Button("恢复默认目录树") {
                    settings.resetFolderTreeRoots()
                    showFolderTree = true
                    workspace.showToast("已恢复默认目录树", icon: "arrow.counterclockwise")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("自定义目录树（添加或管理根目录）")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showFolderTree.toggle()
                }
            } label: {
                Image(systemName: showFolderTree ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 14, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
    }

    private var commonTreeFolders: [URL] {
        let candidates: [URL] = [
            homeURL.appendingPathComponent("Desktop"),
            homeURL.appendingPathComponent("Documents"),
            homeURL.appendingPathComponent("Downloads"),
            URL(fileURLWithPath: "/Applications"),
            homeURL.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"),
            homeURL,
            URL(fileURLWithPath: "/")
        ]
        return candidates.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    private func folderTreeDisplayName(for url: URL) -> String {
        let std = url.standardizedFileURL
        if std.path == "/" { return "Macintosh HD (/)" }
        if std == homeURL { return homeURL.lastPathComponent }
        if std == homeURL.appendingPathComponent("Desktop").standardizedFileURL { return "桌面" }
        if std == homeURL.appendingPathComponent("Documents").standardizedFileURL { return "文稿" }
        if std == homeURL.appendingPathComponent("Downloads").standardizedFileURL { return "下载" }
        if std.path == "/Applications" { return "应用程序" }
        if std == homeURL.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs").standardizedFileURL {
            return "iCloud 云盘"
        }
        return std.lastPathComponent
    }

    private func toggleFolderTreeRoot(_ url: URL) {
        let std = url.standardizedFileURL
        let title = folderTreeDisplayName(for: std)
        if settings.isFolderTreeRoot(std) {
            settings.removeFolderTreeRoot(std)
            workspace.showToast("已从目录树移除「\(title)」", icon: "folder.badge.minus")
        } else if settings.addFolderTreeRoot(std) {
            showFolderTree = true
            workspace.showToast("已将「\(title)」添加到目录树", icon: "folder.badge.plus")
        } else {
            workspace.showToast("无法添加「\(title)」到目录树", icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    private func pickFolderForTree() {
        let panel = NSOpenPanel()
        panel.title = "添加到目录树"
        panel.message = "选择一个或多个要添加到目录树的文件夹"
        panel.prompt = "添加"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.directoryURL = workspace.activePane.currentURL

        guard panel.runModal() == .OK else { return }
        var addedCount = 0
        for url in panel.urls {
            if settings.addFolderTreeRoot(url) {
                addedCount += 1
            }
        }
        if addedCount > 0 {
            showFolderTree = true
            if addedCount == 1, let first = panel.urls.first {
                workspace.showToast("已将「\(folderTreeDisplayName(for: first))」添加到目录树", icon: "folder.badge.plus")
            } else {
                workspace.showToast("已添加 \(addedCount) 个目录到目录树", icon: "folder.badge.plus")
            }
        } else if !panel.urls.isEmpty {
            workspace.showToast("所选目录已在目录树中", icon: "info.circle")
        }
    }

    private func addDroppedFoldersToTree(_ urls: [URL]) {
        var addedCount = 0
        var validFolderCount = 0
        var firstAddedURL: URL?

        for url in urls {
            let std = url.standardizedFileURL
            var isDir: ObjCBool = false
            let isPackage = (try? std.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            if FileManager.default.fileExists(atPath: std.path, isDirectory: &isDir),
               isDir.boolValue,
               !isPackage {
                validFolderCount += 1
                if settings.addFolderTreeRoot(std) {
                    if firstAddedURL == nil { firstAddedURL = std }
                    addedCount += 1
                }
            }
        }

        if addedCount > 0 {
            showFolderTree = true
            if addedCount == 1, let first = firstAddedURL {
                workspace.showToast("已将「\(folderTreeDisplayName(for: first))」添加到目录树", icon: "folder.badge.plus")
            } else {
                workspace.showToast("已添加 \(addedCount) 个目录到目录树", icon: "folder.badge.plus")
            }
        } else if validFolderCount > 0 {
            workspace.showToast("该目录已在目录树中", icon: "info.circle")
        } else if !urls.isEmpty {
            workspace.showToast("仅支持将文件夹添加到目录树", icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    private func loadDroppedURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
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
            if !urls.isEmpty {
                completion(urls)
            }
        }
    }

    private func sectionHeader(_ title: String, isExpanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: isExpanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func friendlyTitle(for url: URL) -> String {
        let home = homeURL.standardizedFileURL
        if url.standardizedFileURL == home { return "个人主目录" }
        switch url.lastPathComponent {
        case "Desktop": return "桌面"
        case "Documents": return "文稿"
        case "Downloads": return "下载"
        case "Applications": return "应用程序"
        default: return url.lastPathComponent
        }
    }

    private func favoriteIcon(for url: URL) -> String {
        let home = homeURL.standardizedFileURL
        if url.standardizedFileURL == home { return "house.fill" }
        switch url.lastPathComponent {
        case "Desktop": return "menubar.dock.rectangle"
        case "Documents": return "doc.text.fill"
        case "Downloads": return "arrow.down.circle.fill"
        case "Applications": return "square.grid.2x2.fill"
        default: return "folder.fill"
        }
    }
}

private struct SidebarItemRow: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let onSelect: () -> Void
    let onDropFiles: ([URL]) -> Void

    @State private var isHovered = false
    @State private var isDropTargeted = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected || isDropTargeted ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isDropTargeted
                            ? Color.accentColor.opacity(0.22)
                            : (isSelected
                                ? Color.accentColor.opacity(0.16)
                                : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            loadDroppedFileURLs(providers) { urls in
                onDropFiles(urls)
            }
            return true
        }
    }
}

private struct FolderTreeNodeView: View {
    let url: URL
    let displayName: String
    let depth: Int
    let isRoot: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?
    let onRemoveRoot: (() -> Void)?
    @ObservedObject var workspace: WorkspaceStore
    let showHidden: Bool

    @State private var isExpanded: Bool
    @State private var children: [FileItem]?
    @State private var isLoadingChildren = false
    @State private var isHovered = false
    @State private var isDropTargeted = false

    init(
        url: URL,
        displayName: String,
        depth: Int,
        initiallyExpanded: Bool = false,
        isRoot: Bool = false,
        canMoveUp: Bool = false,
        canMoveDown: Bool = false,
        onMoveUp: (() -> Void)? = nil,
        onMoveDown: (() -> Void)? = nil,
        onRemoveRoot: (() -> Void)? = nil,
        workspace: WorkspaceStore,
        showHidden: Bool
    ) {
        self.url = url.standardizedFileURL
        self.displayName = displayName
        self.depth = depth
        self.isRoot = isRoot
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.onMoveUp = onMoveUp
        self.onMoveDown = onMoveDown
        self.onRemoveRoot = onRemoveRoot
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.workspace = workspace
        self.showHidden = showHidden
    }

    private var isSelected: Bool {
        workspace.activePane.currentURL.standardizedFileURL == url
    }

    private var pathExists: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Button {
                    if pathExists {
                        toggleExpand()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(pathExists ? .secondary : .quaternary)
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!pathExists)

                Button {
                    if pathExists {
                        workspace.activePane.navigate(to: url)
                    } else {
                        workspace.showToast("目录不存在：\(url.path)", icon: "exclamationmark.triangle.fill", isError: true)
                    }
                } label: {
                    HStack(spacing: 6) {
                        if pathExists {
                            Image(nsImage: FileSystemService.shared.icon(for: url, size: 15))
                                .resizable()
                                .frame(width: 15, height: 15)
                        } else {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 15, height: 15)
                        }
                        Text(displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(pathExists ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, CGFloat(depth) * 14 + 4)
            .padding(.trailing, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isDropTargeted
                            ? Color.accentColor.opacity(0.22)
                            : (isSelected
                                ? Color.accentColor.opacity(0.16)
                                : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 1.2)
            )
            .id(url.path)
            .help(pathExists ? url.path : "\(url.path)（路径不存在，右键可移除）")
            .onHover { isHovered = $0 }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                guard pathExists else { return false }
                loadDroppedFileURLs(providers) { urls in
                    let optionHeld = NSEvent.modifierFlags.contains(.option)
                    let isCrossVol = urls.first.map { !FileSystemService.shared.sameVolume($0, url) } ?? false
                    workspace.handleDrop(urls: urls, onto: url, copy: optionHeld || isCrossVol)
                }
                return true
            }
            .contextMenu {
                if pathExists {
                    Button("在新标签页中打开") {
                        workspace.activePane.openNewTab(at: url)
                    }
                    if workspace.settings.isFavorite(url) {
                        Button("从快速访问移除") {
                            workspace.settings.removeFavorite(url)
                            workspace.showToast("已从快速访问移除", icon: "star.slash")
                        }
                    } else {
                        Button("固定到快速访问") {
                            workspace.settings.addFavorite(url)
                            workspace.showToast("已固定到快速访问", icon: "star.fill")
                        }
                    }
                    if !isRoot {
                        let inTree = workspace.settings.isFolderTreeRoot(url)
                        Button(inTree ? "从目录树根目录移除" : "添加到目录树根目录") {
                            if inTree {
                                workspace.settings.removeFolderTreeRoot(url)
                                workspace.showToast("已从目录树移除「\(displayName)」", icon: "folder.badge.minus")
                            } else if workspace.settings.addFolderTreeRoot(url) {
                                workspace.showToast("已将「\(displayName)」添加到目录树", icon: "folder.badge.plus")
                            }
                        }
                    }
                    Button("在终端中打开") {
                        SystemActions.openInTerminal(directory: url)
                    }
                    Button("在访达中显示") {
                        SystemActions.revealInFinder([url])
                    }
                }

                if isRoot {
                    if pathExists {
                        Divider()
                    }
                    if canMoveUp, let onMoveUp {
                        Button("上移") {
                            onMoveUp()
                        }
                    }
                    if canMoveDown, let onMoveDown {
                        Button("下移") {
                            onMoveDown()
                        }
                    }
                    if let onRemoveRoot {
                        Button("从目录树移除", role: .destructive) {
                            onRemoveRoot()
                        }
                    }
                }
            }

            if isExpanded && pathExists {
                if isLoadingChildren && children == nil {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("加载中…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.leading, CGFloat(depth + 1) * 14 + 22)
                    .padding(.vertical, 2)
                } else if let children {
                    ForEach(children) { child in
                        FolderTreeNodeView(
                            url: child.url,
                            displayName: child.name,
                            depth: depth + 1,
                            initiallyExpanded: false,
                            workspace: workspace,
                            showHidden: showHidden
                        )
                    }
                }
            }
        }
        .task(id: isExpanded) {
            if isExpanded && pathExists && children == nil {
                await loadChildren()
            }
        }
        .onChange(of: showHidden) { _, _ in
            if isExpanded && pathExists {
                Task { await loadChildren() }
            } else {
                children = nil
            }
        }
        .onChange(of: workspace.treeRevealRequest) { _, request in
            handleRevealRequest(request)
        }
        .onAppear {
            handleRevealRequest(workspace.treeRevealRequest)
        }
    }

    private func handleRevealRequest(_ request: TreeRevealRequest?) {
        guard let request, pathExists else { return }
        let targetPath = request.url.standardizedFileURL.path
        let selfPath = url.path
        let prefix = selfPath == "/" ? "/" : (selfPath + "/")
        if targetPath != selfPath && targetPath.hasPrefix(prefix) {
            if !isExpanded {
                isExpanded = true
            }
            if children == nil && !isLoadingChildren {
                Task { await loadChildren() }
            }
        }
    }

    private func toggleExpand() {
        withAnimation(.easeInOut(duration: 0.14)) {
            isExpanded.toggle()
        }
    }

    private func loadChildren() async {
        isLoadingChildren = true
        let folders = await FileSystemService.shared.listSubfolders(at: url, showHidden: showHidden)
        children = folders
        isLoadingChildren = false
    }
}
