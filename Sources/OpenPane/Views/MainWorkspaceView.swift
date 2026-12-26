import SwiftUI

struct MainWorkspaceView: View {
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardService

    @State private var newWorkspaceName: String = ""
    @State private var mouseNavMonitor: Any?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if settings.showSidebar {
                        SidebarView(
                            workspace: workspace,
                            activePane: workspace.activePane,
                            settings: settings
                        )
                        Divider()
                    }

                    multiPaneArea
                        .padding(settings.layoutMode == .single ? 0 : 8)
                        .background(Color(nsColor: .windowBackgroundColor))

                    if settings.showPreviewPane {
                        Divider()
                        PreviewInspectorView(
                            pane: workspace.activePane,
                            workspace: workspace
                        )
                    }
                }

                if settings.showStashShelf {
                    Divider()
                    StashShelfView(workspace: workspace)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            TransferProgressOverlay(
                snapshot: workspace.activeTransfer,
                onTogglePause: { workspace.toggleActiveTransferPause() },
                onCancel: { workspace.cancelActiveTransfer() }
            )

            ToastOverlay(message: workspace.toast)
        }
        .frame(minWidth: 920, minHeight: 580)
        .onAppear {
            installMouseSideButtonMonitor()
        }
        .onDisappear {
            if let monitor = mouseNavMonitor {
                NSEvent.removeMonitor(monitor)
                mouseNavMonitor = nil
            }
        }
        .onChange(of: workspace.activePane.currentURL) { _, newURL in
            if settings.autoRevealInTree {
                workspace.revealCurrentDirectoryInTree(url: newURL)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        settings.showSidebar.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help("显示/隐藏侧边栏 (⌥⌘S)")

                // Saved Workspaces Menu
                Menu {
                    Button {
                        newWorkspaceName = ""
                        workspace.showSaveWorkspacePrompt = true
                    } label: {
                        Label("保存当前布局为工作区…", systemImage: "plus.square.on.square")
                    }

                    if !settings.workspacePresets.isEmpty {
                        Divider()
                        ForEach(settings.workspacePresets) { preset in
                            Button {
                                workspace.applyWorkspacePreset(preset)
                            } label: {
                                Text("\(preset.name)（\(preset.layoutMode.displayName)）")
                            }
                        }
                        Divider()
                        Menu("管理工作区") {
                            ForEach(settings.workspacePresets) { preset in
                                Button("删除「\(preset.name)」", role: .destructive) {
                                    workspace.deleteWorkspacePreset(preset)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "square.stack.3d.up")
                }
                .help("工作区快照（保存与一键切换多窗格布局）")
            }

            ToolbarItemGroup(placement: .principal) {
                // Multi-pane layout switcher
                HStack(spacing: 2) {
                    ForEach(PaneLayoutMode.allCases) { mode in
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                workspace.setLayout(mode)
                            }
                        } label: {
                            Image(systemName: mode.symbolName)
                                .font(.system(size: 12.5, weight: settings.layoutMode == mode ? .semibold : .regular))
                                .foregroundStyle(settings.layoutMode == mode ? Color.accentColor : Color.secondary)
                                .frame(width: 28, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(settings.layoutMode == mode ? Color.accentColor.opacity(0.15) : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(mode.displayName)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }

            ToolbarItemGroup(placement: .primaryAction) {
                // List / Grid view mode toggle
                Picker("视图模式", selection: $settings.viewMode) {
                    ForEach(FileViewMode.allCases) { mode in
                        Image(systemName: mode.symbolName)
                            .tag(mode)
                            .help(mode.displayName)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 72)

                // Sort menu
                Menu {
                    ForEach(SortField.allCases) { field in
                        Button {
                            if settings.sortField == field {
                                settings.sortAscending.toggle()
                            } else {
                                settings.sortField = field
                                settings.sortAscending = true
                            }
                        } label: {
                            HStack {
                                Text(field.displayName)
                                if settings.sortField == field {
                                    Image(systemName: settings.sortAscending ? "chevron.up" : "chevron.down")
                                }
                            }
                        }
                    }
                    Divider()
                    Menu("分组依据") {
                        ForEach(GroupByField.allCases) { field in
                            Button {
                                settings.groupBy = field
                            } label: {
                                HStack {
                                    Text(field.displayName)
                                    if settings.groupBy == field {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }

                    Menu("图标大小") {
                        ForEach(GridSizePreset.allCases) { preset in
                            Button {
                                settings.gridIconSize = preset.iconSize
                            } label: {
                                HStack {
                                    Text(preset.displayName)
                                    if abs(settings.gridIconSize - preset.iconSize) < 10 {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }

                    Menu("自定义显示列") {
                        ForEach(FileTableColumn.allCases) { col in
                            Toggle(col.displayName, isOn: Binding(
                                get: { settings.isColumnVisible(col) },
                                set: { _ in settings.toggleColumn(col) }
                            ))
                        }
                        Divider()
                        Button("恢复默认列") {
                            settings.resetTableColumns()
                        }
                    }

                    Divider()
                    Toggle("文件夹始终置顶", isOn: $settings.foldersOnTop)
                    Toggle("显示隐藏文件 (⇧⌘.)", isOn: $settings.showHiddenFiles)
                    Toggle("显示项目复选框", isOn: $settings.showSelectionCheckboxes)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .help("排序与显示选项")

                // New Folder / File menu
                Menu {
                    Button("新建文件夹 (⇧⌘N)") {
                        workspace.createNewFolder()
                    }
                    Divider()
                    ForEach(NewFileTemplate.allCases) { tmpl in
                        Button("新建 \(tmpl.displayName)") {
                            workspace.createNewFile(template: tmpl)
                        }
                    }
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .help("新建文件夹或文件")

                // Open active folder in Terminal
                Button {
                    SystemActions.openInTerminal(directory: workspace.activePane.currentURL)
                } label: {
                    Image(systemName: "terminal")
                }
                .help("在终端中打开当前目录 (⇧⌘K)")

                // File Stash Shelf toggle
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        settings.showStashShelf.toggle()
                    }
                } label: {
                    Image(systemName: workspace.stashURLs.isEmpty ? "tray" : "tray.full.fill")
                        .foregroundStyle(settings.showStashShelf || !workspace.stashURLs.isEmpty ? Color.accentColor : Color.primary)
                }
                .help("显示/隐藏文件暂存架 (⌥⌘B)")

                // Right Preview Inspector toggle
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        settings.showPreviewPane.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .foregroundStyle(settings.showPreviewPane ? Color.accentColor : Color.primary)
                }
                .help("显示/隐藏右侧预览面板 (⌥⌘P)")
            }
        }
        .sheet(isPresented: Binding(
            get: { workspace.inspectorItems != nil },
            set: { if !$0 { workspace.inspectorItems = nil } }
        )) {
            if let items = workspace.inspectorItems {
                QuickInfoSheet(
                    items: items,
                    onAttributesUpdated: {
                        workspace.reloadAllPanes()
                    },
                    onDismiss: {
                        workspace.inspectorItems = nil
                    }
                )
            }
        }
        .sheet(item: $workspace.activeConflict) { conflict in
            FileConflictSheet(conflict: conflict) { resolution in
                workspace.resolveActiveConflict(resolution)
            }
        }
        .alert("确认永久删除？", isPresented: Binding(
            get: { workspace.pendingPermanentDelete != nil },
            set: { if !$0 { workspace.pendingPermanentDelete = nil } }
        )) {
            Button("永久删除", role: .destructive) {
                workspace.confirmPermanentDelete()
            }
            Button("取消", role: .cancel) {
                workspace.pendingPermanentDelete = nil
            }
        } message: {
            if let req = workspace.pendingPermanentDelete {
                let sampleNames = req.urls.prefix(3).map(\.lastPathComponent).joined(separator: "、")
                let suffix = req.urls.count > 3 ? " 等 \(req.urls.count) 个项目" : ""
                Text("将直接从磁盘永久删除「\(sampleNames)\(suffix)」，此操作无法撤销且不会进入废纸篓。")
            }
        }
        .sheet(isPresented: Binding(
            get: { workspace.batchRenameItems != nil },
            set: { if !$0 { workspace.batchRenameItems = nil } }
        )) {
            if let items = workspace.batchRenameItems {
                BatchRenameSheet(
                    items: items,
                    onApply: { rows in
                        workspace.applyBatchRename(rows: rows)
                    },
                    onCancel: {
                        workspace.batchRenameItems = nil
                    }
                )
            }
        }
        .sheet(isPresented: Binding(
            get: { workspace.archiveBrowserURL != nil },
            set: { if !$0 { workspace.archiveBrowserURL = nil } }
        )) {
            if let url = workspace.archiveBrowserURL {
                ArchiveBrowserSheet(
                    archiveURL: url,
                    onExtractHere: {
                        workspace.extractArchive(url, createSubfolder: false)
                    },
                    onExtractSubfolder: {
                        workspace.extractArchive(url, createSubfolder: true)
                    },
                    onDismiss: {
                        workspace.archiveBrowserURL = nil
                    }
                )
            }
        }
        .alert("保存当前工作区", isPresented: $workspace.showSaveWorkspacePrompt) {
            TextField("例如：日常开发、素材整理", text: $newWorkspaceName)
            Button("保存") {
                workspace.saveCurrentWorkspace(named: newWorkspaceName)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将保存当前分屏布局以及每个窗格中打开的标签页路径。")
        }
    }

    @ViewBuilder
    private var multiPaneArea: some View {
        switch settings.layoutMode {
        case .single:
            paneView(index: 0, showBorder: false)

        case .dualHorizontal:
            ResizableSplitView(axis: .horizontal) {
                paneView(index: 0, showBorder: true)
            } second: {
                paneView(index: 1, showBorder: true)
            }

        case .dualVertical:
            ResizableSplitView(axis: .vertical) {
                paneView(index: 0, showBorder: true)
            } second: {
                paneView(index: 1, showBorder: true)
            }

        case .triple:
            ResizableSplitView(axis: .horizontal, initialFraction: 0.48) {
                paneView(index: 0, showBorder: true)
            } second: {
                ResizableSplitView(axis: .vertical) {
                    paneView(index: 1, showBorder: true)
                } second: {
                    paneView(index: 2, showBorder: true)
                }
            }

        case .quad:
            ResizableSplitView(axis: .vertical) {
                ResizableSplitView(axis: .horizontal) {
                    paneView(index: 0, showBorder: true)
                } second: {
                    paneView(index: 1, showBorder: true)
                }
            } second: {
                ResizableSplitView(axis: .horizontal) {
                    paneView(index: 2, showBorder: true)
                } second: {
                    paneView(index: 3, showBorder: true)
                }
            }
        }
    }

    private func paneView(index: Int, showBorder: Bool) -> some View {
        PaneContainerView(
            pane: workspace.panes[index],
            workspace: workspace,
            settings: settings,
            clipboard: clipboard,
            isActive: workspace.activePaneIndex == index,
            showActiveHighlight: showBorder,
            onActivate: {
                workspace.setActivePane(index)
            }
        )
    }

    private func installMouseSideButtonMonitor() {
        guard mouseNavMonitor == nil else { return }
        mouseNavMonitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak workspace] event in
            guard let workspace else { return event }
            if event.buttonNumber == 3 {
                Task { @MainActor in
                    workspace.activePane.goBack()
                }
                return nil
            } else if event.buttonNumber == 4 {
                Task { @MainActor in
                    workspace.activePane.goForward()
                }
                return nil
            }
            return event
        }
    }
}
