import SwiftUI
import UniformTypeIdentifiers

struct FileGridView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let cutURLs: Set<URL>
    let onActivate: () -> Void

    @State private var renameTarget: FileItem?
    @State private var renameInput: String = ""

    private let columns = [
        GridItem(.adaptive(minimum: 102, maximum: 120), spacing: 10, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(pane.displayedItems) { item in
                    let isSelected = pane.selectedURLs.contains(item.url)
                    let isCut = cutURLs.contains(item.url.standardizedFileURL)

                    GridTileView(item: item, isSelected: isSelected, isCut: isCut)
                        .onTapGesture(count: 2) {
                            onActivate()
                            pane.activateItem(item)
                        }
                        .onTapGesture {
                            onActivate()
                            let flags = NSEvent.modifierFlags
                            if flags.contains(.command) {
                                if pane.selectedURLs.contains(item.url) {
                                    pane.selectedURLs.remove(item.url)
                                } else {
                                    pane.selectedURLs.insert(item.url)
                                }
                            } else {
                                pane.selectedURLs = [item.url]
                            }
                            QuickLookService.shared.updateSelectionIfVisible(urls: Array(pane.selectedURLs))
                        }
                        .onDrag {
                            NSItemProvider(object: item.url as NSURL)
                        }
                        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                            guard item.isNavigableFolder else { return false }
                            loadDroppedURLs(providers) { urls in
                                let copy = NSEvent.modifierFlags.contains(.option)
                                workspace.handleDrop(urls: urls, onto: item.url, copy: copy)
                            }
                            return true
                        }
                        .contextMenu {
                            Button("打开") { pane.activateItem(item) }
                            if item.isNavigableFolder {
                                Button("在新标签页中打开") { pane.openNewTab(at: item.url) }
                            }
                            Button("快速查看 (Space)") {
                                pane.selectedURLs = [item.url]
                                workspace.triggerQuickLook(in: pane)
                            }
                            if ArchiveService.shared.isArchive(item.url) {
                                Divider()
                                Button("免解压浏览压缩包…") {
                                    workspace.openArchiveBrowser(for: item.url)
                                }
                                Button("解压到同名文件夹") {
                                    workspace.extractArchive(item.url, to: pane.currentURL, createSubfolder: true)
                                }
                            }
                            Divider()
                            Button("剪切 (⌘X)") {
                                pane.selectedURLs = [item.url]
                                workspace.cutSelected(in: pane)
                            }
                            Button("复制 (⌘C)") {
                                pane.selectedURLs = [item.url]
                                workspace.copySelected(in: pane)
                            }
                            Button("创建副本 (⌘D)") {
                                pane.selectedURLs = [item.url]
                                workspace.duplicateSelected(in: pane)
                            }
                            Button("加入文件暂存架") {
                                if !pane.selectedURLs.contains(item.url) {
                                    pane.selectedURLs = [item.url]
                                }
                                workspace.addToStash(pane.selectedItems.map(\.url))
                            }
                            Button("压缩为 ZIP") {
                                if !pane.selectedURLs.contains(item.url) {
                                    pane.selectedURLs = [item.url]
                                }
                                workspace.compressSelectedToZip(in: pane)
                            }
                            Divider()
                            Button("重命名") {
                                renameTarget = item
                                renameInput = item.name
                            }
                            Button("批量重命名… (⇧⌘R)") {
                                if !pane.selectedURLs.contains(item.url) {
                                    pane.selectedURLs = [item.url]
                                }
                                workspace.openBatchRename(in: pane)
                            }
                            Button("移到废纸篓", role: .destructive) {
                                pane.selectedURLs = [item.url]
                                workspace.trashSelected(in: pane)
                            }
                            Divider()
                            Button("复制路径") {
                                SystemActions.copyPaths([item.url])
                                workspace.showToast("已复制路径", icon: "doc.on.clipboard")
                            }
                            if item.isNavigableFolder {
                                let isFav = workspace.settings.isFavorite(item.url)
                                Button(isFav ? "从快速访问移除" : "固定到快速访问") {
                                    if isFav {
                                        workspace.settings.removeFavorite(item.url)
                                        workspace.showToast("已从快速访问移除", icon: "star.slash")
                                    } else {
                                        workspace.settings.addFavorite(item.url)
                                        workspace.showToast("已固定到快速访问", icon: "star.fill")
                                    }
                                }
                                let inTree = workspace.settings.isFolderTreeRoot(item.url)
                                Button(inTree ? "从目录树移除" : "添加到目录树") {
                                    if inTree {
                                        workspace.settings.removeFolderTreeRoot(item.url)
                                        workspace.showToast("已从目录树移除「\(item.name)」", icon: "folder.badge.minus")
                                    } else if workspace.settings.addFolderTreeRoot(item.url) {
                                        workspace.showToast("已将「\(item.name)」添加到目录树", icon: "folder.badge.plus")
                                    }
                                }
                            }
                            Button("在终端中打开") {
                                SystemActions.openInTerminal(directory: item.url)
                            }
                            Button("在访达中显示") {
                                SystemActions.revealInFinder([item.url])
                            }
                            Button("显示简介") {
                                workspace.inspectorItem = item
                            }
                        }
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .contentShape(Rectangle())
        .onTapGesture {
            onActivate()
            pane.selectedURLs.removeAll()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            loadDroppedURLs(providers) { urls in
                let copy = NSEvent.modifierFlags.contains(.option)
                workspace.handleDrop(urls: urls, onto: pane.currentURL, copy: copy)
            }
            return true
        }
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
                .disabled(!workspace.clipboard.hasPasteableItems)
            Divider()
            let currentInTree = workspace.settings.isFolderTreeRoot(pane.currentURL)
            Button(currentInTree ? "从目录树移除当前目录" : "添加当前目录到目录树") {
                let dir = pane.currentURL.standardizedFileURL
                let name = dir.path == "/" ? "Macintosh HD (/)" : dir.lastPathComponent
                if currentInTree {
                    workspace.settings.removeFolderTreeRoot(dir)
                    workspace.showToast("已从目录树移除「\(name)」", icon: "folder.badge.minus")
                } else if workspace.settings.addFolderTreeRoot(dir) {
                    workspace.showToast("已将「\(name)」添加到目录树", icon: "folder.badge.plus")
                }
            }
            Button("在终端中打开当前目录") {
                SystemActions.openInTerminal(directory: pane.currentURL)
            }
            Button("复制当前路径") {
                SystemActions.copyPaths([pane.currentURL])
                workspace.showToast("已复制路径", icon: "doc.on.clipboard")
            }
            Button("刷新") { pane.reload() }
        }
        .onChange(of: pane.pendingRenameURL) { _, url in
            guard let url,
                  let found = pane.displayedItems.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else {
                return
            }
            pane.pendingRenameURL = nil
            renameTarget = found
            renameInput = found.name
        }
        .alert("重命名", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("输入新名称", text: $renameInput)
            Button("确定") {
                if let target = renameTarget {
                    workspace.renameItem(at: target.url, to: renameInput, in: pane)
                }
                renameTarget = nil
            }
            Button("取消", role: .cancel) { renameTarget = nil }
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
                    urls.append(url)
                    lock.unlock()
                } else if let url = data as? URL {
                    lock.lock()
                    urls.append(url)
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
}

private struct GridTileView: View {
    let item: FileItem
    let isSelected: Bool
    let isCut: Bool

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: FileSystemService.shared.icon(for: item.url, size: 52))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
                .padding(.top, 6)

            Text(item.name)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .truncationMode(.middle)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.clear)
                )
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    isSelected
                        ? Color.accentColor.opacity(0.14)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                )
        )
        .opacity(isCut ? 0.42 : (item.isHidden ? 0.65 : 1.0))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}
