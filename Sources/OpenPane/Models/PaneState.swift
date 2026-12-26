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

enum SelectionClickMode: Equatable {
    /// Plain left-click: select only clicked item and set anchor
    case replace
    /// Ctrl+Click (Windows) or Cmd+Click (macOS): toggle clicked item and update anchor
    case toggle
    /// Shift+Click: select contiguous range [anchor...clicked], preserving anchor
    case rangeReplace
    /// Ctrl+Shift+Click or Cmd+Shift+Click: add contiguous range [anchor...clicked] to existing selection
    case rangeAdd

    static func from(modifierFlags flags: NSEvent.ModifierFlags) -> SelectionClickMode {
        let relevant = flags.intersection(.deviceIndependentFlagsMask)
        let hasToggle = relevant.contains(.command) || relevant.contains(.control)
        let hasShift = relevant.contains(.shift)
        switch (hasShift, hasToggle) {
        case (true, true): return .rangeAdd
        case (true, false): return .rangeReplace
        case (false, true): return .toggle
        case (false, false): return .replace
        }
    }
}

enum MarqueeSelectionMode: Equatable {
    /// Plain drag: replace selection with items intersecting the marquee
    case replace
    /// Shift+drag: add intersecting items to base selection
    case add
    /// Ctrl+drag or Cmd+drag: toggle intersecting items against base selection
    case toggle

    static func from(modifierFlags flags: NSEvent.ModifierFlags) -> MarqueeSelectionMode {
        let relevant = flags.intersection(.deviceIndependentFlagsMask)
        if relevant.contains(.command) || relevant.contains(.control) {
            return .toggle
        }
        if relevant.contains(.shift) {
            return .add
        }
        return .replace
    }
}

@MainActor
final class PaneController: ObservableObject, Identifiable {
    let id: Int
    @Published var tabs: [TabState]
    @Published var activeTabIndex: Int = 0
    @Published var items: [FileItem] = []
    @Published var displayedItems: [FileItem] = []
    @Published var selectedURLs: Set<URL> = []
    @Published var focusedURL: URL?
    var selectionAnchorURL: URL?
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
    @Published private(set) var closedTabURLs: [URL] = []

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

