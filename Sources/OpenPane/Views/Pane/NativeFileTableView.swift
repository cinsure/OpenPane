import SwiftUI
import AppKit

struct NativeFileTableView: NSViewRepresentable {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let cutURLs: Set<URL>
    let showCheckboxes: Bool
    let groupBy: GroupByField
    let visibleColumns: [String]
    let isRecursiveSearchActive: Bool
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
        tableView.allowsColumnReordering = true
        tableView.allowsTypeSelect = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.backgroundColor = .textBackgroundColor
        tableView.focusRingType = .none

        let nameCol = NSTableColumn(identifier: Coordinator.ColID.name)
        nameCol.title = "名称"
        nameCol.width = 270
        nameCol.minWidth = 140
        nameCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.name.rawValue, ascending: true)
        tableView.addTableColumn(nameCol)

        for col in FileTableColumn.allCases {
            let tableCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(col.rawValue))
            tableCol.title = col.displayName
            tableCol.width = col.defaultWidth
            tableCol.minWidth = col.minWidth
            if col == .size {
                tableCol.headerCell.alignment = .right
            }
            if let sort = col.sortField {
                tableCol.sortDescriptorPrototype = NSSortDescriptor(key: sort.rawValue, ascending: true)
            }
            tableView.addTableColumn(tableCol)
        }

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))

        tableView.headerView?.menu = context.coordinator.buildHeaderContextMenu()

        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        context.coordinator.syncColumnVisibility(
            in: tableView,
            visibleColumns: visibleColumns,
            isRecursiveSearchActive: isRecursiveSearchActive
        )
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
        let checkboxesChanged = coordinator.showCheckboxes != showCheckboxes
        let groupChanged = coordinator.groupBy != groupBy
        let focusChanged = coordinator.focusedURL != pane.focusedURL

        coordinator.items = newItems
        coordinator.cutURLs = cutURLs
        coordinator.showCheckboxes = showCheckboxes
        coordinator.groupBy = groupBy
        coordinator.focusedURL = pane.focusedURL

        coordinator.syncColumnVisibility(
            in: tableView,
            visibleColumns: visibleColumns,
            isRecursiveSearchActive: isRecursiveSearchActive
        )
        tableView.headerView?.menu = coordinator.buildHeaderContextMenu()

        if itemsChanged || cutChanged || checkboxesChanged || groupChanged {
            if coordinator.isRenaming {
                coordinator.needsDeferredReload = true
            } else {
                coordinator.rebuildRows()
                coordinator.isSyncingSelection = true
                tableView.reloadData()
                coordinator.applySelection(pane.selectedURLs, to: tableView)
                coordinator.isSyncingSelection = false
                coordinator.refreshCheckboxAndFocusVisuals(in: tableView)
            }
        } else if !coordinator.isRenaming {
            let currentSelection = coordinator.selectedURLs(in: tableView)
            if currentSelection != pane.selectedURLs {
                coordinator.isSyncingSelection = true
                coordinator.applySelection(pane.selectedURLs, to: tableView)
                coordinator.isSyncingSelection = false
                coordinator.refreshCheckboxAndFocusVisuals(in: tableView)
            } else if focusChanged {
                coordinator.refreshCheckboxAndFocusVisuals(in: tableView)
            }
        }

        coordinator.syncSortIndicator(in: tableView)

        if let renameURL = pane.pendingRenameURL,
           coordinator.tableRow(forItemURL: renameURL) != nil {
            pane.pendingRenameURL = nil
            DispatchQueue.main.async {
                coordinator.beginInlineRename(for: renameURL)
            }
        }
    }

    // MARK: - Flattened Table Row Model

    enum TableRow: Equatable {
        case groupHeader(title: String, count: Int)
        case item(FileItem)
    }

    // MARK: - Custom Row View (Keyboard Focus Indicator)

    final class FileTableRowView: NSTableRowView {
        var isKeyboardFocused: Bool = false {
            didSet {
                if oldValue != isKeyboardFocused {
                    needsDisplay = true
                }
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if isKeyboardFocused {
                let inset = bounds.insetBy(dx: 8, dy: 1.5)
                let path = NSBezierPath(roundedRect: inset, xRadius: 5, yRadius: 5)
                NSColor.controlAccentColor.withAlphaComponent(0.75).setStroke()
                path.lineWidth = 1.25
                let pattern: [CGFloat] = [3, 2]
                path.setLineDash(pattern, count: pattern.count, phase: 0)
                path.stroke()
            }
        }
    }

    // MARK: - Name Cell with Optional Windows-Style Selection Checkbox

    final class FileNameCellView: NSTableCellView {
        let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        let iconView = NSImageView()
        let nameField = NSTextField()
        private var checkboxWidthConstraint: NSLayoutConstraint!
        private var iconLeadingConstraint: NSLayoutConstraint!

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            setupViews()
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        private func setupViews() {
            checkbox.translatesAutoresizingMaskIntoConstraints = false
            checkbox.controlSize = .small
            checkbox.setButtonType(.switch)
            checkbox.isHidden = true

            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.imageScaling = .scaleProportionallyDown

            nameField.translatesAutoresizingMaskIntoConstraints = false
            nameField.isBordered = false
            nameField.drawsBackground = false
            nameField.isEditable = false
            nameField.isSelectable = false
            nameField.lineBreakMode = .byTruncatingMiddle
            nameField.font = .systemFont(ofSize: 13)
            nameField.focusRingType = .default

            addSubview(checkbox)
            addSubview(iconView)
            addSubview(nameField)
            self.imageView = iconView
            self.textField = nameField

            checkboxWidthConstraint = checkbox.widthAnchor.constraint(equalToConstant: 0)
            iconLeadingConstraint = iconView.leadingAnchor.constraint(equalTo: checkbox.trailingAnchor, constant: 0)

            NSLayoutConstraint.activate([
                checkbox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
                checkbox.centerYAnchor.constraint(equalTo: centerYAnchor),
                checkboxWidthConstraint,

                iconLeadingConstraint,
                iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
                iconView.widthAnchor.constraint(equalToConstant: 18),
                iconView.heightAnchor.constraint(equalToConstant: 18),

                nameField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 7),
                nameField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                nameField.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }

        func setCheckboxVisible(_ visible: Bool, checked: Bool) {
            checkbox.isHidden = !visible
            checkboxWidthConstraint.constant = visible ? 16 : 0
            iconLeadingConstraint.constant = visible ? 5 : 0
            checkbox.state = checked ? .on : .off
        }

        func contentMaxX() -> CGFloat {
            let textWidth = nameField.attributedStringValue.size().width
            return min(bounds.width, nameField.frame.minX + ceil(textWidth) + 12)
        }
    }

    // MARK: - Custom NSTableView Subclass

    final class FileTableView: NSTableView {
        weak var coordinator: Coordinator?
        private let marqueeOverlay = MarqueeOverlayView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            addSubview(marqueeOverlay)
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            addSubview(marqueeOverlay)
        }

        override func layout() {
            super.layout()
            marqueeOverlay.frame = bounds
            if marqueeOverlay.superview === self {
                addSubview(marqueeOverlay, positioned: .above, relativeTo: nil)
            }
        }

        override func otherMouseDown(with event: NSEvent) {
            // Middle-click (button 2) on a folder opens it in a new tab
            if event.buttonNumber == 2, let coordinator {
                coordinator.onActivate()
                let point = convert(event.locationInWindow, from: nil)
                let clickedRow = row(at: point)
                if let item = coordinator.fileItem(atTableRow: clickedRow), item.isNavigableFolder {
                    coordinator.pane.openNewTab(at: item.url)
                    return
                }
            }
            super.otherMouseDown(with: event)
        }

        override func mouseDown(with event: NSEvent) {
            guard let coordinator else {
                super.mouseDown(with: event)
                return
            }

            window?.makeFirstResponder(self)
            coordinator.onActivate()

            let point = convert(event.locationInWindow, from: nil)
            let clickedRow = row(at: point)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let clickMode = SelectionClickMode.from(modifierFlags: flags)
            let marqueeMode = MarqueeSelectionMode.from(modifierFlags: flags)

            // Let inline checkbox button handle its own click directly
            if clickedRow >= 0,
               let hit = hitTest(point),
               hit is NSButton {
                super.mouseDown(with: event)
                return
            }

            // Empty space or Group Header row -> Deselect (if plain click) + Marquee Drag
            if clickedRow < 0 || coordinator.fileItem(atTableRow: clickedRow) == nil {
                let baseSelection = coordinator.pane.selectedURLs
                if marqueeMode == .replace {
                    coordinator.clearSelection(in: self)
                }
                trackMarquee(from: point, baseSelection: baseSelection, mode: marqueeMode)
                return
            }

            // Double-click without modifiers -> Open item
            if event.clickCount == 2 && clickMode == .replace {
                if !selectedRowIndexes.contains(clickedRow) {
                    coordinator.handleRowClick(clickedRow, mode: .replace, in: self)
                }
                coordinator.activateRow(clickedRow)
                return
            }

            // Modifier clicks (Ctrl+Click, Cmd+Click, Shift+Click, Ctrl/Cmd+Shift+Click)
            if clickMode != .replace {
                coordinator.handleRowClick(clickedRow, mode: clickMode, in: self)
                return
            }

            // Plain click on blank trailing area / non-name column of an UNSELECTED row
            if shouldAllowMarqueeStart(at: point, row: clickedRow) {
                trackPotentialMarqueeOrSelect(startPoint: point, clickedRow: clickedRow)
                return
            }

            // Plain click on filename/icon or an already-selected row -> native NSTableView
            super.mouseDown(with: event)
            coordinator.syncAnchorAfterNativeClick(clickedRow: clickedRow, in: self)
        }

        private func shouldAllowMarqueeStart(at point: NSPoint, row: Int) -> Bool {
            guard !selectedRowIndexes.contains(row) else { return false }
            let col = column(at: point)
            guard col >= 0 && col < tableColumns.count else { return true }
            if tableColumns[col].identifier != Coordinator.ColID.name {
                return true
            }
            if let cell = view(atColumn: col, row: row, makeIfNecessary: false) as? FileNameCellView {
                let cellPoint = cell.convert(point, from: self)
                return cellPoint.x > cell.contentMaxX()
            }
            return false
        }

        private func trackPotentialMarqueeOrSelect(startPoint: NSPoint, clickedRow: Int) {
            guard let window, let coordinator else { return }
            let dragThreshold: CGFloat = 4.0

            while let nextEvent = window.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp],
                until: .distantFuture,
                inMode: .eventTracking,
                dequeue: true
            ) {
                if nextEvent.type == .leftMouseUp {
                    coordinator.handleRowClick(clickedRow, mode: .replace, in: self)
                    return
                }

                let current = convert(nextEvent.locationInWindow, from: nil)
                let dist = hypot(current.x - startPoint.x, current.y - startPoint.y)
                if dist >= dragThreshold {
                    coordinator.clearSelection(in: self)
                    updateMarquee(from: startPoint, to: current, baseSelection: [], mode: .replace)
                    trackMarquee(from: startPoint, baseSelection: [], mode: .replace)
                    return
                }
            }
        }

        private func trackMarquee(
            from startPoint: NSPoint,
            baseSelection: Set<URL>,
            mode: MarqueeSelectionMode
        ) {
            guard let window else { return }
            marqueeOverlay.frame = bounds
            addSubview(marqueeOverlay, positioned: .above, relativeTo: nil)

            while let nextEvent = window.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp],
                until: .distantFuture,
                inMode: .eventTracking,
                dequeue: true
            ) {
                if nextEvent.type == .leftMouseUp {
                    break
                }

                autoscroll(with: nextEvent)
                let current = convert(nextEvent.locationInWindow, from: nil)
                updateMarquee(from: startPoint, to: current, baseSelection: baseSelection, mode: mode)
            }

            marqueeOverlay.selectionRect = .zero
        }

        private func updateMarquee(
            from start: NSPoint,
            to current: NSPoint,
            baseSelection: Set<URL>,
            mode: MarqueeSelectionMode
        ) {
            let clampedX = min(max(current.x, bounds.minX), bounds.maxX)
            let clampedY = min(max(current.y, bounds.minY), bounds.maxY)
            let rect = NSRect(
                x: min(start.x, clampedX),
                y: min(start.y, clampedY),
                width: abs(clampedX - start.x),
                height: abs(clampedY - start.y)
            )
            marqueeOverlay.selectionRect = rect

            guard let coordinator else { return }
            let rowRange = rows(in: rect)
            var hitRows = IndexSet()
            if rowRange.length > 0 {
                for r in rowRange.location ..< (rowRange.location + rowRange.length) {
                    if self.rect(ofRow: r).intersects(rect) {
                        hitRows.insert(r)
                    }
                }
            }
            coordinator.applyMarqueeRows(hitRows, baseSelection: baseSelection, mode: mode, in: self)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            if event.type == .leftMouseDown && event.modifierFlags.contains(.control) {
                return nil
            }

            coordinator?.onActivate()
            let point = convert(event.locationInWindow, from: nil)
            let clickedRow = row(at: point)
            if clickedRow >= 0, coordinator?.fileItem(atTableRow: clickedRow) != nil {
                if !selectedRowIndexes.contains(clickedRow) {
                    coordinator?.handleRowClick(clickedRow, mode: .replace, in: self)
                }
                return coordinator?.buildItemContextMenu(clickedRow: clickedRow)
            } else {
                coordinator?.clearSelection(in: self)
                return coordinator?.buildEmptySpaceContextMenu()
            }
        }

        override func keyDown(with event: NSEvent) {
            guard let coordinator else {
                super.keyDown(with: event)
                return
            }
            coordinator.onActivate()

            if let editor = window?.firstResponder as? NSTextView,
               editor.isFieldEditor {
                super.keyDown(with: event)
                return
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let navFlags = flags.subtracting([.numericPad, .function])
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // Ctrl + Space -> Toggle focused item
            if event.keyCode == 49 && navFlags == .control {
                coordinator.toggleFocusedSelection(in: self)
                return
            }

            // Space -> QuickLook
            if event.keyCode == 49 && navFlags.isEmpty {
                coordinator.workspace.triggerQuickLook(in: coordinator.pane)
                return
            }

            // Arrow Up / Down with plain, Shift (range), or Ctrl (focus cursor only)
            if event.keyCode == 126 || event.keyCode == 125 {
                let delta = event.keyCode == 126 ? -1 : 1
                if navFlags.isEmpty {
                    coordinator.moveSelection(delta: delta, extending: false, in: self)
                    return
                } else if navFlags == .shift {
                    coordinator.moveSelection(delta: delta, extending: true, in: self)
                    return
                } else if navFlags == .control {
                    coordinator.moveFocusOnly(delta: delta, in: self)
                    return
                } else if navFlags == .command {
                    if event.keyCode == 126 {
                        coordinator.pane.goUp()
                    } else {
                        coordinator.openSelectedItems()
                    }
                    return
                }
            }

            // Home / End
            if event.keyCode == 115 || event.keyCode == 119 {
                if navFlags.isEmpty || navFlags == .shift {
                    coordinator.moveSelectionToBoundary(
                        isEnd: event.keyCode == 119,
                        extending: navFlags.contains(.shift),
                        in: self
                    )
                    return
                }
            }

            // PageUp / PageDown
            if event.keyCode == 116 || event.keyCode == 121 {
                if navFlags.isEmpty || navFlags == .shift {
                    let pageRows = max(1, Int(visibleRect.height / max(rowHeight + intercellSpacing.height, 1)) - 1)
                    let delta = event.keyCode == 116 ? -pageRows : pageRows
                    coordinator.moveSelection(delta: delta, extending: navFlags.contains(.shift), in: self)
                    return
                }
            }

            // Enter / Return -> Open selected item(s)
            if (event.keyCode == 36 || event.keyCode == 76) && navFlags.isEmpty {
                coordinator.openSelectedItems()
                return
            }

            // F2 -> Inline Rename
            if event.keyCode == 120 && navFlags.isEmpty {
                if let first = coordinator.pane.selectedItems.first {
                    coordinator.beginInlineRename(for: first.url)
                }
                return
            }

            // Backspace without modifiers -> Go up
            if event.keyCode == 51 && navFlags.isEmpty {
                coordinator.pane.goUp()
                return
            }

            // Permanent Delete: Shift+Delete or Option+Cmd+Backspace
            if (event.keyCode == 117 && navFlags == .shift) ||
               (event.keyCode == 51 && navFlags == [.command, .option]) {
                coordinator.workspace.requestPermanentDeleteSelected(in: coordinator.pane)
                return
            }

            // Cmd+Backspace or Forward Delete -> Move to Trash
            if (event.keyCode == 51 && navFlags == .command) || (event.keyCode == 117 && navFlags.isEmpty) {
                coordinator.workspace.trashSelected(in: coordinator.pane)
                return
            }

            // Tab -> Switch pane
            if event.keyCode == 48 && navFlags.isEmpty {
                coordinator.workspace.cycleActivePane()
                return
            }

            // Esc -> Clear Cut highlight
            if event.keyCode == 53 && navFlags.isEmpty {
                coordinator.workspace.clipboard.clearCutIfNeeded()
                return
            }

            // Shift+Cmd+Z -> Redo
            if navFlags == [.command, .shift] && chars == "z" {
                coordinator.workspace.redoLastOperation()
                return
            }

            // Shift+Cmd+I -> Invert Selection
            if navFlags == [.command, .shift] && chars == "i" {
                coordinator.invertSelection(in: self)
                return
            }

            // Shift+Cmd+T -> Reopen Closed Tab
            if navFlags == [.command, .shift] && chars == "t" {
                _ = coordinator.pane.reopenClosedTab()
                return
            }

            // Option+Cmd+A -> Deselect All
            if navFlags == [.command, .option] && chars == "a" {
                coordinator.clearSelection(in: self)
                return
            }

            // Command shortcuts
            if navFlags == .command {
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
                    coordinator.selectAll(in: self)
                    return
                default:
                    break
                }
            }

            super.keyDown(with: event)
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        enum ColID {
            static let name = NSUserInterfaceItemIdentifier("name")
            static let dateModified = NSUserInterfaceItemIdentifier(FileTableColumn.dateModified.rawValue)
            static let dateCreated = NSUserInterfaceItemIdentifier(FileTableColumn.dateCreated.rawValue)
            static let size = NSUserInterfaceItemIdentifier(FileTableColumn.size.rawValue)
            static let kind = NSUserInterfaceItemIdentifier(FileTableColumn.kind.rawValue)
            static let fileExtension = NSUserInterfaceItemIdentifier(FileTableColumn.fileExtension.rawValue)
            static let relativePath = NSUserInterfaceItemIdentifier(FileTableColumn.relativePath.rawValue)
        }

        var pane: PaneController
        var workspace: WorkspaceStore
        var onActivate: () -> Void
        weak var tableView: FileTableView?

        var items: [FileItem] = []
        var rows: [TableRow] = []
        var cutURLs: Set<URL> = []
        var showCheckboxes: Bool = false
        var groupBy: GroupByField = .none
        var focusedURL: URL?
        var isSyncingSelection = false
        var needsDeferredReload = false
        private var renamingURL: URL?

        var isRenaming: Bool { renamingURL != nil }

        init(pane: PaneController, workspace: WorkspaceStore, onActivate: @escaping () -> Void) {
            self.pane = pane
            self.workspace = workspace
            self.onActivate = onActivate
        }

        func rebuildRows() {
            if groupBy == .none {
                rows = items.map { .item($0) }
                return
            }
            let sections = FileGrouping.group(items, by: groupBy)
            var built: [TableRow] = []
            built.reserveCapacity(items.count + sections.count)
            for sec in sections {
                built.append(.groupHeader(title: sec.title, count: sec.items.count))
                for item in sec.items {
                    built.append(.item(item))
                }
            }
            rows = built
        }

        func fileItem(atTableRow row: Int) -> FileItem? {
            guard row >= 0 && row < rows.count else { return nil }
            if case .item(let item) = rows[row] {
                return item
            }
            return nil
        }

        func tableRow(forItemURL url: URL) -> Int? {
            let normalized = url.resolvedFileURL
            return rows.firstIndex { row in
                if case .item(let item) = row {
                    return item.url.resolvedFileURL == normalized
                }
                return false
            }
        }

        // MARK: Column Visibility & Header Menu

        func syncColumnVisibility(
            in tableView: NSTableView,
            visibleColumns: [String],
            isRecursiveSearchActive: Bool
        ) {
            let visibleSet = Set(visibleColumns)
            for col in tableView.tableColumns {
                if col.identifier == ColID.name {
                    col.isHidden = false
                    continue
                }
                if col.identifier == ColID.relativePath {
                    col.isHidden = !(isRecursiveSearchActive || visibleSet.contains(FileTableColumn.relativePath.rawValue))
                } else {
                    col.isHidden = !visibleSet.contains(col.identifier.rawValue)
                }
            }
        }

        func buildHeaderContextMenu() -> NSMenu {
            let menu = NSMenu()
            for col in FileTableColumn.allCases {
                let item = NSMenuItem(title: col.displayName, action: #selector(toggleTableColumn(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = col.rawValue
                item.state = workspace.settings.isColumnVisible(col) ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
            let fitItem = NSMenuItem(title: "自动调整列宽", action: #selector(autoFitColumns), keyEquivalent: "")
            fitItem.target = self
            menu.addItem(fitItem)

            let resetItem = NSMenuItem(title: "恢复默认列", action: #selector(resetDefaultColumns), keyEquivalent: "")
            resetItem.target = self
            menu.addItem(resetItem)
            return menu
        }

        @objc private func toggleTableColumn(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let col = FileTableColumn(rawValue: raw) else { return }
            workspace.settings.toggleColumn(col)
        }

        @objc private func autoFitColumns() {
            guard let tableView else { return }
            for col in tableView.tableColumns where !col.isHidden {
                if col.identifier == ColID.name {
                    let maxNameWidth = items.prefix(200).reduce(CGFloat(160)) { best, item in
                        let w = (item.name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width + 58
                        return max(best, w)
                    }
                    col.width = min(max(maxNameWidth, col.minWidth), 460)
                } else if let spec = FileTableColumn(rawValue: col.identifier.rawValue) {
                    col.width = spec.defaultWidth
                }
            }
        }

        @objc private func resetDefaultColumns() {
            workspace.settings.resetTableColumns()
            if let tableView {
                // Restore column order with Name first
                let desiredOrder = [ColID.name.rawValue] + FileTableColumn.allCases.map(\.rawValue)
                for (targetIdx, rawID) in desiredOrder.enumerated() {
                    if let currentIdx = tableView.tableColumns.firstIndex(where: { $0.identifier.rawValue == rawID }),
                       currentIdx != targetIdx {
                        tableView.moveColumn(currentIdx, toColumn: targetIdx)
                    }
                }
                autoFitColumns()
            }
        }

        // MARK: DataSource & Delegate

        func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            guard row >= 0 && row < rows.count else { return false }
            if case .groupHeader = rows[row] { return true }
            return false
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            fileItem(atTableRow: row) != nil
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard row >= 0 && row < rows.count else { return 28 }
            if case .groupHeader = rows[row] { return 26 }
            return 28
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let rowView = FileTableRowView()
            rowView.isKeyboardFocused = shouldShowFocusRing(forTableRow: row)
            return rowView
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            fileItem(atTableRow: row)?.name
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0 && row < rows.count else { return nil }

            switch rows[row] {
            case .groupHeader(let title, let count):
                let cellID = NSUserInterfaceItemIdentifier("GroupHeaderCell")
                let cell: NSTableCellView
                if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView {
                    cell = reused
                } else {
                    cell = NSTableCellView()
                    cell.identifier = cellID
                    let tf = NSTextField(labelWithString: "")
                    tf.translatesAutoresizingMaskIntoConstraints = false
                    tf.font = .systemFont(ofSize: 11.5, weight: .semibold)
                    tf.textColor = .secondaryLabelColor
                    cell.addSubview(tf)
                    cell.textField = tf
                    NSLayoutConstraint.activate([
                        tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10),
                        tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                        tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                    ])
                }
                cell.textField?.stringValue = "\(title)（\(count)）"
                return cell

            case .item(let item):
                guard let colID = tableColumn?.identifier else { return nil }
                let isCut = cutURLs.contains(item.url.standardizedFileURL)
                let rowAlpha: CGFloat = isCut ? 0.42 : (item.isHidden ? 0.65 : 1.0)

                switch colID {
                case ColID.name:
                    let cellID = NSUserInterfaceItemIdentifier("NameCell")
                    let cell: FileNameCellView
                    if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? FileNameCellView {
                        cell = reused
                    } else {
                        cell = FileNameCellView()
                        cell.identifier = cellID
                        cell.checkbox.target = self
                        cell.checkbox.action = #selector(handleCheckboxToggle(_:))
                    }

                    cell.setCheckboxVisible(showCheckboxes, checked: pane.selectedURLs.contains(item.url))
                    cell.imageView?.image = FileSystemService.shared.icon(for: item.url, size: 18)
                    cell.textField?.stringValue = item.name
                    cell.textField?.textColor = .labelColor
                    cell.textField?.delegate = self
                    cell.alphaValue = rowAlpha
                    return cell

                case ColID.dateModified:
                    return makeTextCell(in: tableView, id: "DateModCell", text: item.formattedDate, alignment: .left, color: .secondaryLabelColor, monospacedDigits: true, alpha: rowAlpha)

                case ColID.dateCreated:
                    return makeTextCell(in: tableView, id: "DateCreCell", text: item.formattedCreationDate, alignment: .left, color: .secondaryLabelColor, monospacedDigits: true, alpha: rowAlpha)

                case ColID.size:
                    return makeTextCell(in: tableView, id: "SizeCell", text: item.formattedSize, alignment: .right, color: .secondaryLabelColor, monospacedDigits: true, alpha: rowAlpha)

                case ColID.kind:
                    return makeTextCell(in: tableView, id: "KindCell", text: item.typeDescription, alignment: .left, color: .secondaryLabelColor, monospacedDigits: false, alpha: rowAlpha)

                case ColID.fileExtension:
                    return makeTextCell(in: tableView, id: "ExtCell", text: item.displayExtension, alignment: .left, color: .secondaryLabelColor, monospacedDigits: true, alpha: rowAlpha)

                case ColID.relativePath:
                    return makeTextCell(in: tableView, id: "RelPathCell", text: item.relativeParentPath(from: pane.currentURL), alignment: .left, color: .secondaryLabelColor, monospacedDigits: false, alpha: rowAlpha)

                default:
                    return nil
                }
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

        // MARK: Selection Engine Integration

        @objc private func handleCheckboxToggle(_ sender: NSButton) {
            guard let tableView else { return }
            let row = tableView.row(for: sender)
            guard fileItem(atTableRow: row) != nil else { return }
            onActivate()
            tableView.window?.makeFirstResponder(tableView)
            handleRowClick(row, mode: .toggle, in: tableView)
        }

        func handleRowClick(_ row: Int, mode: SelectionClickMode, in tableView: NSTableView) {
            guard let item = fileItem(atTableRow: row) else { return }
            pane.handleItemClick(item.url, mode: mode)
            applyPaneSelectionToTable(tableView)
        }

        func clearSelection(in tableView: NSTableView) {
            pane.clearSelection()
            applyPaneSelectionToTable(tableView)
        }

        func selectAll(in tableView: NSTableView) {
            pane.selectAll()
            applyPaneSelectionToTable(tableView)
        }

        func invertSelection(in tableView: NSTableView) {
            pane.invertSelection()
            applyPaneSelectionToTable(tableView)
        }

        func applyMarqueeRows(
            _ hitRows: IndexSet,
            baseSelection: Set<URL>,
            mode: MarqueeSelectionMode,
            in tableView: NSTableView
        ) {
            var urls = Set<URL>()
            for r in hitRows {
                if let item = fileItem(atTableRow: r) {
                    urls.insert(item.url)
                }
            }
            pane.applyMarqueeSelection(intersecting: urls, baseSelection: baseSelection, mode: mode)
            applyPaneSelectionToTable(tableView)
        }

        func moveSelection(delta: Int, extending: Bool, in tableView: NSTableView) {
            if let nextItemIdx = pane.moveSelection(delta: delta, extending: extending),
               nextItemIdx >= 0 && nextItemIdx < items.count {
                applyPaneSelectionToTable(tableView)
                if let tr = tableRow(forItemURL: items[nextItemIdx].url) {
                    tableView.scrollRowToVisible(tr)
                }
            }
        }

        func moveSelectionToBoundary(isEnd: Bool, extending: Bool, in tableView: NSTableView) {
            if let nextItemIdx = pane.moveSelectionToBoundary(isEnd: isEnd, extending: extending),
               nextItemIdx >= 0 && nextItemIdx < items.count {
                applyPaneSelectionToTable(tableView)
                if let tr = tableRow(forItemURL: items[nextItemIdx].url) {
                    tableView.scrollRowToVisible(tr)
                }
            }
        }

        func moveFocusOnly(delta: Int, in tableView: NSTableView) {
            if let nextItemIdx = pane.moveFocusOnly(delta: delta),
               nextItemIdx >= 0 && nextItemIdx < items.count {
                focusedURL = pane.focusedURL
                refreshCheckboxAndFocusVisuals(in: tableView)
                if let tr = tableRow(forItemURL: items[nextItemIdx].url) {
                    tableView.scrollRowToVisible(tr)
                }
            }
        }

        func toggleFocusedSelection(in tableView: NSTableView) {
            pane.toggleFocusedSelection()
            applyPaneSelectionToTable(tableView)
        }

        func syncAnchorAfterNativeClick(clickedRow: Int, in tableView: NSTableView) {
            guard let item = fileItem(atTableRow: clickedRow) else { return }
            if tableView.selectedRowIndexes == IndexSet(integer: clickedRow) {
                pane.selectionAnchorURL = item.url
                pane.focusedURL = item.url
                focusedURL = item.url
            }
            refreshCheckboxAndFocusVisuals(in: tableView)
        }

        private func applyPaneSelectionToTable(_ tableView: NSTableView) {
            focusedURL = pane.focusedURL
            isSyncingSelection = true
            applySelection(pane.selectedURLs, to: tableView)
            isSyncingSelection = false
            refreshCheckboxAndFocusVisuals(in: tableView)
        }

        private func shouldShowFocusRing(forTableRow row: Int) -> Bool {
            guard let item = fileItem(atTableRow: row),
                  let focused = pane.focusedURL else { return false }
            return item.url == focused && !pane.selectedURLs.contains(item.url)
        }

        func refreshCheckboxAndFocusVisuals(in tableView: NSTableView) {
            let visibleRange = tableView.rows(in: tableView.visibleRect)
            guard visibleRange.length > 0 else { return }
            let nameColIdx = tableView.column(withIdentifier: ColID.name)
            for r in visibleRange.location ..< (visibleRange.location + visibleRange.length) {
                if let item = fileItem(atTableRow: r),
                   showCheckboxes,
                   nameColIdx >= 0,
                   let cell = tableView.view(atColumn: nameColIdx, row: r, makeIfNecessary: false) as? FileNameCellView {
                    cell.setCheckboxVisible(true, checked: pane.selectedURLs.contains(item.url))
                }
                if let rowView = tableView.rowView(atRow: r, makeIfNecessary: false) as? FileTableRowView {
                    rowView.isKeyboardFocused = shouldShowFocusRing(forTableRow: r)
                }
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            syncSelectionToPane(tableView)
            refreshCheckboxAndFocusVisuals(in: tableView)
        }

        func syncSelectionToPane(_ tableView: NSTableView) {
            let urls = selectedURLs(in: tableView)
            pane.selectedURLs = urls
            if urls.count == 1, let only = urls.first {
                pane.selectionAnchorURL = only
                pane.focusedURL = only
            }
            QuickLookService.shared.updateSelectionIfVisible(urls: Array(urls))
        }

        func selectedURLs(in tableView: NSTableView) -> Set<URL> {
            var urls = Set<URL>()
            for idx in tableView.selectedRowIndexes {
                if let item = fileItem(atTableRow: idx) {
                    urls.insert(item.url)
                }
            }
            return urls
        }

        func applySelection(_ urls: Set<URL>, to tableView: NSTableView) {
            var indexes = IndexSet()
            for (idx, row) in rows.enumerated() {
                if case .item(let item) = row, urls.contains(item.url) {
                    indexes.insert(idx)
                }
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
            activateRow(sender.clickedRow)
        }

        func activateRow(_ row: Int) {
            guard let item = fileItem(atTableRow: row) else { return }
            pane.activateItem(item)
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

        // MARK: Inline Rename (F2 & New Item)

        func beginInlineRename(for url: URL) {
            guard let tableView,
                  let row = tableRow(forItemURL: url),
                  let item = fileItem(atTableRow: row) else {
                return
            }

            tableView.layoutSubtreeIfNeeded()
            tableView.scrollRowToVisible(row)
            handleRowClick(row, mode: .replace, in: tableView)
            tableView.layoutSubtreeIfNeeded()

            let nameColIdx = tableView.column(withIdentifier: ColID.name)
            guard nameColIdx >= 0,
                  let cell = tableView.view(atColumn: nameColIdx, row: row, makeIfNecessary: true) as? NSTableCellView,
                  let textField = cell.textField else {
                return
            }

            renamingURL = item.url.resolvedFileURL
            textField.isEditable = true
            textField.isSelectable = true
            textField.drawsBackground = true
            textField.backgroundColor = .textBackgroundColor
            textField.isBezeled = true
            textField.bezelStyle = .roundedBezel

            tableView.window?.makeKey()
            tableView.window?.makeFirstResponder(textField)

            if let editor = (textField.currentEditor() as? NSTextView)
                ?? (tableView.window?.fieldEditor(true, for: textField) as? NSTextView) {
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
            if movement == NSTextMovement.cancel.rawValue {
                textField.stringValue = targetURL.lastPathComponent
                tableView?.window?.makeFirstResponder(tableView)
                flushDeferredReloadIfNeeded()
                return
            }

            workspace.renameItem(at: targetURL, to: newName, in: pane)
            tableView?.window?.makeFirstResponder(tableView)
            flushDeferredReloadIfNeeded()
        }

        private func flushDeferredReloadIfNeeded() {
            guard needsDeferredReload, let tableView else { return }
            needsDeferredReload = false
            items = pane.displayedItems
            rebuildRows()
            isSyncingSelection = true
            tableView.reloadData()
            applySelection(pane.selectedURLs, to: tableView)
            isSyncingSelection = false
            refreshCheckboxAndFocusVisuals(in: tableView)
        }

        // MARK: Drag & Drop

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard let item = fileItem(atTableRow: row) else { return nil }
            return item.url.resolvedFileURL as NSURL
        }

        private func resolvedDropTarget(
            in tableView: NSTableView,
            draggingInfo info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation,
            draggedURLs: [URL]
        ) -> (row: Int?, directory: URL) {
            let loc = tableView.convert(info.draggingLocation, from: nil)
            let hoveredRow = tableView.row(at: loc)
            let candidateRow = hoveredRow >= 0 ? hoveredRow : (dropOperation == .on ? row : -1)

            if candidateRow >= 0,
               let targetItem = fileItem(atTableRow: candidateRow),
               targetItem.isNavigableFolder {
                let targetURL = targetItem.url.resolvedFileURL
                let isSelfOrDescendant = draggedURLs.contains { src in
                    targetURL == src || targetURL.path.hasPrefix(src.path + "/")
                }
                if !isSelfOrDescendant {
                    return (candidateRow, targetURL)
                }
            }
            return (nil, pane.currentURL.resolvedFileURL)
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: any NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            let urls = info.draggingPasteboard.readResolvedFileURLs()
            guard !urls.isEmpty else { return [] }

            let target = resolvedDropTarget(
                in: tableView,
                draggingInfo: info,
                proposedRow: row,
                proposedDropOperation: dropOperation,
                draggedURLs: urls
            )

            if let folderRow = target.row {
                tableView.setDropRow(folderRow, dropOperation: .on)
            } else {
                tableView.setDropRow(-1, dropOperation: .on)
            }

            let targetDir = target.directory
            for url in urls {
                if url == targetDir || targetDir.path.hasPrefix(url.path + "/") {
                    return []
                }
            }

            let optionHeld = NSEvent.modifierFlags.contains(.option)
            let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, targetDir) } ?? false
            let isCopy = optionHeld || isCrossVolume

            // Disallow no-op move onto the exact directory the items already live in
            if !isCopy && urls.allSatisfy({ $0.deletingLastPathComponent().resolvedFileURL == targetDir }) {
                return []
            }

            return isCopy ? .copy : .move
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: any NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            let urls = info.draggingPasteboard.readResolvedFileURLs()
            guard !urls.isEmpty else { return false }

            let target = resolvedDropTarget(
                in: tableView,
                draggingInfo: info,
                proposedRow: row,
                proposedDropOperation: dropOperation,
                draggedURLs: urls
            )
            let destination = target.directory

            let optionHeld = NSEvent.modifierFlags.contains(.option)
            let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, destination) } ?? false
            let isCopy = optionHeld || isCrossVolume

            if !isCopy && urls.allSatisfy({ $0.deletingLastPathComponent().resolvedFileURL == destination }) {
                return false
            }

            workspace.handleDrop(urls: urls, onto: destination, copy: isCopy)
            return true
        }

        // MARK: Context Menus

        func buildItemContextMenu(clickedRow: Int) -> NSMenu {
            let menu = NSMenu()
            let selected = pane.selectedItems
            let primary = fileItem(atTableRow: clickedRow) ?? selected.first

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
            addMenuItem(to: menu, title: "永久删除… (⌥⌘⌫)", action: #selector(ctxPermanentDelete))
            menu.addItem(.separator())

            addMenuItem(to: menu, title: "反向选择 (⇧⌘I)", action: #selector(ctxInvertSelection))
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
            addMenuItem(to: menu, title: "属性 / 显示简介 (⌘I)", action: #selector(ctxGetInfo))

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

            let groupItem = NSMenuItem(title: "分组依据", action: nil, keyEquivalent: "")
            let groupMenu = NSMenu()
            for field in GroupByField.allCases {
                let g = NSMenuItem(title: field.displayName, action: #selector(ctxSetGroupBy(_:)), keyEquivalent: "")
                g.target = self
                g.representedObject = field.rawValue
                g.state = workspace.settings.groupBy == field ? .on : .off
                groupMenu.addItem(g)
            }
            groupItem.submenu = groupMenu
            menu.addItem(groupItem)

            addMenuItem(to: menu, title: "全选 (⌘A)", action: #selector(ctxSelectAll))
            addMenuItem(to: menu, title: "反向选择 (⇧⌘I)", action: #selector(ctxInvertSelection))
            menu.addItem(.separator())

            let currentInTree = workspace.settings.isFolderTreeRoot(pane.currentURL)
            addMenuItem(
                to: menu,
                title: currentInTree ? "从目录树移除当前目录" : "添加当前目录到目录树",
                action: #selector(ctxToggleCurrentFolderTreeRoot)
            )
            addMenuItem(to: menu, title: "在目录树中定位当前目录", action: #selector(ctxRevealInTree))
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
        @objc private func ctxPermanentDelete() { workspace.requestPermanentDeleteSelected(in: pane) }
        @objc private func ctxSelectAll() {
            if let tableView { selectAll(in: tableView) } else { pane.selectAll() }
        }
        @objc private func ctxInvertSelection() {
            if let tableView { invertSelection(in: tableView) } else { pane.invertSelection() }
        }
        @objc private func ctxSetGroupBy(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let field = GroupByField(rawValue: raw) else { return }
            workspace.settings.groupBy = field
        }
        @objc private func ctxRevealInTree() {
            workspace.revealCurrentDirectoryInTree(url: pane.currentURL)
        }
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
