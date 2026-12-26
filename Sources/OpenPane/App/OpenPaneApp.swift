import SwiftUI

@main
struct OpenPaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var workspace = WorkspaceStore()

    var body: some Scene {
        WindowGroup("OpenPane") {
            MainWorkspaceView(
                workspace: workspace,
                settings: workspace.settings,
                clipboard: workspace.clipboard
            )
            .navigationTitle(workspace.activePane.activeTab.title)
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1220, height: 760)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 OpenPane") {
                    AboutInfo.show()
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("新建标签页") {
                    workspace.activePane.openNewTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("关闭标签页") {
                    if HelpWindowController.shared.isKeyWindow {
                        NSApp.keyWindow?.performClose(nil)
                    } else if workspace.activePane.tabs.count > 1 {
                        workspace.activePane.closeTab(at: workspace.activePane.activeTabIndex)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)

                Button("重新打开关闭的标签页") {
                    if !workspace.activePane.reopenClosedTab() {
                        workspace.showToast("没有可恢复的标签页", icon: "clock.arrow.circlepath")
                    }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])

                Divider()

                Button("新建文件夹") {
                    workspace.createNewFolder()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Menu("新建文件") {
                    ForEach(NewFileTemplate.allCases) { tmpl in
                        Button(tmpl.displayName) {
                            workspace.createNewFile(template: tmpl)
                        }
                    }
                }
            }

            CommandGroup(replacing: .undoRedo) {
                Button("撤销") {
                    if isTextInputFocused() {
                        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                    } else {
                        workspace.undoLastOperation()
                    }
                }
                .keyboardShortcut("z", modifiers: .command)

                Button("重做") {
                    if isTextInputFocused() {
                        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
                    } else {
                        workspace.redoLastOperation()
                    }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .pasteboard) {
                Button("剪切") {
                    if isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                    } else {
                        workspace.cutSelected()
                    }
                }
                .keyboardShortcut("x", modifiers: .command)

                Button("复制") {
                    if isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                    } else {
                        workspace.copySelected()
                    }
                }
                .keyboardShortcut("c", modifiers: .command)

                Button("粘贴") {
                    if isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                    } else {
                        workspace.paste()
                    }
                }
                .keyboardShortcut("v", modifiers: .command)

                Button("全选") {
                    if isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                    } else {
                        workspace.activePane.selectAll()
                    }
                }
                .keyboardShortcut("a", modifiers: .command)

                Button("取消全选") {
                    if !isTextInputFocused() {
                        workspace.activePane.clearSelection()
                    }
                }
                .keyboardShortcut("a", modifiers: [.command, .option])

                Button("反向选择") {
                    if !isTextInputFocused() {
                        workspace.activePane.invertSelection()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            }

            CommandMenu("文件操作") {
                Button("创建副本") {
                    workspace.duplicateSelected()
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("重命名") {
                    workspace.triggerRenameSelected()
                }

                Button("批量重命名…") {
                    workspace.openBatchRename()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("压缩为 ZIP") {
                    workspace.compressSelectedToZip()
                }

                Button("加入文件暂存架") {
                    workspace.addToStash(workspace.activePane.selectedItems.map(\.url))
                }

                Button("移到废纸篓") {
                    workspace.trashSelected()
                }
                .keyboardShortcut(.delete, modifiers: .command)

                Button("永久删除…") {
                    workspace.requestPermanentDeleteSelected()
                }
                .keyboardShortcut(.delete, modifiers: [.command, .option])

                Divider()

                Button("快速查看") {
                    workspace.triggerQuickLook()
                }

                Button("显示简介") {
                    workspace.openInfoForSelected()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("在终端中打开") {
                    SystemActions.openInTerminal(directory: workspace.activePane.currentURL)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("复制完整路径") {
                    let urls = workspace.activePane.selectedItems.isEmpty
                        ? [workspace.activePane.currentURL]
                        : workspace.activePane.selectedItems.map(\.url)
                    SystemActions.copyPaths(urls)
                    workspace.showToast("已复制路径", icon: "doc.on.clipboard")
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
            }

            CommandMenu("前往") {
                Button("后退") {
                    workspace.activePane.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)

                Button("前进") {
                    workspace.activePane.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)

                Button("上一级目录") {
                    workspace.activePane.goUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)

                Divider()

                Button("编辑地址栏") {
                    workspace.activePane.isEditingAddressBar = true
                }
                .keyboardShortcut("l", modifiers: .command)

                Button("当前目录过滤") {
                    workspace.activePane.focusFilterTrigger += 1
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("刷新当前窗格") {
                    workspace.activePane.reload()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("在目录树中定位当前目录") {
                    workspace.settings.showSidebar = true
                    workspace.revealCurrentDirectoryInTree()
                }
            }

            CommandMenu("视图与布局") {
                Button("显示/隐藏侧边栏") {
                    workspace.settings.showSidebar.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])

                Button("显示/隐藏右侧预览面板") {
                    workspace.settings.showPreviewPane.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Button("显示/隐藏文件暂存架") {
                    workspace.settings.showStashShelf.toggle()
                }
                .keyboardShortcut("b", modifiers: [.command, .option])

                Button("保存当前布局为工作区…") {
                    workspace.showSaveWorkspacePrompt = true
                }

                Button("显示/隐藏隐藏文件") {
                    workspace.settings.showHiddenFiles.toggle()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button("显示/隐藏项目复选框") {
                    workspace.settings.showSelectionCheckboxes.toggle()
                }

                Menu("分组依据") {
                    ForEach(GroupByField.allCases) { field in
                        Button(field.displayName) {
                            workspace.settings.groupBy = field
                        }
                    }
                }

                Menu("图标大小") {
                    ForEach(GridSizePreset.allCases) { preset in
                        Button(preset.displayName) {
                            workspace.settings.gridIconSize = preset.iconSize
                        }
                    }
                }

                Divider()

                Button("单窗格") { workspace.setLayout(.single) }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("左右双栏") { workspace.setLayout(.dualHorizontal) }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("上下双栏") { workspace.setLayout(.dualVertical) }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                Button("三窗格") { workspace.setLayout(.triple) }
                    .keyboardShortcut("4", modifiers: [.command, .option])
                Button("四宫格") { workspace.setLayout(.quad) }
                    .keyboardShortcut("5", modifiers: [.command, .option])

                Divider()

                Button("切换活动窗格") {
                    workspace.cycleActivePane()
                }
                .keyboardShortcut(.tab, modifiers: .control)
            }

            CommandGroup(replacing: .help) {
                Button("OpenPane 使用帮助") {
                    HelpWindowController.shared.show()
                }
                .keyboardShortcut("?", modifiers: .command)

                Button("快捷键一览") {
                    HelpWindowController.shared.show(topicID: HelpTopic.shortcutsID)
                }

                Button("自定义目录树指南") {
                    HelpWindowController.shared.show(topicID: HelpTopic.sidebarTreeID)
                }

                Divider()

                Button("关于 OpenPane") {
                    AboutInfo.show()
                }
            }
        }
    }

    @MainActor
    private func isTextInputFocused() -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField
    }
}
