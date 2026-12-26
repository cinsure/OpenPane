import SwiftUI
import AppKit

struct FileGridView: NSViewRepresentable {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let cutURLs: Set<URL>
    let showCheckboxes: Bool
    let groupBy: GroupByField
    let iconSize: Double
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

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = Self.tileSize(for: iconSize)
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 12
        layout.sectionInset = NSEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)

        let collectionView = FileCollectionView()
        collectionView.coordinator = context.coordinator
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.textBackgroundColor]
        collectionView.register(GridCollectionItem.self, forItemWithIdentifier: GridCollectionItem.reuseID)
        collectionView.register(
            GridSectionHeaderView.self,
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader,
            withIdentifier: GridSectionHeaderView.reuseID
        )

        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator

        collectionView.registerForDraggedTypes([.fileURL])
        collectionView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        collectionView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)

        scrollView.documentView = collectionView
        context.coordinator.collectionView = collectionView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.pane = pane
        coordinator.workspace = workspace
        coordinator.onActivate = onActivate

        guard let collectionView = coordinator.collectionView else { return }

        let newItems = pane.displayedItems
        let itemsChanged = coordinator.items != newItems
        let cutChanged = coordinator.cutURLs != cutURLs
        let checkboxesChanged = coordinator.showCheckboxes != showCheckboxes
        let groupChanged = coordinator.groupBy != groupBy
        let sizeChanged = abs(coordinator.iconSize - iconSize) > 0.5
        let focusChanged = coordinator.focusedURL != pane.focusedURL

        coordinator.items = newItems
        coordinator.cutURLs = cutURLs
        coordinator.showCheckboxes = showCheckboxes
        coordinator.groupBy = groupBy
        coordinator.iconSize = iconSize
        coordinator.focusedURL = pane.focusedURL

        if let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout {
            let newTileSize = Self.tileSize(for: iconSize)
            if layout.itemSize != newTileSize {
                layout.itemSize = newTileSize
                layout.invalidateLayout()
            }
        }

        if itemsChanged || cutChanged || checkboxesChanged || groupChanged || sizeChanged {
            if coordinator.isRenaming {
                coordinator.needsDeferredReload = true
            } else {
                coordinator.rebuildSections()
                coordinator.isSyncingSelection = true
                collectionView.reloadData()
                coordinator.applySelection(pane.selectedURLs, to: collectionView)
                coordinator.isSyncingSelection = false
                coordinator.refreshVisibleItemVisuals(in: collectionView)
            }
        } else if !coordinator.isRenaming {
            let currentSelection = coordinator.selectedURLs(in: collectionView)
            if currentSelection != pane.selectedURLs {
                coordinator.isSyncingSelection = true
                coordinator.applySelection(pane.selectedURLs, to: collectionView)
                coordinator.isSyncingSelection = false
                coordinator.refreshVisibleItemVisuals(in: collectionView)
            } else if focusChanged {
                coordinator.refreshVisibleItemVisuals(in: collectionView)
            }
        }

        if let renameURL = pane.pendingRenameURL,
           coordinator.indexPath(forItemURL: renameURL) != nil {
            pane.pendingRenameURL = nil
            DispatchQueue.main.async {
                coordinator.beginInlineRename(for: renameURL)
            }
        }
    }

    static func tileSize(for iconSize: Double) -> NSSize {
        let clamped = CGFloat(min(max(iconSize, 44), 160))
        return NSSize(width: max(100, clamped + 48), height: clamped + 54)
    }

    // MARK: - Section Header View (Group By)

    final class GridSectionHeaderView: NSView, NSCollectionViewElement {
        static let reuseID = NSUserInterfaceItemIdentifier("OpenPaneGridSectionHeader")

        private let titleLabel = NSTextField(labelWithString: "")
        private let divider = NSView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
            titleLabel.textColor = .secondaryLabelColor

            divider.translatesAutoresizingMaskIntoConstraints = false
            divider.wantsLayer = true

            addSubview(titleLabel)
            addSubview(divider)

            NSLayoutConstraint.activate([
                titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
                titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

                divider.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 10),
                divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
                divider.centerYAnchor.constraint(equalTo: centerYAnchor),
                divider.heightAnchor.constraint(equalToConstant: 1)
            ])
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateDividerColor()
        }

        func configure(title: String, count: Int) {
            titleLabel.stringValue = "\(title)（\(count)）"
            updateDividerColor()
        }

        private func updateDividerColor() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                divider.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
            }
        }
    }

    // MARK: - Grid Tile View & Collection Item

    final class GridTileRootView: NSView {
        let checkbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        let iconView = NSImageView()
        let labelPill = NSView()
        let nameField = NSTextField()

        private var iconWidthConstraint: NSLayoutConstraint!
        private var iconHeightConstraint: NSLayoutConstraint!
        private var nameMaxWidthConstraint: NSLayoutConstraint!

        private var isSelectedState = false
        private var isFocusedState = false
        private var isHoveredState = false
        private var isDropTargetState = false
        private var isThumbnailImage = false
        private var trackingArea: NSTrackingArea?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.cornerRadius = 10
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
            iconView.wantsLayer = true
            iconView.layer?.cornerRadius = 6
            iconView.layer?.masksToBounds = true

            labelPill.translatesAutoresizingMaskIntoConstraints = false
            labelPill.wantsLayer = true
            labelPill.layer?.cornerRadius = 5

            nameField.translatesAutoresizingMaskIntoConstraints = false
            nameField.isBordered = false
            nameField.drawsBackground = false
            nameField.isEditable = false
            nameField.isSelectable = false
            nameField.alignment = .center
            nameField.lineBreakMode = .byTruncatingMiddle
            nameField.maximumNumberOfLines = 2
            nameField.usesSingleLineMode = false
            nameField.cell?.wraps = true
            nameField.font = .systemFont(ofSize: 11.5)
            nameField.focusRingType = .default

            addSubview(iconView)
            addSubview(labelPill)
            labelPill.addSubview(nameField)
            addSubview(checkbox)

            iconWidthConstraint = iconView.widthAnchor.constraint(equalToConstant: 64)
            iconHeightConstraint = iconView.heightAnchor.constraint(equalToConstant: 64)
            nameMaxWidthConstraint = nameField.widthAnchor.constraint(lessThanOrEqualToConstant: 96)

            NSLayoutConstraint.activate([
                checkbox.topAnchor.constraint(equalTo: topAnchor, constant: 6),
                checkbox.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),

                iconView.topAnchor.constraint(equalTo: topAnchor, constant: 10),
                iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
                iconWidthConstraint,
                iconHeightConstraint,

                labelPill.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 6),
                labelPill.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
                labelPill.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
                labelPill.centerXAnchor.constraint(equalTo: centerXAnchor),
                labelPill.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -4),

                nameField.topAnchor.constraint(equalTo: labelPill.topAnchor, constant: 2),
                nameField.bottomAnchor.constraint(equalTo: labelPill.bottomAnchor, constant: -2),
                nameField.leadingAnchor.constraint(equalTo: labelPill.leadingAnchor, constant: 6),
                nameField.trailingAnchor.constraint(equalTo: labelPill.trailingAnchor, constant: -6),
                nameMaxWidthConstraint
            ])
        }

        func setIconDimension(_ dimension: CGFloat) {
            iconWidthConstraint.constant = dimension
            iconHeightConstraint.constant = dimension
            nameMaxWidthConstraint.constant = max(84, dimension + 30)
        }

        func setImage(_ image: NSImage, isThumbnail: Bool) {
            iconView.image = image
            isThumbnailImage = isThumbnail
            updateThumbnailChrome()
        }

        private func updateThumbnailChrome() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                if isThumbnailImage {
                    iconView.layer?.borderWidth = 0.5
                    iconView.layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.6).cgColor
                    iconView.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.35).cgColor
                } else {
                    iconView.layer?.borderWidth = 0
                    iconView.layer?.borderColor = nil
                    iconView.layer?.backgroundColor = NSColor.clear.cgColor
                }
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea {
                removeTrackingArea(trackingArea)
            }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            isHoveredState = true
            updateAppearance()
        }

        override func mouseExited(with event: NSEvent) {
            isHoveredState = false
            updateAppearance()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateAppearance()
            updateThumbnailChrome()
        }

        func configureVisualState(
            selected: Bool,
            focused: Bool,
            dropTarget: Bool,
            showCheckbox: Bool
        ) {
            isSelectedState = selected
            isFocusedState = focused
            isDropTargetState = dropTarget
            checkbox.isHidden = !showCheckbox
            checkbox.state = selected ? .on : .off
            updateAppearance()
        }

        func updateAppearance() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                if isDropTargetState {
                    layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
                    layer?.borderWidth = 1.5
                    layer?.borderColor = NSColor.controlAccentColor.cgColor
                } else if isSelectedState {
                    layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
                    layer?.borderWidth = 0
                    layer?.borderColor = nil
                } else if isHoveredState {
                    layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
                    layer?.borderWidth = isFocusedState ? 1.25 : 0
                    layer?.borderColor = isFocusedState ? NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor : nil
                } else {
                    layer?.backgroundColor = NSColor.clear.cgColor
                    layer?.borderWidth = isFocusedState ? 1.25 : 0
                    layer?.borderColor = isFocusedState ? NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor : nil
                }

                if nameField.isEditable {
                    labelPill.layer?.backgroundColor = NSColor.clear.cgColor
                    nameField.textColor = .labelColor
                } else if isSelectedState {
                    labelPill.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                    nameField.textColor = .white
                    nameField.font = .systemFont(ofSize: 11.5, weight: .semibold)
                } else {
                    labelPill.layer?.backgroundColor = NSColor.clear.cgColor
                    nameField.textColor = .labelColor
                    nameField.font = .systemFont(ofSize: 11.5, weight: .regular)
                }
            }
        }
    }

    final class GridCollectionItem: NSCollectionViewItem {
        static let reuseID = NSUserInterfaceItemIdentifier("OpenPaneGridItem")

        let tileView = GridTileRootView()
        var itemURL: URL?

        override func loadView() {
            self.view = tileView
            self.imageView = tileView.iconView
            self.textField = tileView.nameField
        }

        override var isSelected: Bool {
            didSet {
                tileView.checkbox.state = isSelected ? .on : .off
                tileView.updateAppearance()
            }
        }

        override func prepareForReuse() {
            super.prepareForReuse()
            itemURL = nil
            tileView.toolTip = nil
            tileView.nameField.isEditable = false
            tileView.nameField.isSelectable = false
            tileView.nameField.drawsBackground = false
            tileView.nameField.isBezeled = false
            tileView.configureVisualState(selected: false, focused: false, dropTarget: false, showCheckbox: false)
        }
    }

    // MARK: - Custom NSCollectionView Subclass

    final class FileCollectionView: NSCollectionView {
        weak var coordinator: Coordinator?
        private let marqueeOverlay = MarqueeOverlayView()
        private var typeSelectBuffer = ""
        private var typeSelectLastTime: TimeInterval = 0

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            addSubview(marqueeOverlay)
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            addSubview(marqueeOverlay)
        }

        override var acceptsFirstResponder: Bool { true }

        override func layout() {
            super.layout()
            marqueeOverlay.frame = bounds
            if marqueeOverlay.superview === self {
                addSubview(marqueeOverlay, positioned: .above, relativeTo: nil)
            }
        }

        func columnsPerRow() -> Int {
            guard let layout = collectionViewLayout as? NSCollectionViewFlowLayout else { return 1 }
            let available = max(1, bounds.width - layout.sectionInset.left - layout.sectionInset.right)
            let step = layout.itemSize.width + layout.minimumInteritemSpacing
            guard step > 0 else { return 1 }
            return max(1, Int(floor((available + layout.minimumInteritemSpacing) / step)))
        }

        override func scrollWheel(with event: NSEvent) {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Ctrl+Wheel (Windows) or Cmd+Wheel (macOS) zooms grid icon size smoothly
            if (flags.contains(.control) || flags.contains(.command)) && abs(event.scrollingDeltaY) > 0.1 {
                let step: Double = event.scrollingDeltaY > 0 ? 6 : -6
                coordinator?.workspace.settings.adjustGridIconSize(by: step)
                return
            }
            super.scrollWheel(with: event)
        }

        override func otherMouseDown(with event: NSEvent) {
            if event.buttonNumber == 2, let coordinator {
                coordinator.onActivate()
                let point = convert(event.locationInWindow, from: nil)
                if let ip = indexPathForItem(at: point),
                   let item = coordinator.fileItem(at: ip),
                   item.isNavigableFolder {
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
            let hitIndexPath = indexPathForItem(at: point)
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let clickMode = SelectionClickMode.from(modifierFlags: flags)
            let marqueeMode = MarqueeSelectionMode.from(modifierFlags: flags)

            if hitIndexPath != nil,
               let hitView = hitTest(point),
               hitView is NSButton {
                super.mouseDown(with: event)
                return
            }

            guard let indexPath = hitIndexPath else {
                let baseSelection = coordinator.pane.selectedURLs
                if marqueeMode == .replace {
                    coordinator.clearSelection(in: self)
                }
                trackMarquee(from: point, baseSelection: baseSelection, mode: marqueeMode)
                return
            }

            if event.clickCount == 2 && clickMode == .replace {
                if !selectionIndexPaths.contains(indexPath) {
                    coordinator.handleItemClick(at: indexPath, mode: .replace, in: self)
                }
                coordinator.activateItem(at: indexPath)
                return
            }

            if clickMode != .replace {
                coordinator.handleItemClick(at: indexPath, mode: clickMode, in: self)
                return
            }

            super.mouseDown(with: event)
            coordinator.syncAnchorAfterNativeClick(clickedIndexPath: indexPath, in: self)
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
                let clampedX = min(max(current.x, bounds.minX), bounds.maxX)
                let clampedY = min(max(current.y, bounds.minY), bounds.maxY)
                let rect = NSRect(
                    x: min(startPoint.x, clampedX),
                    y: min(startPoint.y, clampedY),
                    width: abs(clampedX - startPoint.x),
                    height: abs(clampedY - startPoint.y)
                )
                marqueeOverlay.selectionRect = rect

                guard let coordinator else { continue }
                var hitIndexPaths: [IndexPath] = []
                if let attrs = collectionViewLayout?.layoutAttributesForElements(in: rect) {
                    for attr in attrs where attr.representedElementCategory == .item {
                        if let ip = attr.indexPath, attr.frame.intersects(rect) {
                            hitIndexPaths.append(ip)
                        }
                    }
                }
                coordinator.applyMarqueeIndexPaths(hitIndexPaths, baseSelection: baseSelection, mode: mode, in: self)
            }

            marqueeOverlay.selectionRect = .zero
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            if event.type == .leftMouseDown && event.modifierFlags.contains(.control) {
                return nil
            }

            coordinator?.onActivate()
            let point = convert(event.locationInWindow, from: nil)
            if let indexPath = indexPathForItem(at: point) {
                if !selectionIndexPaths.contains(indexPath) {
                    coordinator?.handleItemClick(at: indexPath, mode: .replace, in: self)
                }
                return coordinator?.buildItemContextMenu(clickedIndexPath: indexPath)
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

            if event.keyCode == 49 && navFlags == .control {
                coordinator.toggleFocusedSelection(in: self)
                return
            }

            if event.keyCode == 49 && navFlags.isEmpty {
                coordinator.workspace.triggerQuickLook(in: coordinator.pane)
                return
            }

            let arrowDelta: Int? = {
                switch event.keyCode {
                case 123: return -1
                case 124: return 1
                case 126: return -columnsPerRow()
                case 125: return columnsPerRow()
                default: return nil
                }
            }()

            if let delta = arrowDelta {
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
                        return
                    } else if event.keyCode == 125 {
                        coordinator.openSelectedItems()
                        return
                    }
                }
            }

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

            if (event.keyCode == 36 || event.keyCode == 76) && navFlags.isEmpty {
                coordinator.openSelectedItems()
                return
            }

            if event.keyCode == 120 && navFlags.isEmpty {
                if let first = coordinator.pane.selectedItems.first {
                    coordinator.beginInlineRename(for: first.url)
                }
                return
            }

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

            if (event.keyCode == 51 && navFlags == .command) || (event.keyCode == 117 && navFlags.isEmpty) {
                coordinator.workspace.trashSelected(in: coordinator.pane)
                return
            }

            if event.keyCode == 48 && navFlags.isEmpty {
                coordinator.workspace.cycleActivePane()
                return
            }

            if event.keyCode == 53 && navFlags.isEmpty {
                coordinator.workspace.clipboard.clearCutIfNeeded()
                return
            }

            if navFlags == [.command, .shift] && chars == "z" {
                coordinator.workspace.redoLastOperation()
                return
            }

            if navFlags == [.command, .shift] && chars == "i" {
                coordinator.invertSelection(in: self)
                return
            }

            if navFlags == [.command, .shift] && chars == "t" {
                _ = coordinator.pane.reopenClosedTab()
                return
            }

            if navFlags == [.command, .option] && chars == "a" {
                coordinator.clearSelection(in: self)
                return
            }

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

            if navFlags.isEmpty || navFlags == .shift,
               let typed = event.characters,
               !typed.isEmpty,
               typed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) {
                let now = ProcessInfo.processInfo.systemUptime
                if now - typeSelectLastTime > 0.75 {
                    typeSelectBuffer = ""
                }
                typeSelectLastTime = now
                typeSelectBuffer.append(typed.lowercased())
                if coordinator.selectFirstMatching(prefix: typeSelectBuffer, in: self) {
                    return
                }
            }

            super.keyDown(with: event)
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate, NSCollectionViewDelegateFlowLayout, NSTextFieldDelegate {
        var pane: PaneController
        var workspace: WorkspaceStore
        var onActivate: () -> Void
        weak var collectionView: FileCollectionView?

        var items: [FileItem] = []
        var sections: [FileGroupSection] = []
        var cutURLs: Set<URL> = []
        var showCheckboxes: Bool = false
        var groupBy: GroupByField = .none
        var iconSize: Double = 64
        var focusedURL: URL?
        var isSyncingSelection = false
        var needsDeferredReload = false
        private var dropTargetIndexPath: IndexPath?
        private var renamingURL: URL?

        var isRenaming: Bool { renamingURL != nil }

        init(pane: PaneController, workspace: WorkspaceStore, onActivate: @escaping () -> Void) {
            self.pane = pane
            self.workspace = workspace
            self.onActivate = onActivate
        }

        func rebuildSections() {
            sections = FileGrouping.group(items, by: groupBy)
        }

        func fileItem(at indexPath: IndexPath) -> FileItem? {
            guard indexPath.section >= 0 && indexPath.section < sections.count else { return nil }
            let secItems = sections[indexPath.section].items
            guard indexPath.item >= 0 && indexPath.item < secItems.count else { return nil }
            return secItems[indexPath.item]
        }

        func indexPath(forItemURL url: URL) -> IndexPath? {
            let normalized = url.resolvedFileURL
            for (sIdx, sec) in sections.enumerated() {
                if let iIdx = sec.items.firstIndex(where: { $0.url.resolvedFileURL == normalized }) {
                    return IndexPath(item: iIdx, section: sIdx)
                }
            }
            return nil
        }

        // MARK: DataSource & FlowLayout

        func numberOfSections(in collectionView: NSCollectionView) -> Int {
            sections.count
        }

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
            guard section >= 0 && section < sections.count else { return 0 }
            return sections[section].items.count
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            layout collectionViewLayout: NSCollectionViewLayout,
            referenceSizeForHeaderInSection section: Int
        ) -> NSSize {
            guard groupBy != .none else { return .zero }
            return NSSize(width: collectionView.bounds.width, height: 28)
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
            at indexPath: IndexPath
        ) -> NSView {
            guard kind == NSCollectionView.elementKindSectionHeader,
                  let header = collectionView.makeSupplementaryView(
                    ofKind: kind,
                    withIdentifier: GridSectionHeaderView.reuseID,
                    for: indexPath
                  ) as? GridSectionHeaderView,
                  indexPath.section >= 0 && indexPath.section < sections.count else {
                return NSView()
            }
            let sec = sections[indexPath.section]
            header.configure(title: sec.title, count: sec.items.count)
            return header
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            itemForRepresentedObjectAt indexPath: IndexPath
        ) -> NSCollectionViewItem {
            let itemObj = collectionView.makeItem(withIdentifier: GridCollectionItem.reuseID, for: indexPath)
            guard let gridItem = itemObj as? GridCollectionItem,
                  let file = fileItem(at: indexPath) else {
                return itemObj
            }

            let isCut = cutURLs.contains(file.url.standardizedFileURL)
            let isSelected = pane.selectedURLs.contains(file.url)
            let dim = CGFloat(min(max(iconSize, 44), 160))

            gridItem.itemURL = file.url
            gridItem.tileView.setIconDimension(dim)
            gridItem.tileView.nameField.stringValue = file.name
            gridItem.tileView.nameField.delegate = self
            gridItem.tileView.checkbox.target = self
            gridItem.tileView.checkbox.action = #selector(handleCheckboxToggle(_:))
            gridItem.tileView.alphaValue = isCut ? 0.42 : (file.isHidden ? 0.65 : 1.0)
            if pane.searchSubfolders && !pane.filterText.isEmpty {
                gridItem.tileView.toolTip = "\(file.name)\n位置：\(file.relativeParentPath(from: pane.currentURL))"
            } else {
                gridItem.tileView.toolTip = nil
            }

            // Show cached real thumbnail immediately if available, else icon + async QLThumbnailGenerator
            if let cachedThumb = ThumbnailService.shared.cachedThumbnail(for: file, size: dim) {
                gridItem.tileView.setImage(cachedThumb, isThumbnail: true)
            } else {
                gridItem.tileView.setImage(FileSystemService.shared.icon(for: file.url, size: dim), isThumbnail: false)
                if !file.isNavigableFolder {
                    let expectedURL = file.url
                    ThumbnailService.shared.loadThumbnail(for: file, size: dim) { [weak gridItem] thumb in
                        guard let gridItem, gridItem.itemURL == expectedURL, let thumb else { return }
                        gridItem.tileView.setImage(thumb, isThumbnail: true)
                    }
                }
            }

            gridItem.tileView.configureVisualState(
                selected: isSelected,
                focused: shouldShowFocusRing(for: file),
                dropTarget: dropTargetIndexPath == indexPath,
                showCheckbox: showCheckboxes
            )
            return gridItem
        }

        // MARK: Selection Engine Integration

        @objc private func handleCheckboxToggle(_ sender: NSButton) {
            guard let collectionView else { return }
            let point = collectionView.convert(sender.bounds.origin, from: sender)
            guard let ip = collectionView.indexPathForItem(at: point) else { return }
            onActivate()
            collectionView.window?.makeFirstResponder(collectionView)
            handleItemClick(at: ip, mode: .toggle, in: collectionView)
        }

        func handleItemClick(at indexPath: IndexPath, mode: SelectionClickMode, in collectionView: NSCollectionView) {
            guard let file = fileItem(at: indexPath) else { return }
            pane.handleItemClick(file.url, mode: mode)
            applyPaneSelection(to: collectionView)
        }

        func clearSelection(in collectionView: NSCollectionView) {
            pane.clearSelection()
            applyPaneSelection(to: collectionView)
        }

        func selectAll(in collectionView: NSCollectionView) {
            pane.selectAll()
            applyPaneSelection(to: collectionView)
        }

        func invertSelection(in collectionView: NSCollectionView) {
            pane.invertSelection()
            applyPaneSelection(to: collectionView)
        }

        func applyMarqueeIndexPaths(
            _ hitIndexPaths: [IndexPath],
            baseSelection: Set<URL>,
            mode: MarqueeSelectionMode,
            in collectionView: NSCollectionView
        ) {
            var urls = Set<URL>()
            for ip in hitIndexPaths {
                if let file = fileItem(at: ip) {
                    urls.insert(file.url)
                }
            }
            pane.applyMarqueeSelection(intersecting: urls, baseSelection: baseSelection, mode: mode)
            applyPaneSelection(to: collectionView)
        }

        func moveSelection(delta: Int, extending: Bool, in collectionView: NSCollectionView) {
            if let nextIdx = pane.moveSelection(delta: delta, extending: extending),
               nextIdx >= 0 && nextIdx < items.count {
                applyPaneSelection(to: collectionView)
                if let ip = indexPath(forItemURL: items[nextIdx].url) {
                    collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
                }
            }
        }

        func moveSelectionToBoundary(isEnd: Bool, extending: Bool, in collectionView: NSCollectionView) {
            if let nextIdx = pane.moveSelectionToBoundary(isEnd: isEnd, extending: extending),
               nextIdx >= 0 && nextIdx < items.count {
                applyPaneSelection(to: collectionView)
                if let ip = indexPath(forItemURL: items[nextIdx].url) {
                    collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
                }
            }
        }

        func moveFocusOnly(delta: Int, in collectionView: NSCollectionView) {
            if let nextIdx = pane.moveFocusOnly(delta: delta),
               nextIdx >= 0 && nextIdx < items.count {
                focusedURL = pane.focusedURL
                refreshVisibleItemVisuals(in: collectionView)
                if let ip = indexPath(forItemURL: items[nextIdx].url) {
                    collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
                }
            }
        }

        func toggleFocusedSelection(in collectionView: NSCollectionView) {
            pane.toggleFocusedSelection()
            applyPaneSelection(to: collectionView)
        }

        func selectFirstMatching(prefix: String, in collectionView: NSCollectionView) -> Bool {
            if let match = items.first(where: { $0.name.lowercased().hasPrefix(prefix) }),
               let ip = indexPath(forItemURL: match.url) {
                handleItemClick(at: ip, mode: .replace, in: collectionView)
                collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
                return true
            }
            return false
        }

        func syncAnchorAfterNativeClick(clickedIndexPath: IndexPath, in collectionView: NSCollectionView) {
            guard let file = fileItem(at: clickedIndexPath) else { return }
            if collectionView.selectionIndexPaths == [clickedIndexPath] {
                pane.selectionAnchorURL = file.url
                pane.focusedURL = file.url
                focusedURL = file.url
            }
            refreshVisibleItemVisuals(in: collectionView)
        }

        private func applyPaneSelection(to collectionView: NSCollectionView) {
            focusedURL = pane.focusedURL
            isSyncingSelection = true
            applySelection(pane.selectedURLs, to: collectionView)
            isSyncingSelection = false
            refreshVisibleItemVisuals(in: collectionView)
        }

        private func shouldShowFocusRing(for file: FileItem) -> Bool {
            guard let focused = pane.focusedURL else { return false }
            return file.url == focused && !pane.selectedURLs.contains(file.url)
        }

        func refreshVisibleItemVisuals(in collectionView: NSCollectionView) {
            for ip in collectionView.indexPathsForVisibleItems() {
                guard let file = fileItem(at: ip),
                      let gridItem = collectionView.item(at: ip) as? GridCollectionItem else { continue }
                let isSelected = pane.selectedURLs.contains(file.url)
                gridItem.tileView.configureVisualState(
                    selected: isSelected,
                    focused: shouldShowFocusRing(for: file),
                    dropTarget: dropTargetIndexPath == ip,
                    showCheckbox: showCheckboxes
                )
            }
        }

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            guard !isSyncingSelection else { return }
            syncSelectionToPane(collectionView)
            refreshVisibleItemVisuals(in: collectionView)
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            guard !isSyncingSelection else { return }
            syncSelectionToPane(collectionView)
            refreshVisibleItemVisuals(in: collectionView)
        }

        func syncSelectionToPane(_ collectionView: NSCollectionView) {
            let urls = selectedURLs(in: collectionView)
            pane.selectedURLs = urls
            if urls.count == 1, let only = urls.first {
                pane.selectionAnchorURL = only
                pane.focusedURL = only
            }
            QuickLookService.shared.updateSelectionIfVisible(urls: Array(urls))
        }

        func selectedURLs(in collectionView: NSCollectionView) -> Set<URL> {
            var urls = Set<URL>()
            for ip in collectionView.selectionIndexPaths {
                if let file = fileItem(at: ip) {
                    urls.insert(file.url)
                }
            }
            return urls
        }

        func applySelection(_ urls: Set<URL>, to collectionView: NSCollectionView) {
            var ips = Set<IndexPath>()
            for (sIdx, sec) in sections.enumerated() {
                for (iIdx, item) in sec.items.enumerated() where urls.contains(item.url) {
                    ips.insert(IndexPath(item: iIdx, section: sIdx))
                }
            }
            collectionView.selectionIndexPaths = ips
        }

        // MARK: Open & Activate

        func activateItem(at indexPath: IndexPath) {
            guard let file = fileItem(at: indexPath) else { return }
            pane.activateItem(file)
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

        func beginInlineRename(for url: URL, retryCount: Int = 0) {
            guard let collectionView,
                  let ip = indexPath(forItemURL: url),
                  let item = fileItem(at: ip) else {
                return
            }

            collectionView.layoutSubtreeIfNeeded()
            collectionView.scrollToItems(at: [ip], scrollPosition: .nearestHorizontalEdge)
            handleItemClick(at: ip, mode: .replace, in: collectionView)
            collectionView.layoutSubtreeIfNeeded()

            guard let gridItem = collectionView.item(at: ip) as? GridCollectionItem else {
                if retryCount < 2 {
                    DispatchQueue.main.async { [weak self] in
                        self?.beginInlineRename(for: url, retryCount: retryCount + 1)
                    }
                }
                return
            }

            let textField = gridItem.tileView.nameField
            renamingURL = item.url.resolvedFileURL
            textField.isEditable = true
            textField.isSelectable = true
            textField.drawsBackground = true
            textField.backgroundColor = .textBackgroundColor
            textField.isBezeled = true
            textField.bezelStyle = .roundedBezel
            gridItem.tileView.updateAppearance()

            collectionView.window?.makeKey()
            collectionView.window?.makeFirstResponder(textField)

            if let editor = (textField.currentEditor() as? NSTextView)
                ?? (collectionView.window?.fieldEditor(true, for: textField) as? NSTextView) {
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
                if let collectionView {
                    refreshVisibleItemVisuals(in: collectionView)
                    collectionView.window?.makeFirstResponder(collectionView)
                }
                flushDeferredReloadIfNeeded()
                return
            }

            workspace.renameItem(at: targetURL, to: newName, in: pane)
            if let collectionView {
                refreshVisibleItemVisuals(in: collectionView)
                collectionView.window?.makeFirstResponder(collectionView)
            }
            flushDeferredReloadIfNeeded()
        }

        private func flushDeferredReloadIfNeeded() {
            guard needsDeferredReload, let collectionView else { return }
            needsDeferredReload = false
            items = pane.displayedItems
            rebuildSections()
            isSyncingSelection = true
            collectionView.reloadData()
            applySelection(pane.selectedURLs, to: collectionView)
            isSyncingSelection = false
            refreshVisibleItemVisuals(in: collectionView)
        }

        // MARK: Drag & Drop

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
            !indexPaths.isEmpty
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            pasteboardWriterForItemAt indexPath: IndexPath
        ) -> (any NSPasteboardWriting)? {
            guard let file = fileItem(at: indexPath) else { return nil }
            return file.url.resolvedFileURL as NSURL
        }

        private func resolvedDropTarget(
            in collectionView: NSCollectionView,
            draggingInfo: any NSDraggingInfo,
            proposedIndexPath: IndexPath?,
            dropOperation: NSCollectionView.DropOperation,
            draggedURLs: [URL]
        ) -> (indexPath: IndexPath?, directory: URL) {
            let loc = collectionView.convert(draggingInfo.draggingLocation, from: nil)
            let hoveredIP = collectionView.indexPathForItem(at: loc)
            let candidateIP = hoveredIP ?? (dropOperation == .on ? proposedIndexPath : nil)

            if let ip = candidateIP,
               let targetFile = fileItem(at: ip),
               targetFile.isNavigableFolder {
                let targetURL = targetFile.url.resolvedFileURL
                let isSelfOrDescendant = draggedURLs.contains { src in
                    targetURL == src || targetURL.path.hasPrefix(src.path + "/")
                }
                if !isSelfOrDescendant {
                    return (ip, targetURL)
                }
            }
            return (nil, pane.currentURL.resolvedFileURL)
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            validateDrop draggingInfo: any NSDraggingInfo,
            proposedIndexPath proposedDropIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
            dropOperation proposedDropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
        ) -> NSDragOperation {
            let urls = draggingInfo.draggingPasteboard.readResolvedFileURLs()
            guard !urls.isEmpty else {
                setDropTarget(nil, in: collectionView)
                return []
            }

            let proposed = proposedDropIndexPath.pointee as IndexPath
            let target = resolvedDropTarget(
                in: collectionView,
                draggingInfo: draggingInfo,
                proposedIndexPath: proposed,
                dropOperation: proposedDropOperation.pointee,
                draggedURLs: urls
            )

            if let folderIP = target.indexPath {
                proposedDropIndexPath.pointee = folderIP as NSIndexPath
                proposedDropOperation.pointee = .on
                setDropTarget(folderIP, in: collectionView)
            } else {
                setDropTarget(nil, in: collectionView)
            }

            let targetDir = target.directory
            for url in urls {
                if url == targetDir || targetDir.path.hasPrefix(url.path + "/") {
                    setDropTarget(nil, in: collectionView)
                    return []
                }
            }

            let optionHeld = NSEvent.modifierFlags.contains(.option)
            let isCrossVolume = urls.first.map { !FileSystemService.shared.sameVolume($0, targetDir) } ?? false
            let isCopy = optionHeld || isCrossVolume

            if !isCopy && urls.allSatisfy({ $0.deletingLastPathComponent().resolvedFileURL == targetDir }) {
                setDropTarget(nil, in: collectionView)
                return []
            }

            return isCopy ? .copy : .move
        }

        func collectionView(
            _ collectionView: NSCollectionView,
            acceptDrop draggingInfo: any NSDraggingInfo,
            indexPath: IndexPath,
            dropOperation: NSCollectionView.DropOperation
        ) -> Bool {
            let savedTargetIP = dropTargetIndexPath
            defer { setDropTarget(nil, in: collectionView) }

            let urls = draggingInfo.draggingPasteboard.readResolvedFileURLs()
            guard !urls.isEmpty else { return false }

            let target = resolvedDropTarget(
                in: collectionView,
                draggingInfo: draggingInfo,
                proposedIndexPath: savedTargetIP ?? indexPath,
                dropOperation: savedTargetIP != nil ? .on : dropOperation,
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

        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) {
            setDropTarget(nil, in: collectionView)
        }

        private func setDropTarget(_ indexPath: IndexPath?, in collectionView: NSCollectionView) {
            guard dropTargetIndexPath != indexPath else { return }
            dropTargetIndexPath = indexPath
            refreshVisibleItemVisuals(in: collectionView)
        }

        // MARK: Context Menus

        func buildItemContextMenu(clickedIndexPath: IndexPath) -> NSMenu {
            let menu = NSMenu()
            let selected = pane.selectedItems
            let primary = fileItem(at: clickedIndexPath) ?? selected.first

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

            let sizeItem = NSMenuItem(title: "图标大小", action: nil, keyEquivalent: "")
            let sizeMenu = NSMenu()
            for preset in GridSizePreset.allCases {
                let p = NSMenuItem(title: preset.displayName, action: #selector(ctxSetGridPreset(_:)), keyEquivalent: "")
                p.target = self
                p.representedObject = preset.rawValue
                p.state = abs(workspace.settings.gridIconSize - preset.iconSize) < 10 ? .on : .off
                sizeMenu.addItem(p)
            }
            sizeItem.submenu = sizeMenu
            menu.addItem(sizeItem)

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
            if let collectionView { selectAll(in: collectionView) } else { pane.selectAll() }
        }
        @objc private func ctxInvertSelection() {
            if let collectionView { invertSelection(in: collectionView) } else { pane.invertSelection() }
        }
        @objc private func ctxSetGroupBy(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let field = GroupByField(rawValue: raw) else { return }
            workspace.settings.groupBy = field
        }
        @objc private func ctxSetGridPreset(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let preset = GridSizePreset(rawValue: raw) else { return }
            workspace.settings.gridIconSize = preset.iconSize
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
