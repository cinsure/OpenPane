import Foundation
import AppKit
import Combine

struct TabState: Identifiable, Hashable {
    let id: UUID
    var currentURL: URL
    var history: [URL]
    var historyIndex: Int

    init(url: URL) {
        self.id = UUID()
        self.currentURL = url.standardizedFileURL
        self.history = [url.standardizedFileURL]
        self.historyIndex = 0
    }

    var title: String {
        let path = currentURL.path
        if path == "/" { return "Macintosh HD" }
        let name = currentURL.lastPathComponent
        return name.isEmpty ? path : name
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }
    var canGoUp: Bool { currentURL.path != "/" }
}

enum UndoRecord {
    case rename(from: URL, to: URL)
    case batchRename(pairs: [(from: URL, to: URL)])
    case move(pairs: [(from: URL, to: URL)])
    case trash(pairs: [(original: URL, trashed: URL)])
    case created(urls: [URL])

    var label: String {
        switch self {
        case .rename: return "重命名"
        case .batchRename: return "批量重命名"
        case .move: return "移动"
        case .trash: return "移到废纸篓"
        case .created: return "新建/复制"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let text: String
    let isError: Bool
}

@MainActor
final class PaneController: ObservableObject, Identifiable {
    let id: Int
    @Published var tabs: [TabState]
    @Published var activeTabIndex: Int = 0
    @Published var items: [FileItem] = []
    @Published var displayedItems: [FileItem] = []
    @Published var selectedURLs: Set<URL> = []
    @Published var filterText: String = "" {
        didSet { applyFilter() }
    }
    @Published var searchSubfolders: Bool = false {
        didSet { applyFilter() }
    }
    @Published var isEditingAddressBar: Bool = false
    @Published var focusFilterTrigger: Int = 0
    @Published var pendingRenameURL: URL?
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let watcher = DirectoryWatcher()
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private weak var settings: AppSettings?

    init(id: Int, initialURL: URL, settings: AppSettings) {
        self.id = id
        self.tabs = [TabState(url: initialURL)]
        self.settings = settings
        reload()
    }

    var activeTab: TabState {
        get {
            let safeIndex = min(max(activeTabIndex, 0), tabs.count - 1)
            return tabs[safeIndex]
        }
        set {
            let safeIndex = min(max(activeTabIndex, 0), tabs.count - 1)
            tabs[safeIndex] = newValue
        }
    }

    var currentURL: URL {
        activeTab.currentURL
    }

    var selectedItems: [FileItem] {
        displayedItems.filter { selectedURLs.contains($0.url) }
    }

    var selectedTotalSize: Int64 {
        selectedItems.reduce(0) { $0 + ($1.isNavigableFolder ? 0 : $1.size) }
    }

    func navigate(to url: URL, recordHistory: Bool = true) {
        let target = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDir),
              isDir.boolValue else {
            return
        }

        if recordHistory && target != activeTab.currentURL {
            var tab = activeTab
            if tab.historyIndex < tab.history.count - 1 {
                tab.history.removeSubrange((tab.historyIndex + 1)...)
            }
            tab.history.append(target)
            tab.historyIndex = tab.history.count - 1
            tab.currentURL = target
            activeTab = tab
        } else {
            var tab = activeTab
            tab.currentURL = target
            activeTab = tab
        }

        selectedURLs.removeAll()
        filterText = ""
        searchSubfolders = false
        isEditingAddressBar = false
        reload()
    }

    func goBack() {
        guard activeTab.canGoBack else { return }
        var tab = activeTab
        tab.historyIndex -= 1
        tab.currentURL = tab.history[tab.historyIndex]
        activeTab = tab
        selectedURLs.removeAll()
        filterText = ""
        reload()
    }

    func goForward() {
        guard activeTab.canGoForward else { return }
        var tab = activeTab
        tab.historyIndex += 1
        tab.currentURL = tab.history[tab.historyIndex]
        activeTab = tab
        selectedURLs.removeAll()
        filterText = ""
        reload()
    }

    func goUp() {
        guard activeTab.canGoUp else { return }
        let previous = currentURL
        let parent = currentURL.deletingLastPathComponent()
        navigate(to: parent)
        selectedURLs = [previous]
    }

    func openNewTab(at url: URL? = nil) {
        let target = (url ?? currentURL).standardizedFileURL
        tabs.append(TabState(url: target))
        activeTabIndex = tabs.count - 1
        selectedURLs.removeAll()
        filterText = ""
        reload()
    }

    func selectTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        activeTabIndex = index
        selectedURLs.removeAll()
        filterText = ""
        reload()
    }

