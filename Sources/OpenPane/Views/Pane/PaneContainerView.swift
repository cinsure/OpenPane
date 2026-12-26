import SwiftUI

struct PaneContainerView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var clipboard: ClipboardService
    let isActive: Bool
    let showActiveHighlight: Bool
    let onActivate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TabBarView(
                pane: pane,
                workspace: workspace,
                isActivePane: isActive && showActiveHighlight,
                onActivate: onActivate
            )

            Divider()

            AddressBarView(
                pane: pane,
                workspace: workspace,
                isActivePane: isActive,
                onActivate: onActivate
            )

            Divider()

            ZStack {
                if let error = pane.errorMessage {
                    VStack(spacing: 10) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 32))
                            .foregroundStyle(.secondary)
                        Text("无法读取此目录")
                            .font(.system(size: 14, weight: .semibold))
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        Button("返回上一级") {
                            pane.goUp()
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                } else if pane.displayedItems.isEmpty && !pane.isLoading {
                    VStack(spacing: 8) {
                        Image(systemName: pane.filterText.isEmpty ? "folder" : "magnifyingglass")
                            .font(.system(size: 30))
                            .foregroundStyle(.tertiary)
                        Text(pane.filterText.isEmpty ? "此文件夹为空" : "没有匹配「\(pane.filterText)」的项目")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onActivate)
                    .contextMenu {
                        Button("新建文件夹") { workspace.createNewFolder(in: pane) }
                        Menu("新建文件") {
                            ForEach(NewFileTemplate.allCases) { tmpl in
                                Button(tmpl.displayName) {
                                    workspace.createNewFile(template: tmpl, in: pane)
                                }
                            }
                        }
                        Divider()
                        Button("粘贴到此处") { workspace.paste(pane: pane) }
                            .disabled(!clipboard.hasPasteableItems)
                        Divider()
                        let currentInTree = settings.isFolderTreeRoot(pane.currentURL)
                        Button(currentInTree ? "从目录树移除当前目录" : "添加当前目录到目录树") {
                            let dir = pane.currentURL.standardizedFileURL
                            let name = dir.path == "/" ? "Macintosh HD (/)" : dir.lastPathComponent
                            if currentInTree {
                                settings.removeFolderTreeRoot(dir)
                                workspace.showToast("已从目录树移除「\(name)」", icon: "folder.badge.minus")
                            } else if settings.addFolderTreeRoot(dir) {
                                workspace.showToast("已将「\(name)」添加到目录树", icon: "folder.badge.plus")
                            }
                        }
                        Button("在终端中打开") {
                            SystemActions.openInTerminal(directory: pane.currentURL)
                        }
                    }
                } else {
                    if settings.viewMode == .list {
                        NativeFileTableView(
                            pane: pane,
                            workspace: workspace,
                            cutURLs: clipboard.cutURLs,
                            showCheckboxes: settings.showSelectionCheckboxes,
                            groupBy: settings.groupBy,
                            visibleColumns: settings.visibleTableColumns,
                            isRecursiveSearchActive: pane.searchSubfolders && !pane.filterText.isEmpty,
                            onActivate: onActivate
                        )
                    } else {
                        FileGridView(
                            pane: pane,
                            workspace: workspace,
                            cutURLs: clipboard.cutURLs,
                            showCheckboxes: settings.showSelectionCheckboxes,
                            groupBy: settings.groupBy,
                            iconSize: settings.gridIconSize,
                            onActivate: onActivate
                        )
                    }
                }

                if pane.isLoading && pane.displayedItems.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Divider()

            paneFooter
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: showActiveHighlight ? 9 : 0, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: showActiveHighlight ? 9 : 0, style: .continuous)
                .strokeBorder(
                    showActiveHighlight
                        ? (isActive ? Color.accentColor.opacity(0.65) : Color(nsColor: .separatorColor))
                        : Color.clear,
                    lineWidth: isActive && showActiveHighlight ? 1.5 : 0.75
                )
        )
    }

    private var paneFooter: some View {
        HStack(spacing: 10) {
            Text("\(pane.displayedItems.count) 项")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            if !pane.selectedURLs.isEmpty {
                Text("已选 \(pane.selectedURLs.count) 项")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)

                if pane.selectedTotalSize > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: pane.selectedTotalSize, countStyle: .file))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if pane.isLoading {
                ProgressView()
                    .controlSize(.mini)
            }

            if settings.viewMode == .grid {
                HStack(spacing: 4) {
                    Image(systemName: "photo")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                    Slider(value: $settings.gridIconSize, in: 44...160, step: 4)
                        .controlSize(.mini)
                        .frame(width: 72)
                        .help("调整图标/缩略图大小（也可按住 ⌘/⌃ + 滚轮缩放）")
                    Image(systemName: "photo")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            if !clipboard.cutURLs.isEmpty && isActive {
                HStack(spacing: 4) {
                    Image(systemName: "scissors")
                        .font(.system(size: 10))
                    Text("已剪切 \(clipboard.cutURLs.count) 项")
                        .font(.system(size: 10.5))
                    Button {
                        clipboard.clearCutIfNeeded()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }
}
