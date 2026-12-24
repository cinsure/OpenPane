import SwiftUI
import AppKit

struct NativeFileTableView: NSViewRepresentable {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let cutURLs: Set<URL>
    let onActivate: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(pane: pane, workspace: workspace, onActivate: onActivate)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let tableView = FileTableView()
        tableView.coordinator = context.coordinator
        tableView.style = .inset
        tableView.rowHeight = 28
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.allowsColumnResizing = true
        tableView.allowsColumnReordering = false
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.backgroundColor = .textBackgroundColor
        tableView.focusRingType = .none

        let nameCol = NSTableColumn(identifier: Coordinator.ColID.name)
        nameCol.title = "名称"
        nameCol.width = 270
        nameCol.minWidth = 140
        nameCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.name.rawValue, ascending: true)

        let dateCol = NSTableColumn(identifier: Coordinator.ColID.date)
        dateCol.title = "修改日期"
        dateCol.width = 145
        dateCol.minWidth = 100
        dateCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.dateModified.rawValue, ascending: true)

        let sizeCol = NSTableColumn(identifier: Coordinator.ColID.size)
        sizeCol.title = "大小"
        sizeCol.width = 86
        sizeCol.minWidth = 64
        sizeCol.headerCell.alignment = .right
        sizeCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.size.rawValue, ascending: true)

        let kindCol = NSTableColumn(identifier: Coordinator.ColID.kind)
        kindCol.title = "类型"
        kindCol.width = 115
        kindCol.minWidth = 70
        kindCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.kind.rawValue, ascending: true)

        tableView.addTableColumn(nameCol)
        tableView.addTableColumn(dateCol)
        tableView.addTableColumn(sizeCol)
        tableView.addTableColumn(kindCol)

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))

        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.pane = pane
        coordinator.workspace = workspace
        coordinator.onActivate = onActivate

        guard let tableView = coordinator.tableView else { return }

        let newItems = pane.displayedItems
        let itemsChanged = coordinator.items != newItems
        let cutChanged = coordinator.cutURLs != cutURLs

        coordinator.items = newItems
        coordinator.cutURLs = cutURLs

        if itemsChanged || cutChanged {
            coordinator.isSyncingSelection = true
            tableView.reloadData()
            coordinator.applySelection(pane.selectedURLs, to: tableView)
            coordinator.isSyncingSelection = false
        } else {
            let currentSelection = coordinator.selectedURLs(in: tableView)
            if currentSelection != pane.selectedURLs {
                coordinator.isSyncingSelection = true
                coordinator.applySelection(pane.selectedURLs, to: tableView)
                coordinator.isSyncingSelection = false
            }
        }

        coordinator.syncSortIndicator(in: tableView)

        if let renameURL = pane.pendingRenameURL {
            pane.pendingRenameURL = nil
            DispatchQueue.main.async {
                coordinator.beginInlineRename(for: renameURL)
            }
        }
    }

    // MARK: - Custom NSTableView Subclass

    final class FileTableView: NSTableView {
        weak var coordinator: Coordinator?

        override func mouseDown(with event: NSEvent) {
            coordinator?.onActivate()
            let point = convert(event.locationInWindow, from: nil)
            let clickedRow = row(at: point)
            if clickedRow < 0 {
                deselectAll(nil)
            }
            super.mouseDown(with: event)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            coordinator?.onActivate()
            let point = convert(event.locationInWindow, from: nil)
            let clickedRow = row(at: point)
            if clickedRow >= 0 {
                if !selectedRowIndexes.contains(clickedRow) {
                    selectRowIndexes(IndexSet(integer: clickedRow), byExtendingSelection: false)
                    coordinator?.syncSelectionToPane(self)
                }
                return coordinator?.buildItemContextMenu(clickedRow: clickedRow)
            } else {
                deselectAll(nil)
                coordinator?.syncSelectionToPane(self)
                return coordinator?.buildEmptySpaceContextMenu()
            }
        }

        override func keyDown(with event: NSEvent) {
            guard let coordinator else {
                super.keyDown(with: event)
                return
            }
            coordinator.onActivate()

            // Do not intercept keys while inline text editing is active
            if let editor = window?.firstResponder as? NSTextView,
               editor.isFieldEditor {
                super.keyDown(with: event)
                return
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // Space -> QuickLook
            if event.keyCode == 49 && flags.isEmpty {
                coordinator.workspace.triggerQuickLook(in: coordinator.pane)
                return
            }

            // Enter / Return -> Open selected item(s) (Windows Explorer habit)
            if (event.keyCode == 36 || event.keyCode == 76) && flags.isEmpty {
                coordinator.openSelectedItems()
                return
            }

            // F2 -> Inline Rename (Windows Explorer habit)
            if event.keyCode == 120 && flags.isEmpty {
                if let first = coordinator.pane.selectedItems.first {
                    coordinator.beginInlineRename(for: first.url)
                }
                return
            }

            // Backspace without modifiers -> Go up to parent directory
            if event.keyCode == 51 && flags.isEmpty {
                coordinator.pane.goUp()
                return
            }

            // Cmd+Backspace or Forward Delete -> Move to Trash
            if (event.keyCode == 51 && flags == .command) || (event.keyCode == 117 && flags.isEmpty) {
                coordinator.workspace.trashSelected(in: coordinator.pane)
                return
            }

            // Tab -> Switch to next pane
            if event.keyCode == 48 && flags.isEmpty {
                coordinator.workspace.cycleActivePane()
                return
            }

            // Esc -> Clear Cut highlight
            if event.keyCode == 53 && flags.isEmpty {
                coordinator.workspace.clipboard.clearCutIfNeeded()
                return
            }

            // Command shortcuts
            if flags == .command {
                switch chars {
                case "x":
                    coordinator.workspace.cutSelected(in: coordinator.pane)
                    return
                case "c":
                    coordinator.workspace.copySelected(in: coordinator.pane)
                    return
                case "v":
                    coordinator.workspace.paste(pane: coordinator.pane)
                    return
                case "d":
                    coordinator.workspace.duplicateSelected(in: coordinator.pane)
                    return
                case "z":
                    coordinator.workspace.undoLastOperation()
                    return
                case "i":
                    coordinator.workspace.openInfoForSelected(in: coordinator.pane)
                    return
                case "a":
                    selectAll(nil)
                    return
                default:
                    break
                }
            }

            // Cmd+Up -> Parent directory
            if event.keyCode == 126 && flags == .command {
                coordinator.pane.goUp()
                return
            }

            // Cmd+Down -> Open selected
            if event.keyCode == 125 && flags == .command {
                coordinator.openSelectedItems()
                return
            }

            super.keyDown(with: event)
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        enum ColID {
            static let name = NSUserInterfaceItemIdentifier("name")
            static let date = NSUserInterfaceItemIdentifier("date")
            static let size = NSUserInterfaceItemIdentifier("size")
            static let kind = NSUserInterfaceItemIdentifier("kind")
        }

        var pane: PaneController
        var workspace: WorkspaceStore
        var onActivate: () -> Void
        weak var tableView: FileTableView?

        var items: [FileItem] = []
        var cutURLs: Set<URL> = []
        var isSyncingSelection = false
        private var renamingURL: URL?

        init(pane: PaneController, workspace: WorkspaceStore, onActivate: @escaping () -> Void) {
            self.pane = pane
            self.workspace = workspace
            self.onActivate = onActivate
        }

        // MARK: DataSource

        func numberOfRows(in tableView: NSTableView) -> Int {
            items.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0 && row < items.count, let colID = tableColumn?.identifier else { return nil }
            let item = items[row]
            let isCut = cutURLs.contains(item.url.standardizedFileURL)
            let rowAlpha: CGFloat = isCut ? 0.42 : (item.isHidden ? 0.65 : 1.0)

            switch colID {
            case ColID.name:
                let cellID = NSUserInterfaceItemIdentifier("NameCell")
                let cell: NSTableCellView
                if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView {
                    cell = reused
                } else {
                    cell = NSTableCellView()
                    cell.identifier = cellID

                    let imgView = NSImageView()
                    imgView.translatesAutoresizingMaskIntoConstraints = false
                    imgView.imageScaling = .scaleProportionallyDown

                    let tf = NSTextField()
                    tf.translatesAutoresizingMaskIntoConstraints = false
                    tf.isBordered = false
                    tf.drawsBackground = false
                    tf.isEditable = false
                    tf.isSelectable = false
                    tf.lineBreakMode = .byTruncatingMiddle
                    tf.font = .systemFont(ofSize: 13)
                    tf.focusRingType = .default

                    cell.addSubview(imgView)
                    cell.addSubview(tf)
                    cell.imageView = imgView
                    cell.textField = tf

                    NSLayoutConstraint.activate([
                        imgView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                        imgView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                        imgView.widthAnchor.constraint(equalToConstant: 18),
                        imgView.heightAnchor.constraint(equalToConstant: 18),

                        tf.leadingAnchor.constraint(equalTo: imgView.trailingAnchor, constant: 7),
                        tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                        tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                    ])
                }

                cell.imageView?.image = FileSystemService.shared.icon(for: item.url, size: 18)
                cell.textField?.stringValue = item.name
                cell.textField?.textColor = .labelColor
                cell.textField?.delegate = self
                cell.alphaValue = rowAlpha
                return cell

            case ColID.date:
                return makeTextCell(
                    in: tableView,
                    id: "DateCell",
                    text: item.formattedDate,
                    alignment: .left,
                    color: .secondaryLabelColor,
                    monospacedDigits: true,
                    alpha: rowAlpha
                )

            case ColID.size:
                return makeTextCell(
                    in: tableView,
                    id: "SizeCell",
                    text: item.formattedSize,
                    alignment: .right,
                    color: .secondaryLabelColor,
                    monospacedDigits: true,
                    alpha: rowAlpha
                )

            case ColID.kind:
                return makeTextCell(
                    in: tableView,
                    id: "KindCell",
                    text: item.typeDescription,
                    alignment: .left,
                    color: .secondaryLabelColor,
                    monospacedDigits: false,
                    alpha: rowAlpha
                )

            default:
                return nil
            }
        }

        private func makeTextCell(
            in tableView: NSTableView,
            id: String,
            text: String,
            alignment: NSTextAlignment,
            color: NSColor,
            monospacedDigits: Bool,
            alpha: CGFloat
        ) -> NSTableCellView {
            let cellID = NSUserInterfaceItemIdentifier(id)
            let cell: NSTableCellView
            if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView {
                cell = reused
            } else {
                cell = NSTableCellView()
                cell.identifier = cellID
                let tf = NSTextField(labelWithString: "")
                tf.translatesAutoresizingMaskIntoConstraints = false
                tf.lineBreakMode = .byTruncatingTail
                tf.alignment = alignment
                tf.font = monospacedDigits
                    ? .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
                    : .systemFont(ofSize: 12)
                cell.addSubview(tf)
                cell.textField = tf

                NSLayoutConstraint.activate([
                    tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            cell.textField?.stringValue = text
            cell.textField?.textColor = color
            cell.alphaValue = alpha
            return cell
        }

        // MARK: Selection & Sorting

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            syncSelectionToPane(tableView)
        }

        func syncSelectionToPane(_ tableView: NSTableView) {
            let urls = selectedURLs(in: tableView)
            pane.selectedURLs = urls
            QuickLookService.shared.updateSelectionIfVisible(urls: Array(urls))
        }

        func selectedURLs(in tableView: NSTableView) -> Set<URL> {
            var urls = Set<URL>()
            for idx in tableView.selectedRowIndexes where idx >= 0 && idx < items.count {
                urls.insert(items[idx].url)
            }
            return urls
        }

        func applySelection(_ urls: Set<URL>, to tableView: NSTableView) {
            var indexes = IndexSet()
            for (idx, item) in items.enumerated() where urls.contains(item.url) {
                indexes.insert(idx)
            }
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let desc = tableView.sortDescriptors.first,
                  let key = desc.key,
                  let field = SortField(rawValue: key) else { return }
            workspace.settings.sortField = field
            workspace.settings.sortAscending = desc.ascending
        }

        func syncSortIndicator(in tableView: NSTableView) {
            let key = workspace.settings.sortField.rawValue
            let asc = workspace.settings.sortAscending
            if let existing = tableView.sortDescriptors.first,
               existing.key == key && existing.ascending == asc {
                return
            }
            tableView.sortDescriptors = [NSSortDescriptor(key: key, ascending: asc)]
        }

        // MARK: Open & Double Click

        @objc func handleDoubleClick(_ sender: NSTableView) {
            let row = sender.clickedRow
            guard row >= 0 && row < items.count else { return }
            pane.activateItem(items[row])
        }

        func openSelectedItems() {
            let selected = pane.selectedItems
            guard !selected.isEmpty else { return }
            if selected.count == 1, let only = selected.first {
                pane.activateItem(only)
            } else {
                for item in selected where !item.isNavigableFolder {
                    SystemActions.openItem(item.url)
                }
            }
        }

        // MARK: Inline Rename (F2)

        func beginInlineRename(for url: URL) {
            guard let tableView,
                  let row = items.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else {
                return
            }

            tableView.scrollRowToVisible(row)
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)

            guard let cell = tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView,
                  let textField = cell.textField else {
                return
            }

            renamingURL = items[row].url
            textField.isEditable = true
            textField.isSelectable = true
            textField.drawsBackground = true
            textField.backgroundColor = .textBackgroundColor
            textField.isBezeled = true
            textField.bezelStyle = .roundedBezel

            tableView.window?.makeFirstResponder(textField)

            // Select filename stem without extension (Windows/Finder smart selection)
            if let editor = tableView.window?.fieldEditor(true, for: textField) as? NSTextView {
                let item = items[row]
                let fullName = item.name as NSString
                if !item.isNavigableFolder, !item.fileExtension.isEmpty {
                    let stemLength = (item.name as NSString).deletingPathExtension.utf16.count
                    editor.selectedRange = NSRange(location: 0, length: max(0, stemLength))
                } else {
                    editor.selectedRange = NSRange(location: 0, length: fullName.length)
                }
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let textField = obj.object as? NSTextField else { return }
            textField.isEditable = false
            textField.isSelectable = false
            textField.drawsBackground = false
            textField.isBezeled = false

            guard let targetURL = renamingURL else { return }
            renamingURL = nil

            let newName = textField.stringValue
            let movement = (obj.userInfo?["NSTextMovement"] as? Int) ?? 0
            // Cancel if Escape was pressed
            if movement == NSTextMovement.cancel.rawValue {
                textField.stringValue = targetURL.lastPathComponent
                tableView?.window?.makeFirstResponder(tableView)
                return
            }

            workspace.renameItem(at: targetURL, to: newName, in: pane)
            tableView?.window?.makeFirstResponder(tableView)
        }

        // MARK: Drag & Drop (Intra-Pane, Inter-Pane, and External macOS Apps)

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard row >= 0 && row < items.count else { return nil }
            return items[row].url as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            let pb = info.draggingPasteboard
            guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                  !urls.isEmpty else {
                return []
            }

            var targetDir = pane.currentURL
            if dropOperation == .on && row >= 0 && row < items.count && items[row].isNavigableFolder {
                targetDir = items[row].url
            } else {
                tableView.setDropRow(-1, dropOperation: .on)
            }

            // Prevent dropping folder onto itself
            for url in urls {
                if url.standardizedFileURL == targetDir.standardizedFileURL {
                    return []
                }
            }

            let optionHeld = NSEvent.modifierFlags.contains(.option)
            let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, targetDir) } ?? false
            return (optionHeld || isCrossVolume) ? .copy : .move
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: any NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            let pb = info.draggingPasteboard
            guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                  !urls.isEmpty else {
                return false
            }

            let destination: URL
            if dropOperation == .on && row >= 0 && row < items.count && items[row].isNavigableFolder {
                destination = items[row].url
            } else {
                destination = pane.currentURL
            }

            let optionHeld = NSEvent.modifierFlags.contains(.option)
            let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, destination) } ?? false
            workspace.handleDrop(urls: urls, onto: destination, copy: optionHeld || isCrossVolume)
            return true
        }

        // MARK: Context Menus

        func buildItemContextMenu(clickedRow: Int) -> NSMenu {
            let menu = NSMenu()
            let selected = pane.selectedItems
            let primary = (clickedRow >= 0 && clickedRow < items.count) ? items[clickedRow] : selected.first

            addMenuItem(to: menu, title: "打开", action: #selector(ctxOpen))

            if let primary, primary.isNavigableFolder {
                addMenuItem(to: menu, title: "在新标签页中打开", action: #selector(ctxOpenInNewTab))
            }

            if let primary, !primary.isNavigableFolder {
                let openWithItem = NSMenuItem(title: "打开方式", action: nil, keyEquivalent: "")
                let sub = NSMenu()
                let apps = SystemActions.applications(for: primary.url)
                if apps.isEmpty {
                    let none = NSMenuItem(title: "无可用应用", action: nil, keyEquivalent: "")
                    none.isEnabled = false
                    sub.addItem(none)
                } else {
                    for appURL in apps.prefix(12) {
                        let appName = appURL.deletingPathExtension().lastPathComponent
                        let item = NSMenuItem(title: appName, action: #selector(ctxOpenWithApp(_:)), keyEquivalent: "")
                        item.target = self
                        item.representedObject = appURL
                        item.image = FileSystemService.shared.icon(for: appURL, size: 15)
                        sub.addItem(item)
                    }
                }
                openWithItem.submenu = sub
                menu.addItem(openWithItem)
            }

            addMenuItem(to: menu, title: "快速查看 (Space)", action: #selector(ctxQuickLook))

            if let primary, selected.count == 1, ArchiveService.shared.isArchive(primary.url) {
                menu.addItem(.separator())
                addMenuItem(to: menu, title: "免解压浏览压缩包…", action: #selector(ctxBrowseArchive))
                addMenuItem(to: menu, title: "解压到同名文件夹", action: #selector(ctxExtractArchiveSubfolder))
                addMenuItem(to: menu, title: "解压到当前目录", action: #selector(ctxExtractArchiveHere))
            }

            menu.addItem(.separator())

            addMenuItem(to: menu, title: "剪切 (⌘X)", action: #selector(ctxCut))
            addMenuItem(to: menu, title: "复制 (⌘C)", action: #selector(ctxCopy))
            let pasteItem = addMenuItem(to: menu, title: "粘贴 (⌘V)", action: #selector(ctxPaste))
            pasteItem.isEnabled = workspace.clipboard.hasPasteableItems
            addMenuItem(to: menu, title: "创建副本 (⌘D)", action: #selector(ctxDuplicate))
            addMenuItem(to: menu, title: "加入文件暂存架", action: #selector(ctxAddToStash))
            addMenuItem(to: menu, title: "压缩为 ZIP", action: #selector(ctxCompressZip))
            menu.addItem(.separator())

            if selected.count == 1 {
                addMenuItem(to: menu, title: "重命名 (F2)", action: #selector(ctxRename))
            }
            addMenuItem(to: menu, title: "批量重命名… (⇧⌘R)", action: #selector(ctxBatchRename))
            addMenuItem(to: menu, title: "移到废纸篓 (⌘⌫)", action: #selector(ctxTrash))
            menu.addItem(.separator())

            addMenuItem(to: menu, title: "复制完整路径", action: #selector(ctxCopyPath))
            addMenuItem(to: menu, title: "复制文件名", action: #selector(ctxCopyName))

            if let primary, primary.isNavigableFolder {
                let isFav = workspace.settings.isFavorite(primary.url)
                addMenuItem(
                    to: menu,
                    title: isFav ? "从快速访问移除" : "固定到快速访问",
                    action: #selector(ctxToggleFavorite)
                )
                let inTree = workspace.settings.isFolderTreeRoot(primary.url)
                addMenuItem(
                    to: menu,
                    title: inTree ? "从目录树移除" : "添加到目录树",
                    action: #selector(ctxToggleFolderTreeRoot)
                )
            }

            addMenuItem(to: menu, title: "在终端中打开", action: #selector(ctxOpenInTerminal))
            addMenuItem(to: menu, title: "在访达中显示", action: #selector(ctxRevealInFinder))
            menu.addItem(.separator())
            addMenuItem(to: menu, title: "显示简介 (⌘I)", action: #selector(ctxGetInfo))

            return menu
        }

        func buildEmptySpaceContextMenu() -> NSMenu {
            let menu = NSMenu()
            addMenuItem(to: menu, title: "新建文件夹 (⇧⌘N)", action: #selector(ctxNewFolder))

            let newFileItem = NSMenuItem(title: "新建文件", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for tmpl in NewFileTemplate.allCases {
                let item = NSMenuItem(title: tmpl.displayName, action: #selector(ctxNewFile(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = tmpl.rawValue
                sub.addItem(item)
            }
            newFileItem.submenu = sub
            menu.addItem(newFileItem)

            menu.addItem(.separator())
            let pasteItem = addMenuItem(to: menu, title: "粘贴到此处 (⌘V)", action: #selector(ctxPaste))
            pasteItem.isEnabled = workspace.clipboard.hasPasteableItems
            menu.addItem(.separator())

            let currentInTree = workspace.settings.isFolderTreeRoot(pane.currentURL)
            addMenuItem(
                to: menu,
                title: currentInTree ? "从目录树移除当前目录" : "添加当前目录到目录树",
                action: #selector(ctxToggleCurrentFolderTreeRoot)
            )
            addMenuItem(to: menu, title: "在终端中打开当前目录", action: #selector(ctxOpenCurrentInTerminal))
            addMenuItem(to: menu, title: "复制当前目录路径", action: #selector(ctxCopyCurrentPath))
            addMenuItem(to: menu, title: "在访达中打开", action: #selector(ctxRevealCurrentInFinder))
            menu.addItem(.separator())
            addMenuItem(to: menu, title: "刷新 (⌘R)", action: #selector(ctxRefresh))

            return menu
        }

        @discardableResult
        private func addMenuItem(to menu: NSMenu, title: String, action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            return item
        }

        // MARK: Context Menu Actions

        @objc private func ctxOpen() { openSelectedItems() }
        @objc private func ctxOpenInNewTab() {
            if let folder = pane.selectedItems.first, folder.isNavigableFolder {
                pane.openNewTab(at: folder.url)
            }
        }
        @objc private func ctxOpenWithApp(_ sender: NSMenuItem) {
            guard let appURL = sender.representedObject as? URL else { return }
            for item in pane.selectedItems {
                SystemActions.openItem(item.url, withApplication: appURL)
            }
        }
        @objc private func ctxQuickLook() { workspace.triggerQuickLook(in: pane) }
        @objc private func ctxBrowseArchive() {
            if let first = pane.selectedItems.first {
                workspace.openArchiveBrowser(for: first.url)
            }
        }
        @objc private func ctxExtractArchiveSubfolder() {
            if let first = pane.selectedItems.first {
                workspace.extractArchive(first.url, to: pane.currentURL, createSubfolder: true)
            }
        }
        @objc private func ctxExtractArchiveHere() {
            if let first = pane.selectedItems.first {
                workspace.extractArchive(first.url, to: pane.currentURL, createSubfolder: false)
            }
        }
        @objc private func ctxCut() { workspace.cutSelected(in: pane) }
        @objc private func ctxCopy() { workspace.copySelected(in: pane) }
        @objc private func ctxPaste() {
            if let folder = pane.selectedItems.first, pane.selectedItems.count == 1, folder.isNavigableFolder {
                workspace.paste(into: folder.url, pane: pane)
            } else {
                workspace.paste(pane: pane)
            }
        }
        @objc private func ctxDuplicate() { workspace.duplicateSelected(in: pane) }
        @objc private func ctxAddToStash() {
            workspace.addToStash(pane.selectedItems.map(\.url))
        }
        @objc private func ctxCompressZip() {
            workspace.compressSelectedToZip(in: pane)
        }
        @objc private func ctxRename() {
            if let first = pane.selectedItems.first {
                beginInlineRename(for: first.url)
            }
        }
        @objc private func ctxBatchRename() {
            workspace.openBatchRename(in: pane)
        }
        @objc private func ctxTrash() { workspace.trashSelected(in: pane) }
        @objc private func ctxCopyPath() {
            let urls = pane.selectedItems.map(\.url)
            SystemActions.copyPaths(urls)
            workspace.showToast("已复制 \(urls.count) 条路径", icon: "doc.on.clipboard")
        }
        @objc private func ctxCopyName() {
            let urls = pane.selectedItems.map(\.url)
            SystemActions.copyNames(urls)
            workspace.showToast("已复制文件名", icon: "doc.on.clipboard")
        }
        @objc private func ctxToggleFavorite() {
            guard let folder = pane.selectedItems.first, folder.isNavigableFolder else { return }
            if workspace.settings.isFavorite(folder.url) {
                workspace.settings.removeFavorite(folder.url)
                workspace.showToast("已从快速访问移除", icon: "star.slash")
            } else {
                workspace.settings.addFavorite(folder.url)
                workspace.showToast("已固定到快速访问", icon: "star.fill")
            }
        }
        @objc private func ctxToggleFolderTreeRoot() {
            guard let folder = pane.selectedItems.first, folder.isNavigableFolder else { return }
            if workspace.settings.isFolderTreeRoot(folder.url) {
                workspace.settings.removeFolderTreeRoot(folder.url)
                workspace.showToast("已从目录树移除「\(folder.name)」", icon: "folder.badge.minus")
            } else if workspace.settings.addFolderTreeRoot(folder.url) {
                workspace.showToast("已将「\(folder.name)」添加到目录树", icon: "folder.badge.plus")
            }
        }
        @objc private func ctxToggleCurrentFolderTreeRoot() {
            let dir = pane.currentURL.standardizedFileURL
            let name = dir.path == "/" ? "Macintosh HD (/)" : dir.lastPathComponent
            if workspace.settings.isFolderTreeRoot(dir) {
                workspace.settings.removeFolderTreeRoot(dir)
                workspace.showToast("已从目录树移除「\(name)」", icon: "folder.badge.minus")
            } else if workspace.settings.addFolderTreeRoot(dir) {
                workspace.showToast("已将「\(name)」添加到目录树", icon: "folder.badge.plus")
            }
        }
        @objc private func ctxOpenInTerminal() {
            let target = pane.selectedItems.first?.url ?? pane.currentURL
            SystemActions.openInTerminal(directory: target)
        }
        @objc private func ctxRevealInFinder() {
            SystemActions.revealInFinder(pane.selectedItems.map(\.url))
        }
        @objc private func ctxGetInfo() { workspace.openInfoForSelected(in: pane) }
        @objc private func ctxNewFolder() { workspace.createNewFolder(in: pane) }
        @objc private func ctxNewFile(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let template = NewFileTemplate(rawValue: raw) else { return }
            workspace.createNewFile(template: template, in: pane)
        }
        @objc private func ctxOpenCurrentInTerminal() {
            SystemActions.openInTerminal(directory: pane.currentURL)
        }
        @objc private func ctxCopyCurrentPath() {
            SystemActions.copyPaths([pane.currentURL])
            workspace.showToast("已复制当前目录路径", icon: "doc.on.clipboard")
        }
        @objc private func ctxRevealCurrentInFinder() {
            SystemActions.revealInFinder([pane.currentURL])
        }
        @objc private func ctxRefresh() { pane.reload() }
    }
}