        clearSelection()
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
        clearSelection()
        filterText = ""
        reload()
    }

    func goForward() {
        guard activeTab.canGoForward else { return }
        var tab = activeTab
        tab.historyIndex += 1
        tab.currentURL = tab.history[tab.historyIndex]
        activeTab = tab
        clearSelection()
        filterText = ""
        reload()
    }

    func navigateToHistory(index: Int) {
        guard index >= 0 && index < activeTab.history.count else { return }
        var tab = activeTab
        tab.historyIndex = index
        tab.currentURL = tab.history[index]
        activeTab = tab
        clearSelection()
        filterText = ""
        reload()
    }

    func goUp() {
        guard activeTab.canGoUp else { return }
        let previous = currentURL
        let parent = currentURL.deletingLastPathComponent()
        navigate(to: parent)
        selectedURLs = [previous]
        selectionAnchorURL = previous
        focusedURL = previous
    }

    func openNewTab(at url: URL? = nil, activate: Bool = true) {
        let target = (url ?? currentURL).standardizedFileURL
        tabs.append(TabState(url: target))
        if activate {
            activeTabIndex = tabs.count - 1
            clearSelection()
            filterText = ""
            reload()
        }
    }

    func duplicateTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        let sourceURL = tabs[index].currentURL
        let insertIndex = index + 1
        tabs.insert(TabState(url: sourceURL), at: insertIndex)
        activeTabIndex = insertIndex
        clearSelection()
        filterText = ""
        reload()
    }

    func selectTab(at index: Int) {
        guard index >= 0 && index < tabs.count else { return }
        activeTabIndex = index
        clearSelection()
        filterText = ""
        reload()
    }

    func closeTab(at index: Int) {
        guard tabs.count > 1, index >= 0 && index < tabs.count else { return }
        let closed = tabs.remove(at: index)
        closedTabURLs.append(closed.currentURL)
        if closedTabURLs.count > 20 {
            closedTabURLs.removeFirst(closedTabURLs.count - 20)
        }
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
        } else if index < activeTabIndex {
            activeTabIndex -= 1
        }
        clearSelection()
        filterText = ""
        reload()
    }

    func closeOtherTabs(keeping index: Int) {
        guard index >= 0 && index < tabs.count, tabs.count > 1 else { return }
        let kept = tabs[index]
        for (idx, tab) in tabs.enumerated() where idx != index {
            closedTabURLs.append(tab.currentURL)
        }
        if closedTabURLs.count > 20 {
            closedTabURLs.removeFirst(closedTabURLs.count - 20)
        }
        tabs = [kept]
        activeTabIndex = 0
        clearSelection()
        filterText = ""
        reload()
    }

    func closeTabsToRight(of index: Int) {
        guard index >= 0 && index < tabs.count - 1 else { return }
        let removed = tabs[(index + 1)...]
        for tab in removed {
            closedTabURLs.append(tab.currentURL)
        }
        if closedTabURLs.count > 20 {
            closedTabURLs.removeFirst(closedTabURLs.count - 20)
        }
        tabs.removeSubrange((index + 1)...)
        if activeTabIndex >= tabs.count {
            activeTabIndex = tabs.count - 1
            clearSelection()
            filterText = ""
            reload()
        }
    }

    @discardableResult
    func reopenClosedTab() -> Bool {
        while let url = closedTabURLs.popLast() {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                openNewTab(at: url, activate: true)
                return true
            }
        }
        return false
    }

    func moveTab(from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex >= 0 && sourceIndex < tabs.count,
              destinationIndex >= 0 && destinationIndex < tabs.count,
              sourceIndex != destinationIndex else { return }
        let activeID = activeTab.id
        let moved = tabs.remove(at: sourceIndex)
        tabs.insert(moved, at: destinationIndex)
        if let newActive = tabs.firstIndex(where: { $0.id == activeID }) {
            activeTabIndex = newActive
        }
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
                    if let anchor = self.selectionAnchorURL, !valid.contains(anchor) {
                        self.selectionAnchorURL = nil
                    }
                    if let focused = self.focusedURL, !valid.contains(focused) {
                        self.focusedURL = nil
                    }
                } else {
                    self.clearSelection()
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

        let parsed = SearchQuery.parse(query)
        guard !parsed.isEmpty else {
            displayedItems = items
            return
        }

        if !searchSubfolders {
            let now = Date()
            let metadataMatches = items.filter { parsed.matchesMetadata($0, now: now) }
            if !parsed.requiresContentSearch {
                displayedItems = metadataMatches
                return
            }

            isLoading = true
            searchTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                let matched = await Task.detached(priority: .userInitiated) {
                    metadataMatches.filter { parsed.matchesContent(of: $0) }
                }.value
                guard !Task.isCancelled, let self else { return }
                self.displayedItems = matched
                self.isLoading = false
            }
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

    // MARK: - Selection Engine (Windows Explorer + macOS Finder Semantics)

    func clearSelection() {
        selectedURLs.removeAll()
        selectionAnchorURL = nil
        focusedURL = nil
        QuickLookService.shared.updateSelectionIfVisible(urls: [])
    }

    func selectAll() {
        selectedURLs = Set(displayedItems.map(\.url))
        if selectionAnchorURL == nil {
            selectionAnchorURL = displayedItems.first?.url
        }
        if focusedURL == nil {
            focusedURL = displayedItems.last?.url
        }
        QuickLookService.shared.updateSelectionIfVisible(urls: Array(selectedURLs))
    }

    func invertSelection() {
        let all = Set(displayedItems.map(\.url))
        selectedURLs = all.subtracting(selectedURLs)
        if let anchor = selectionAnchorURL, !all.contains(anchor) {
            selectionAnchorURL = nil
        }
        if let focused = focusedURL, !all.contains(focused) {
            focusedURL = nil
        }
        QuickLookService.shared.updateSelectionIfVisible(urls: Array(selectedURLs))
    }

    func handleItemClick(_ url: URL, mode: SelectionClickMode) {
        guard let clickedIndex = displayedItems.firstIndex(where: { $0.url == url }) else {
            return
        }

        switch mode {
        case .replace:
            selectedURLs = [url]
            selectionAnchorURL = url
            focusedURL = url

        case .toggle:
            if selectedURLs.contains(url) {
                selectedURLs.remove(url)
            } else {
                selectedURLs.insert(url)
            }
            selectionAnchorURL = url
            focusedURL = url

        case .rangeReplace:
            let anchorIndex = resolvedAnchorIndex(fallback: clickedIndex)
            selectionAnchorURL = displayedItems[anchorIndex].url
            let lower = min(anchorIndex, clickedIndex)
            let upper = max(anchorIndex, clickedIndex)
            selectedURLs = Set(displayedItems[lower...upper].map(\.url))
            focusedURL = url

        case .rangeAdd:
            let anchorIndex = resolvedAnchorIndex(fallback: clickedIndex)
            selectionAnchorURL = displayedItems[anchorIndex].url
            let lower = min(anchorIndex, clickedIndex)
            let upper = max(anchorIndex, clickedIndex)
            selectedURLs.formUnion(displayedItems[lower...upper].map(\.url))
            focusedURL = url
        }

        QuickLookService.shared.updateSelectionIfVisible(urls: Array(selectedURLs))
    }

    func applyMarqueeSelection(
        intersecting urls: Set<URL>,
        baseSelection: Set<URL>,
        mode: MarqueeSelectionMode
    ) {
        switch mode {
        case .replace:
            selectedURLs = urls
        case .add:
            selectedURLs = baseSelection.union(urls)
        case .toggle:
            selectedURLs = baseSelection.symmetricDifference(urls)
        }

        if !urls.isEmpty {
            if selectionAnchorURL == nil,
               let firstHit = displayedItems.first(where: { urls.contains($0.url) }) {
                selectionAnchorURL = firstHit.url
            }
            if let lastHit = displayedItems.last(where: { urls.contains($0.url) }) {
                focusedURL = lastHit.url
            }
        }
        QuickLookService.shared.updateSelectionIfVisible(urls: Array(selectedURLs))
    }

    @discardableResult
    func moveSelection(delta: Int, extending: Bool) -> Int? {
        guard !displayedItems.isEmpty else { return nil }

        let currentIndex = resolvedFocusIndex(preferLastForPositiveDelta: delta >= 0)
        let nextIndex: Int
        if let currentIndex {
            nextIndex = min(max(currentIndex + delta, 0), displayedItems.count - 1)
        } else {
            nextIndex = delta >= 0 ? 0 : (displayedItems.count - 1)
        }

        let targetURL = displayedItems[nextIndex].url
        if extending {
            let anchorIndex = resolvedAnchorIndex(fallback: currentIndex ?? nextIndex)
            selectionAnchorURL = displayedItems[anchorIndex].url
            let lower = min(anchorIndex, nextIndex)
            let upper = max(anchorIndex, nextIndex)
            selectedURLs = Set(displayedItems[lower...upper].map(\.url))
            focusedURL = targetURL
        } else {
            selectedURLs = [targetURL]
            selectionAnchorURL = targetURL
            focusedURL = targetURL
        }

        QuickLookService.shared.updateSelectionIfVisible(urls: Array(selectedURLs))
        return nextIndex
    }

    @discardableResult
    func moveSelectionToBoundary(isEnd: Bool, extending: Bool) -> Int? {
        guard !displayedItems.isEmpty else { return nil }
        let targetIndex = isEnd ? displayedItems.count - 1 : 0
        let targetURL = displayedItems[targetIndex].url
        handleItemClick(targetURL, mode: extending ? .rangeReplace : .replace)
        return targetIndex
    }

    @discardableResult
    func moveFocusOnly(delta: Int) -> Int? {
        guard !displayedItems.isEmpty else { return nil }
        let currentIndex = resolvedFocusIndex(preferLastForPositiveDelta: delta >= 0)
        let nextIndex: Int
        if let currentIndex {
            nextIndex = min(max(currentIndex + delta, 0), displayedItems.count - 1)
        } else {
            nextIndex = delta >= 0 ? 0 : (displayedItems.count - 1)
        }
        focusedURL = displayedItems[nextIndex].url
        return nextIndex
    }

    func toggleFocusedSelection() {
        guard !displayedItems.isEmpty else { return }
        if let focused = focusedURL, displayedItems.contains(where: { $0.url == focused }) {
            handleItemClick(focused, mode: .toggle)
        } else if let first = displayedItems.first {
            handleItemClick(first.url, mode: .toggle)
        }
    }

    private func resolvedAnchorIndex(fallback: Int) -> Int {
        if let anchor = selectionAnchorURL,
           let idx = displayedItems.firstIndex(where: { $0.url == anchor }) {
            return idx
        }
        if let focused = focusedURL,
           let idx = displayedItems.firstIndex(where: { $0.url == focused }) {
            return idx
        }
        if let firstSelected = displayedItems.firstIndex(where: { selectedURLs.contains($0.url) }) {
            return firstSelected
        }
        return fallback
    }

    private func resolvedFocusIndex(preferLastForPositiveDelta: Bool) -> Int? {
        if let focused = focusedURL,
           let idx = displayedItems.firstIndex(where: { $0.url == focused }) {
            return idx
        }
        if let anchor = selectionAnchorURL,
           let idx = displayedItems.firstIndex(where: { $0.url == anchor }) {
            return idx
        }
        if preferLastForPositiveDelta {
            return displayedItems.lastIndex(where: { selectedURLs.contains($0.url) })
        } else {
            return displayedItems.firstIndex(where: { selectedURLs.contains($0.url) })
        }
    }

    func insertNewlyCreatedItem(at rawURL: URL) {
        let url = rawURL.resolvedFileURL
        if !filterText.isEmpty || searchSubfolders {
            filterText = ""
            searchSubfolders = false
        }

        if let newItem = FileItem.from(url: url) {
            var updated = items.filter { $0.url.resolvedFileURL != url }
            updated.append(newItem)
            if let settings {
                updated = FileSystemService.sort(
                    updated,
                    by: settings.sortField,
                    ascending: settings.sortAscending,
                    foldersOnTop: settings.foldersOnTop
                )
            }
            items = updated
            displayedItems = updated
        }

        selectedURLs = [url]
        selectionAnchorURL = url
        focusedURL = url
        pendingRenameURL = url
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

struct PermanentDeleteRequest: Identifiable {
    let id = UUID()
    let urls: [URL]
    let pane: PaneController
}

struct TreeRevealRequest: Equatable {
    let id = UUID()
    let url: URL
}

@MainActor
final class WorkspaceStore: ObservableObject {
    let settings: AppSettings
    let clipboard: ClipboardService

    @Published var panes: [PaneController]
    @Published var activePaneIndex: Int = 0
    @Published var volumes: [VolumeInfo] = []
    @Published var inspectorItems: [FileItem]?
    @Published var batchRenameItems: [FileItem]?
    @Published var archiveBrowserURL: URL?
    @Published var showSaveWorkspacePrompt: Bool = false
    @Published var stashURLs: [URL] = []
    @Published var toast: ToastMessage?
    @Published private(set) var undoStack: [UndoRecord] = []
    @Published private(set) var redoStack: [UndoRecord] = []
    @Published var activeTransfer: TransferProgressSnapshot?
    @Published var activeConflict: FileConflictInfo?
    @Published var pendingPermanentDelete: PermanentDeleteRequest?
    @Published var treeRevealRequest: TreeRevealRequest?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private var activeTransferControl: TransferControl?
    private var conflictContinuation: CheckedContinuation<ConflictResolution, Never>?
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
        let clamped = min(max(index, 0), maxIdx)
        if activePaneIndex != clamped {
            activePaneIndex = clamped
            QuickLookService.shared.updateSelectionIfVisible(urls: Array(activePane.selectedURLs))
            if settings.autoRevealInTree {
                revealCurrentDirectoryInTree()
            }
        }
    }

    func revealCurrentDirectoryInTree(url: URL? = nil) {
        let target = (url ?? activePane.currentURL).standardizedFileURL
        treeRevealRequest = TreeRevealRequest(url: target)
    }

    private func pushUndo(_ record: UndoRecord) {
        undoStack.append(record)
        redoStack.removeAll()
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

        let operation: TransferOperationKind = payload.operation == .cut ? .move : .copy
        let shouldClearCut = payload.operation == .cut

        Task { [weak self] in
            guard let self else { return }
            let result = await self.performTransfer(
                sources: payload.urls,
                to: destination,
                operation: operation,
                targetPane: targetPane
            )
            if shouldClearCut, let result, !result.wasCancelled {
                self.clipboard.clearCutIfNeeded()
            }
        }
    }

    func handleDrop(urls: [URL], onto destination: URL, copy: Bool) {
        guard !urls.isEmpty else { return }
        let targetPane = panes.first(where: { $0.currentURL.standardizedFileURL == destination.standardizedFileURL })
        Task { [weak self] in
            guard let self else { return }
            _ = await self.performTransfer(
                sources: urls,
                to: destination,
                operation: copy ? .copy : .move,
                targetPane: targetPane
            )
        }
    }

    @discardableResult
    func performTransfer(
        sources: [URL],
        to destination: URL,
        operation: TransferOperationKind,
        targetPane: PaneController? = nil,
        conflictHandler: (@Sendable (FileConflictInfo) async -> ConflictResolution)? = nil
    ) async -> TransferResult? {
        guard !sources.isEmpty else { return nil }
        let control = TransferControl()
        activeTransferControl = control
        let sourceDirs = sources.map { $0.deletingLastPathComponent() }

        defer {
            activeTransfer = nil
            activeTransferControl = nil
        }

        do {
            let result = try await TransferService.shared.executeTransfer(
                sources: sources,
                to: destination,
                operation: operation,
                control: control,
                onProgress: { [weak self] snapshot in
                    Task { @MainActor [weak self] in
                        self?.activeTransfer = snapshot
                    }
                },
                onConflict: conflictHandler ?? { [weak self] info in
                    guard let self else {
                        return ConflictResolution(decision: .cancel, applyToAll: false)
                    }
                    return await self.promptConflictResolution(info)
                }
            )

            switch operation {
            case .copy:
                if !result.createdURLs.isEmpty {
                    pushUndo(.created(urls: result.createdURLs))
                    reloadPanes(affecting: [destination])
                    targetPane?.selectedURLs = Set(result.createdURLs)
                }
                if result.wasCancelled {
                    showToast("已取消复制（已完成 \(result.createdURLs.count) 项）", icon: "xmark.circle")
                } else if !result.createdURLs.isEmpty {
                    let skipNote = result.skippedCount > 0 ? "，跳过 \(result.skippedCount) 项" : ""
                    showToast("已复制 \(result.createdURLs.count) 个项目\(skipNote)", icon: "doc.on.clipboard")
                } else if result.skippedCount > 0 {
                    showToast("已跳过 \(result.skippedCount) 个重名项目", icon: "forward.fill")
                }

            case .move:
                if !result.movedPairs.isEmpty {
                    pushUndo(.move(pairs: result.movedPairs))
                    reloadPanes(affecting: sourceDirs + [destination])
                    targetPane?.selectedURLs = Set(result.movedPairs.map(\.to))
                }
                if result.wasCancelled {
                    showToast("已取消移动（已完成 \(result.movedPairs.count) 项）", icon: "xmark.circle")
                } else if !result.movedPairs.isEmpty {
                    let skipNote = result.skippedCount > 0 ? "，跳过 \(result.skippedCount) 项" : ""
                    showToast("已移动 \(result.movedPairs.count) 个项目\(skipNote)", icon: "arrow.right.doc.on.clipboard")
                } else if result.skippedCount > 0 {
                    showToast("已跳过 \(result.skippedCount) 个重名项目", icon: "forward.fill")
                }
            }

            return result
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
            return nil
        }
    }

    private func promptConflictResolution(_ info: FileConflictInfo) async -> ConflictResolution {
        await withCheckedContinuation { continuation in
            self.conflictContinuation = continuation
            self.activeConflict = info
        }
    }

    func resolveActiveConflict(_ resolution: ConflictResolution) {
        let cont = conflictContinuation
        conflictContinuation = nil
        activeConflict = nil
        cont?.resume(returning: resolution)
    }

    func toggleActiveTransferPause() {
        guard let control = activeTransferControl else { return }
        let paused = control.togglePause()
        if let snap = activeTransfer {
            activeTransfer = TransferProgressSnapshot(
                id: snap.id,
                operation: snap.operation,
                destinationName: snap.destinationName,
                currentItemName: snap.currentItemName,
                completedItems: snap.completedItems,
                totalItems: snap.totalItems,
                completedBytes: snap.completedBytes,
                totalBytes: snap.totalBytes,
                bytesPerSecond: snap.bytesPerSecond,
                isPaused: paused
            )
        }
    }

    func cancelActiveTransfer() {
        activeTransferControl?.cancel()
        if conflictContinuation != nil {
            resolveActiveConflict(ConflictResolution(decision: .cancel, applyToAll: false))
        }
    }

    func createNewFolder(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let created = try FileSystemService.shared.createFolder(in: target.currentURL).resolvedFileURL
            pushUndo(.created(urls: [created]))
            target.insertNewlyCreatedItem(at: created)
            let dir = target.currentURL.resolvedFileURL
            for other in panes where other.id != target.id && other.currentURL.resolvedFileURL == dir {
                other.reload(keepSelection: true)
            }
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func createNewFile(template: NewFileTemplate, in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let created = try FileSystemService.shared.createFile(in: target.currentURL, template: template).resolvedFileURL
            pushUndo(.created(urls: [created]))
            target.insertNewlyCreatedItem(at: created)
            let dir = target.currentURL.resolvedFileURL
            for other in panes where other.id != target.id && other.currentURL.resolvedFileURL == dir {
                other.reload(keepSelection: true)
            }
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func renameItem(at url: URL, to newName: String, in pane: PaneController? = nil) {
        let target = pane ?? activePane
        do {
            let resolvedFrom = url.resolvedFileURL
            let renamed = try FileSystemService.shared.rename(itemAt: resolvedFrom, to: newName).resolvedFileURL
            if renamed != resolvedFrom {
                pushUndo(.rename(from: resolvedFrom, to: renamed))
                reloadPanes(affecting: [resolvedFrom.deletingLastPathComponent()])
                target.selectedURLs = [renamed]
                target.selectionAnchorURL = renamed
                target.focusedURL = renamed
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
            pushUndo(.created(urls: created))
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
                pushUndo(.trash(pairs: trashed))
            }
            target.clearSelection()
            reloadPanes(affecting: [target.currentURL])
            showToast("已移到废纸篓（\(urls.count) 项）", icon: "trash")
        } catch {
            showToast(error.localizedDescription, icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func requestPermanentDeleteSelected(in pane: PaneController? = nil) {
        let target = pane ?? activePane
        let urls = target.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        pendingPermanentDelete = PermanentDeleteRequest(urls: urls, pane: target)
    }

    func confirmPermanentDelete() {
        guard let request = pendingPermanentDelete else { return }
        pendingPermanentDelete = nil
        let urls = request.urls
        let pane = request.pane
        let dirs = urls.map { $0.deletingLastPathComponent() }

        Task { [weak self] in
            guard let self else { return }
            do {
                let count = try await FileSystemService.shared.permanentlyDeleteItems(urls)
                pane.clearSelection()
                self.reloadPanes(affecting: dirs + [pane.currentURL])
                self.showToast("已永久删除 \(count) 个项目", icon: "trash.slash.fill")
            } catch {
                self.showToast("永久删除失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", isError: true)
            }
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
            var redoRecord: UndoRecord?

            switch record {
            case .rename(let from, let to):
                try fm.moveItem(at: to, to: from)
                affectedDirs.append(from.deletingLastPathComponent())
                redoRecord = .rename(from: from, to: to)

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
                redoRecord = .batchRename(pairs: pairs)

            case .move(let pairs):
                for pair in pairs.reversed() {
                    if fm.fileExists(atPath: pair.to.path) {
                        try fm.moveItem(at: pair.to, to: pair.from)
                        affectedDirs.append(pair.from.deletingLastPathComponent())
                        affectedDirs.append(pair.to.deletingLastPathComponent())
                    }
                }
                redoRecord = .move(pairs: pairs)

            case .trash(let pairs):
                for pair in pairs.reversed() {
                    if fm.fileExists(atPath: pair.trashed.path) {
                        try fm.moveItem(at: pair.trashed, to: pair.original)
                        affectedDirs.append(pair.original.deletingLastPathComponent())
                    }
                }
                redoRecord = .trash(pairs: pairs)

            case .created(let urls):
                var trashedPairs: [(original: URL, trashed: URL)] = []
                for url in urls.reversed() {
                    if fm.fileExists(atPath: url.path) {
                        var out: NSURL?
                        try fm.trashItem(at: url, resultingItemURL: &out)
                        affectedDirs.append(url.deletingLastPathComponent())
                        if let trashedURL = out as URL? {
                            trashedPairs.append((original: url, trashed: trashedURL))
                        }
                    }
                }
                if !trashedPairs.isEmpty {
                    // Redoing an undone "created" restores the trashed items back to original paths
                    redoRecord = .move(pairs: trashedPairs.map { (from: $0.trashed, to: $0.original) })
                }
            }

            if let redoRecord {
                redoStack.append(redoRecord)
            }
            reloadPanes(affecting: affectedDirs)
            showToast("已撤销：\(record.label)", icon: "arrow.uturn.backward.circle.fill")
        } catch {
            showToast("撤销失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", isError: true)
        }
    }

    func redoLastOperation() {
        guard let record = redoStack.popLast() else {
            showToast("没有可重做的操作", icon: "arrow.uturn.forward")
            return
        }
        let fm = FileManager.default
        do {
            var affectedDirs: [URL] = []
            var nextUndoRecord: UndoRecord?

            switch record {
            case .rename(let from, let to):
                try fm.moveItem(at: from, to: to)
                affectedDirs.append(to.deletingLastPathComponent())
                nextUndoRecord = .rename(from: from, to: to)

            case .batchRename(let pairs):
                var staged: [(temp: URL, target: URL)] = []
                for pair in pairs where fm.fileExists(atPath: pair.from.path) {
                    let temp = pair.from.deletingLastPathComponent()
                        .appendingPathComponent(".openpane_redo_\(UUID().uuidString)")
                    try fm.moveItem(at: pair.from, to: temp)
                    staged.append((temp, pair.to))
                }
                for entry in staged {
                    try fm.moveItem(at: entry.temp, to: entry.target)
                    affectedDirs.append(entry.target.deletingLastPathComponent())
                }
                nextUndoRecord = .batchRename(pairs: pairs)

            case .move(let pairs):
                var movedBack: [(from: URL, to: URL)] = []
                for pair in pairs {
                    if fm.fileExists(atPath: pair.from.path) {
                        try fm.moveItem(at: pair.from, to: pair.to)
                        affectedDirs.append(pair.from.deletingLastPathComponent())
                        affectedDirs.append(pair.to.deletingLastPathComponent())
                        movedBack.append(pair)
                    }
                }
                if !movedBack.isEmpty {
                    nextUndoRecord = .move(pairs: movedBack)
                }

            case .trash(let pairs):
                var reTrashed: [(original: URL, trashed: URL)] = []
                for pair in pairs where fm.fileExists(atPath: pair.original.path) {
                    var out: NSURL?
                    try fm.trashItem(at: pair.original, resultingItemURL: &out)
                    affectedDirs.append(pair.original.deletingLastPathComponent())
                    if let trashedURL = out as URL? {
                        reTrashed.append((original: pair.original, trashed: trashedURL))
                    }
                }
                if !reTrashed.isEmpty {
                    nextUndoRecord = .trash(pairs: reTrashed)
                }

            case .created:
                break
            }

            if let nextUndoRecord {
                undoStack.append(nextUndoRecord)
            }
            reloadPanes(affecting: affectedDirs)
            showToast("已重做：\(record.label)", icon: "arrow.uturn.forward.circle.fill")
        } catch {
            showToast("重做失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", isError: true)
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
        let selected = target.selectedItems
        if !selected.isEmpty {
            inspectorItems = selected
        } else if let current = FileItem.from(url: target.currentURL) {
            inspectorItems = [current]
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
            pushUndo(.batchRename(pairs: pairs))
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
                pushUndo(.created(urls: [zipURL]))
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