    func closeTab(at index: Int) {
        guard tabs.count > 1, index >= 0 && index < tabs.count else { return }
        tabs.remove(at: index)
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        }
        selectedURLs.removeAll()
        filterText = ""
        reload()
    }

    func reload(keepSelection: Bool = true) {
        guard let settings else { return }
        let url = currentURL
        let showHidden = settings.showHiddenFiles
        let sortField = settings.sortField
        let ascending = settings.sortAscending
        let foldersOnTop = settings.foldersOnTop

        watcher.watch(url: url) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reload(keepSelection: true)
            }
        }

        loadTask?.cancel()
        isLoading = true
        errorMessage = nil

        loadTask = Task { [weak self] in
            do {
                let loaded = try await FileSystemService.shared.listDirectory(
                    at: url,
                    showHidden: showHidden,
                    sortField: sortField,
                    ascending: ascending,
                    foldersOnTop: foldersOnTop
                )
                guard !Task.isCancelled, let self else { return }
                self.items = loaded
                if keepSelection {
                    let valid = Set(loaded.map(\.url))
                    self.selectedURLs = self.selectedURLs.intersection(valid)
                } else {
                    self.selectedURLs.removeAll()
                }
                self.isLoading = false
                self.applyFilter()
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.items = []
                self.displayedItems = []
                self.isLoading = false
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func applyFilter() {
        searchTask?.cancel()
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            displayedItems = items
            return
        }

        if !searchSubfolders {
            let lower = query.lowercased()
            displayedItems = items.filter { $0.name.lowercased().contains(lower) }
            return
        }

        guard let settings else { return }
        let root = currentURL
        let showHidden = settings.showHiddenFiles
        let sortField = settings.sortField
        let ascending = settings.sortAscending
        let foldersOnTop = settings.foldersOnTop

        isLoading = true
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            let results = await FileSystemService.shared.searchRecursively(
                in: root,
                query: query,
                showHidden: showHidden
            )
            guard !Task.isCancelled, let self else { return }
            self.displayedItems = FileSystemService.sort(
                results,
                by: sortField,
                ascending: ascending,
                foldersOnTop: foldersOnTop
            )
            self.isLoading = false
        }
    }

    func selectAll() {
        selectedURLs = Set(displayedItems.map(\.url))
    }

    func activateItem(_ item: FileItem) {
        if item.isNavigableFolder {
            navigate(to: item.url)
        } else {
            SystemActions.openItem(item.url)
        }
    }

    func restoreTabs(paths: [String], activeIndex: Int) {
        let validURLs = paths
            .map { URL(fileURLWithPath: $0).standardizedFileURL }
            .filter { url in
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
            }

        guard !validURLs.isEmpty else { return }
        self.tabs = validURLs.map { TabState(url: $0) }
        self.activeTabIndex = min(max(activeIndex, 0), self.tabs.count - 1)
        self.selectedURLs.removeAll()
        self.filterText = ""
        self.searchSubfolders = false
        reload()
    }
}

@MainActor
final class WorkspaceStore: ObservableObject {
    let settings: AppSettings
    let clipboard: ClipboardService

    @Published var panes: [PaneController]
    @Published var activePaneIndex: Int = 0
    @Published var volumes: [VolumeInfo] = []
    @Published var inspectorItem: FileItem?
    @Published var batchRenameItems: [FileItem]?
    @Published var archiveBrowserURL: URL?
    @Published var showSaveWorkspacePrompt: Bool = false
    @Published var stashURLs: [URL] = []
    @Published var toast: ToastMessage?
    @Published private(set) var undoStack: [UndoRecord] = []

    private var cancellables = Set<AnyCancellable>()
    private var toastTask: Task<Void, Never>?

    init(settings: AppSettings? = nil, clipboard: ClipboardService? = nil) {
        let resolvedSettings = settings ?? .shared
        let resolvedClipboard = clipboard ?? .shared
        self.settings = resolvedSettings
        self.clipboard = resolvedClipboard

        let home = FileManager.default.homeDirectoryForCurrentUser
        let desktop = home.appendingPathComponent("Desktop")
        let downloads = home.appendingPathComponent("Downloads")
        let documents = home.appendingPathComponent("Documents")

        let initialDirs: [URL] = [
            home,
            FileManager.default.fileExists(atPath: downloads.path) ? downloads : home,
            FileManager.default.fileExists(atPath: desktop.path) ? desktop : home,
            FileManager.default.fileExists(atPath: documents.path) ? documents : home
        ]

        self.panes = initialDirs.enumerated().map { idx, dir in
            PaneController(id: idx, initialURL: dir, settings: resolvedSettings)
        }

        refreshVolumes()
        bindSettingsChanges()
        observeVolumeNotifications()
    }

