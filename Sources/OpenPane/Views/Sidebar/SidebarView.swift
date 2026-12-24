import SwiftUI
import AppKit

struct SidebarView: View {
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var settings: AppSettings

    @State private var showFavorites = true
    @State private var showVolumes = true
    @State private var showFolderTree = true

    private let homeURL = FileManager.default.homeDirectoryForCurrentUser

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                favoritesSection
                volumesSection
                folderTreeSection
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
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
                        isSelected: isSelected
                    ) {
                        workspace.activePane.navigate(to: url)
                    }
                    .contextMenu {
                        Button("在新标签页中打开") {
                            workspace.activePane.openNewTab(at: url)
                        }
                        Button("在终端中打开") {
                            SystemActions.openInTerminal(directory: url)
                        }
                        Divider()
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
            sectionHeader("目录树", isExpanded: $showFolderTree)

            if showFolderTree {
                FolderTreeNodeView(
                    url: homeURL,
                    displayName: homeURL.lastPathComponent,
                    depth: 0,
                    initiallyExpanded: true,
                    workspace: workspace,
                    showHidden: settings.showHiddenFiles
                )

                FolderTreeNodeView(
                    url: URL(fileURLWithPath: "/"),
                    displayName: "Macintosh HD (/)",
                    depth: 0,
                    initiallyExpanded: false,
                    workspace: workspace,
                    showHidden: settings.showHiddenFiles
                )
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
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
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
                        isSelected
                            ? Color.accentColor.opacity(0.16)
                            : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct FolderTreeNodeView: View {
    let url: URL
    let displayName: String
    let depth: Int
    @ObservedObject var workspace: WorkspaceStore
    let showHidden: Bool

    @State private var isExpanded: Bool
    @State private var children: [FileItem]?
    @State private var isLoadingChildren = false
    @State private var isHovered = false

    init(
        url: URL,
        displayName: String,
        depth: Int,
        initiallyExpanded: Bool = false,
        workspace: WorkspaceStore,
        showHidden: Bool
    ) {
        self.url = url.standardizedFileURL
        self.displayName = displayName
        self.depth = depth
        self._isExpanded = State(initialValue: initiallyExpanded)
        self.workspace = workspace
        self.showHidden = showHidden
    }

    private var isSelected: Bool {
        workspace.activePane.currentURL.standardizedFileURL == url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Button {
                    toggleExpand()
                } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    workspace.activePane.navigate(to: url)
                } label: {
                    HStack(spacing: 6) {
                        Image(nsImage: FileSystemService.shared.icon(for: url, size: 15))
                            .resizable()
                            .frame(width: 15, height: 15)
                        Text(displayName)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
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
                        isSelected
                            ? Color.accentColor.opacity(0.16)
                            : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                    )
            )
            .onHover { isHovered = $0 }
            .contextMenu {
                Button("在新标签页中打开") {
                    workspace.activePane.openNewTab(at: url)
                }
                Button("固定到快速访问") {
                    workspace.settings.addFavorite(url)
                }
                Button("在终端中打开") {
                    SystemActions.openInTerminal(directory: url)
                }
                Button("在访达中显示") {
                    SystemActions.revealInFinder([url])
                }
            }

            if isExpanded {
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
            if isExpanded && children == nil {
                await loadChildren()
            }
        }
        .onChange(of: showHidden) { _, _ in
            if isExpanded {
                Task { await loadChildren() }
            } else {
                children = nil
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
