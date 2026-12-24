import SwiftUI

struct AddressBarView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let isActivePane: Bool
    let onActivate: () -> Void

    @State private var pathInput: String = ""
    @FocusState private var isPathFieldFocused: Bool
    @FocusState private var isFilterFocused: Bool
    @State private var isHoveringAddress = false

    private var breadcrumbSegments: [(title: String, url: URL)] {
        let url = pane.currentURL.standardizedFileURL
        var segments: [(String, URL)] = []
        var cursor = url

        while true {
            let path = cursor.path
            if path == "/" {
                segments.append(("Macintosh HD", URL(fileURLWithPath: "/")))
                break
            }
            segments.append((cursor.lastPathComponent, cursor))
            let parent = cursor.deletingLastPathComponent()
            if parent.path == path { break }
            cursor = parent
        }
        return segments.reversed()
    }

    var body: some View {
        HStack(spacing: 6) {
            // Navigation buttons (Back / Forward / Up / Refresh)
            HStack(spacing: 2) {
                NavIconButton(symbol: "chevron.left", disabled: !pane.activeTab.canGoBack, help: "后退 (⌘[)") {
                    onActivate()
                    pane.goBack()
                }
                NavIconButton(symbol: "chevron.right", disabled: !pane.activeTab.canGoForward, help: "前进 (⌘])") {
                    onActivate()
                    pane.goForward()
                }
                NavIconButton(symbol: "arrow.up", disabled: !pane.activeTab.canGoUp, help: "上一级目录 (⌘↑)") {
                    onActivate()
                    pane.goUp()
                }
                NavIconButton(symbol: "arrow.clockwise", disabled: false, help: "刷新 (⌘R)") {
                    onActivate()
                    pane.reload()
                }
            }

            // Windows-style Breadcrumb <-> Editable Path Bar
            ZStack(alignment: .leading) {
                if pane.isEditingAddressBar {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("输入路径后按回车跳转…", text: $pathInput)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .focused($isPathFieldFocused)
                            .onSubmit {
                                commitPathInput()
                            }
                            .onExitCommand {
                                cancelPathEditing()
                            }
                        Button {
                            cancelPathEditing()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                } else {
                    HStack(spacing: 0) {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 2) {
                                    ForEach(Array(breadcrumbSegments.enumerated()), id: \.offset) { idx, seg in
                                        if idx > 0 {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        Button {
                                            onActivate()
                                            pane.navigate(to: seg.url)
                                        } label: {
                                            Text(seg.title)
                                                .font(.system(size: 12, weight: idx == breadcrumbSegments.count - 1 ? .medium : .regular))
                                                .foregroundStyle(idx == breadcrumbSegments.count - 1 ? .primary : .secondary)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                        .fill(Color.primary.opacity(0.001))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .id(idx)
                                    }
                                }
                                .padding(.leading, 6)
                            }
                            .onChange(of: pane.currentURL) { _, _ in
                                proxy.scrollTo(breadcrumbSegments.count - 1, anchor: .trailing)
                            }
                        }

                        // Clickable blank area -> edit path immediately like Windows Explorer
                        Color.clear
                            .frame(minWidth: 28, maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                startPathEditing()
                            }

                        if isHoveringAddress {
                            Button {
                                SystemActions.copyPaths([pane.currentURL])
                                workspace.showToast("已复制当前路径", icon: "doc.on.clipboard")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                            }
                            .buttonStyle(.plain)
                            .help("复制当前路径")

                            Button {
                                startPathEditing()
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .padding(.trailing, 7)
                            }
                            .buttonStyle(.plain)
                            .help("编辑路径 (⌘L)")
                        }
                    }
                }
            }
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        pane.isEditingAddressBar
                            ? Color.accentColor.opacity(0.75)
                            : Color(nsColor: .separatorColor),
                        lineWidth: pane.isEditingAddressBar ? 1.2 : 0.75
                    )
            )
            .onHover { isHoveringAddress = $0 }

            // Inline Filter / Search Box
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("过滤…", text: $pane.filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isFilterFocused)
                    .onExitCommand {
                        pane.filterText = ""
                        isFilterFocused = false
                    }

                if !pane.filterText.isEmpty {
                    Button {
                        pane.searchSubfolders.toggle()
                    } label: {
                        Image(systemName: "folder.badge.questionmark")
                            .font(.system(size: 11))
                            .foregroundStyle(pane.searchSubfolders ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(pane.searchSubfolders ? "正在递归搜索子目录" : "点击切换递归搜索子目录")

                    Button {
                        pane.filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 145, height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isFilterFocused ? Color.accentColor.opacity(0.75) : Color(nsColor: .separatorColor),
                        lineWidth: isFilterFocused ? 1.2 : 0.75
                    )
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: pane.isEditingAddressBar) { _, editing in
            if editing {
                pathInput = pane.currentURL.path
                DispatchQueue.main.async {
                    isPathFieldFocused = true
                }
            }
        }
        .onChange(of: pane.focusFilterTrigger) { _, _ in
            isFilterFocused = true
        }
    }

    private func startPathEditing() {
        onActivate()
        pathInput = pane.currentURL.path
        pane.isEditingAddressBar = true
        DispatchQueue.main.async {
            isPathFieldFocused = true
        }
    }

    private func cancelPathEditing() {
        pane.isEditingAddressBar = false
        isPathFieldFocused = false
    }

    private func commitPathInput() {
        let trimmed = pathInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            cancelPathEditing()
            return
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let targetURL = URL(fileURLWithPath: expanded).standardizedFileURL
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir) {
            if isDir.boolValue {
                pane.navigate(to: targetURL)
            } else {
                pane.navigate(to: targetURL.deletingLastPathComponent())
                pane.selectedURLs = [targetURL]
            }
        } else {
            workspace.showToast("路径不存在：\(trimmed)", icon: "exclamationmark.triangle.fill", isError: true)
        }
        cancelPathEditing()
    }
}

private struct NavIconButton: View {
    let symbol: String
    let disabled: Bool
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.35) : Color.primary.opacity(0.8))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(!disabled && isHovered ? Color.primary.opacity(0.07) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .onHover { isHovered = $0 }
    }
}