    var activePane: PaneController {
        let count = settings.layoutMode.paneCount
        let safeIdx = min(max(activePaneIndex, 0), count - 1)
        return panes[safeIdx]
    }

    var visiblePanes: [PaneController] {
        Array(panes.prefix(settings.layoutMode.paneCount))
    }

    func setActivePane(_ index: Int) {
        let maxIdx = settings.layoutMode.paneCount - 1
        activePaneIndex = min(max(index, 0), maxIdx)
        QuickLookService.shared.updateSelectionIfVisible(urls: Array(activePane.selectedURLs))
    }

    func cycleActivePane() {
        let count = settings.layoutMode.paneCount
        guard count > 1 else { return }
        activePaneIndex = (activePaneIndex + 1) % count
    }

    func setLayout(_ mode: PaneLayoutMode) {
        settings.layoutMode = mode
        if activePaneIndex >= mode.paneCount {
            activePaneIndex = mode.paneCount - 1
        }
    }

    func refreshVolumes() {
        volumes = FileSystemService.shared.mountedVolumes()
    }

    func reloadAllPanes() {
        for pane in panes {
            pane.reload(keepSelection: true)
        }
    }

    func reloadPanes(affecting directories: [URL]) {
        let standardized = Set(directories.map(\.standardizedFileURL))
        for pane in panes {
            if standardized.contains(pane.currentURL.standardizedFileURL) {
                pane.reload(keepSelection: true)
            }
        }
    }

    // MARK: - User Actions

    func showToast(_ text: String, icon: String = "checkmark.circle.fill", isError: Bool = false) {
        toastTask?.cancel()
        toast = ToastMessage(icon: icon, text: text, isError: isError)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func copySelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        clipboard.copy(urls)
        showToast("已复制 \(urls.count) 个项目", icon: "doc.on.doc")
    }

    func cutSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        clipboard.cut(urls)
        showToast("已剪切 \(urls.count) 个项目", icon: "scissors")
    }

    func paste(into directory: URL? = nil, pane: PaneController? = nil) {
        let targetPane = pane ?? activePane
        let destination = directory ?? targetPane.currentURL
        let payload = clipboard.effectivePastePayload()
        guard !payload.urls.isEmpty else { return }

        do {
            let sourceDirs = payload.urls.map { $0.deletingLastPathComponent() }
            switch payload.operation {
            case .copy:
                let created = try FileSystemService.shared.copyItems(payload.urls, to: destination)
                undoStack.append(.created(urls: created))
                reloadPanes(affecting: [destination])
                targetPane.selectedURLs = Set(created)
                showToast("已粘贴 \(created.count) 个项目", icon: "doc.on.clipboard")

            case .cut:
                let moved = try FileSystemService.shared.moveItems(payload.urls, to: destination)
                clipboard.clearCutIfNeeded()
                if !moved.isEmpty {
                    undoStack.append(.move(pairs: moved))
                    reloadPanes(affecting: sourceDirs + [destination])
                    targetPane.selectedURLs = Set(moved.map(\.to))
                    showToast("已移动 \(moved.count) 个项目", icon: "arrow.right.doc.on.clipboard")
                }
            }
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func handleDrop(urls: [URL], onto destination: URL, copy: Bool) {
        guard !urls.isEmpty else { return }
        do {
            let sourceDirs = urls.map { $0.deletingLastPathComponent() }
            if copy {
                let created = try FileSystemService.shared.copyItems(urls, to: destination)
                undoStack.append(.created(urls: created))
                reloadPanes(affecting: [destination])
                showToast("已复制 \(created.count) 个项目到「\(destination.lastPathComponent)」", icon: "plus.square.on.square")
            } else {
                let moved = try FileSystemService.shared.moveItems(urls, to: destination)
                if !moved.isEmpty {
                    undoStack.append(.move(pairs: moved))
                    reloadPanes(affecting: sourceDirs + [destination])
                    showToast("已移动 \(moved.count) 个项目到「\(destination.lastPathComponent)」", icon: "folder.badge.plus")
                }
            }
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func createNewFolder(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let created = try FileSystemService.shared.createFolder(in: target.currentURL)
            undoStack.append(.created(urls: [created]))
            reloadPanes(affecting: [target.currentURL])
            target.selectedURLs = [created]
            target.pendingRenameURL = created
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func createNewFile(template: NewFileTemplate, in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let created = try FileSystemService.shared.createFile(in: target.currentURL, template: template)
            undoStack.append(.created(urls: [created]))
            reloadPanes(affecting: [target.currentURL])
            target.selectedURLs = [created]
            target.pendingRenameURL = created
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func renameItem(at url: URL, to newName: String, in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let renamed = try FileSystemService.shared.rename(itemAt: url, to: newName)
            if renamed != url {
                undoStack.append(.rename(from: url, to: renamed))
                reloadPanes(affecting: [url.deletingLastPathComponent()])
                target.selectedURLs = [renamed]
            }
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func duplicateSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        do {
            let created = try FileSystemService.shared.duplicateItems(urls)
            undoStack.append(.created(urls: created))
            reloadPanes(affecting: [target.currentURL])
            target.selectedURLs = Set(created)
            showToast("已创建 \(created.count) 个副本", icon: "plus.square.on.square")
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func trashSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        do {
            let trashed = try FileSystemService.shared.trashItems(urls)
            if !trashed.isEmpty {
                undoStack.append(.trash(pairs: trashed))
            }
            target.selectedURLs.removeAll()
            reloadPanes(affecting: [target.currentURL])
            showToast("已移到废纸篓（\(urls.count) 项）", icon: "trash")
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func undoLastOperation() {
        guard let record = undoStack.popLast() else {
            showToast("没有可撤销的操作", icon: "arrow.uturn.backward")
            return
        }
        let fm = FileManager.default
        do {
            var affectedDirs: [URL] = []
            switch record {
            case .rename(let from, let to):
                try fm.moveItem(at: to, to: from)
                affectedDirs.append(from.deletingLastPathComponent())

            case .batchRename(let pairs):
                var staged: [(temp: URL, target: URL)] = []
                for pair in pairs.reversed() where fm.fileExists(atPath: pair.to.path) {
                    let temp = pair.to.deletingLastPathComponent()
                        .appendingPathComponent(".openpane_undo_\(UUID().uuidString)")
                    try fm.moveItem(at: pair.to, to: temp)
                    staged.append((temp, pair.from))
                }
                for entry in staged {
                    try fm.moveItem(at: entry.temp, to: entry.target)
                    affectedDirs.append(entry.target.deletingLastPathComponent())
                }

            case .move(let pairs):
                for pair in pairs.reversed() {
                    if fm.fileExists(atPath: pair.to.path) {
                        try fm.moveItem(at: pair.to, to: pair.from)
                        affectedDirs.append(pair.from.deletingLastPathComponent())
                        affectedDirs.append(pair.to.deletingLastPathComponent())
                    }
                }

            case .trash(let pairs):
                for pair in pairs.reversed() {
                    if fm.fileExists(atPath: pair.trashed.path) {
                        try fm.moveItem(at: pair.trashed, to: pair.original)
                        affectedDirs.append(pair.original.deletingLastPathComponent())
                    }
                }

            case .created(let urls):
                for url in urls.reversed() {
                    if fm.fileExists(atPath: url.path) {
                        var out: NSURL?
                        try fm.trashItem(at: url, resultingItemURL: &out)
                        affectedDirs.append(url.deletingLastPathComponent())
                    }
                }
            }
            reloadPanes(affecting: affectedDirs)
            showToast("已撤销：\(record.label)", icon: "arrow.uturn.backward.circle.fill")
        } catch {
            showToast("撤销失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func triggerQuickLook(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        QuickLookService.shared.togglePreview(for: urls)
    }

    func triggerRenameSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        guard let first = target.selectedItems.first else { return }
        target.pendingRenameURL = first.url
    }

    func openInfoForSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        if let first = target.selectedItems.first {
            inspectorItem = first
        } else if let current = FileItem.from(url: target.currentURL) {
            inspectorItem = current
        }
    }

    // MARK: - Batch Rename

    func openBatchRename(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let items = target.selectedItems
        guard !items.isEmpty else {
            showToast("请先选择要批量重命名的项目", icon: "textformat.abc")
            return
        }
        batchRenameItems = items
    }

    func applyBatchRename(rows: [BatchRenamePreviewRow]) {
        do {
            let pairs = try BatchRenameService.execute(rows: rows)
            guard !pairs.isEmpty else {
                batchRenameItems = nil
                return
            }
            undoStack.append(.batchRename(pairs: pairs))
            let dirs = pairs.map { $0.to.deletingLastPathComponent() }
            reloadPanes(affecting: dirs)
            activePane.selectedURLs = Set(pairs.map(\.to))
            batchRenameItems = nil
            showToast("已批量重命名 \(pairs.count) 个项目", icon: "checkmark.circle.fill")
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    // MARK: - Archive Operations

    func openArchiveBrowser(for url: URL) {
        guard ArchiveService.shared.isArchive(url) else {
            showToast("该文件不是受支持的压缩包", icon: "archivebox", isError: true)
            return
        }
        archiveBrowserURL = url
    }

    func compressSelectedToZip(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        let dir = target.currentURL
        guard !urls.isEmpty else { return }

        showToast("正在压缩 \(urls.count) 个项目…", icon: "archivebox")
        Task {
            do {
                let zipURL = try await ArchiveService.shared.compressToZip(items: urls, in: dir)
                undoStack.append(.created(urls: [zipURL]))
                reloadPanes(affecting: [dir])
                target.selectedURLs = [zipURL]
                showToast("已生成 \(zipURL.lastPathComponent)", icon: "archivebox.fill")
            } catch {
                showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
            }
        }
    }

    func extractArchive(_ archiveURL: URL, to destinationDir: URL? = nil, createSubfolder: Bool) {
        let dest = destinationDir ?? activePane.currentURL
        showToast("正在解压 \(archiveURL.lastPathComponent)…", icon: "archivebox")
        Task {
            do {
                let outURL = try await ArchiveService.shared.extract(
                    archiveURL: archiveURL,
                    to: dest,
                    createSubfolder: createSubfolder
                )
                reloadPanes(affecting: [dest])
                if createSubfolder {
                    activePane.selectedURLs = [outURL]
                }
                showToast("解压完成", icon: "checkmark.circle.fill")
            } catch {
                showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
            }
        }
    }

    // MARK: - File Stash Shelf

    func addToStash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        var added = 0
        for url in urls {
            let std = url.standardizedFileURL
            if !stashURLs.contains(std) {
                stashURLs.append(std)
                added += 1
            }
        }
        settings.showStashShelf = true
        if added > 0 {
            showToast("已暂存 \(added) 个项目", icon: "tray.and.arrow.down.fill")
        }
    }

    func removeFromStash(_ url: URL) {
        stashURLs.removeAll { $0 == url.standardizedFileURL }
    }

    func clearStash() {
        stashURLs.removeAll()
    }

    func applyStashToActivePane(move: Bool) {
        let existing = stashURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else {
            stashURLs.removeAll()
            return
        }
        handleDrop(urls: existing, onto: activePane.currentURL, copy: !move)
        if move {
            stashURLs.removeAll()
        }
    }

    // MARK: - Workspace Presets

    func saveCurrentWorkspace(named rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        let tabPaths = panes.map { pane in
            pane.tabs.map(\.currentURL.path)
        }
        let activeIndices = panes.map(\.activeTabIndex)

        let preset = WorkspacePreset(
            name: name,
            layoutMode: settings.layoutMode,
            paneTabPaths: tabPaths,
            activeTabIndices: activeIndices
        )
        settings.workspacePresets.removeAll { $0.name == name }
        settings.workspacePresets.append(preset)
        showToast("已保存工作区「\(name)」", icon: "square.stack.3d.up.fill")
    }

    func applyWorkspacePreset(_ preset: WorkspacePreset) {
        setLayout(preset.layoutMode)
        for (idx, pane) in panes.enumerated() {
            if idx < preset.paneTabPaths.count {
                let tabIdx = idx < preset.activeTabIndices.count ? preset.activeTabIndices[idx] : 0
                pane.restoreTabs(paths: preset.paneTabPaths[idx], activeIndex: tabIdx)
            }
        }
        showToast("已切换到工作区「\(preset.name)」", icon: "square.stack.3d.up.fill")
    }

    func deleteWorkspacePreset(_ preset: WorkspacePreset) {
        settings.workspacePresets.removeAll { $0.id == preset.id }
        showToast("已删除工作区「\(preset.name)」", icon: "trash")
    }

    // MARK: - Private Bindings

    private func bindSettingsChanges() {
        Publishers.Merge4(
            settings.$sortField.map { _ in () },
            settings.$sortAscending.map { _ in () },
            settings.$foldersOnTop.map { _ in () },
            settings.$showHiddenFiles.map { _ in () }
        )
        .dropFirst()
        .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
        .sink { [weak self] in
            self?.reloadAllPanes()
        }
        .store(in: &cancellables)
    }

    private func observeVolumeNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didMountNotification)
            .merge(with: center.publisher(for: NSWorkspace.didUnmountNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshVolumes()
            }
            .store(in: &cancellables)
    }
}
