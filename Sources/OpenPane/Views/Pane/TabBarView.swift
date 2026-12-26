import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct TabBarView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore
    let isActivePane: Bool
    let onActivate: () -> Void

    @State private var draggingTabID: UUID?

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { index, tab in
                        TabChipView(
                            tab: tab,
                            index: index,
                            tabCount: pane.tabs.count,
                            hasClosedTabs: !pane.closedTabURLs.isEmpty,
                            isSelected: index == pane.activeTabIndex,
                            isActivePane: isActivePane,
                            onSelect: {
                                onActivate()
                                pane.selectTab(at: index)
                            },
                            onClose: {
                                onActivate()
                                pane.closeTab(at: index)
                            },
                            onDuplicate: {
                                onActivate()
                                pane.duplicateTab(at: index)
                            },
                            onCloseOthers: {
                                onActivate()
                                pane.closeOtherTabs(keeping: index)
                            },
                            onCloseRight: {
                                onActivate()
                                pane.closeTabsToRight(of: index)
                            },
                            onReopenClosed: {
                                onActivate()
                                _ = pane.reopenClosedTab()
                            },
                            onDropFiles: { urls, isCopy in
                                onActivate()
                                workspace.handleDrop(urls: urls, onto: tab.currentURL, copy: isCopy)
                            }
                        )
                        .onDrag {
                            draggingTabID = tab.id
                            return NSItemProvider(object: "openpane-tab:\(tab.id.uuidString)" as NSString)
                        }
                        .onDrop(of: [.plainText, .fileURL], delegate: TabDropDelegate(
                            targetTabID: tab.id,
                            targetURL: tab.currentURL,
                            pane: pane,
                            workspace: workspace,
                            draggingTabID: $draggingTabID,
                            onActivate: onActivate
                        ))
                    }
                }
                .padding(.vertical, 4)
            }

            Button {
                onActivate()
                pane.openNewTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
            }
            .buttonStyle(.plain)
            .help("新建标签页 (⌘T)")
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(
            isActivePane
                ? Color.accentColor.opacity(0.06)
                : Color(nsColor: .controlBackgroundColor).opacity(0.45)
        )
    }
}

private struct TabDropDelegate: DropDelegate {
    let targetTabID: UUID
    let targetURL: URL
    let pane: PaneController
    let workspace: WorkspaceStore
    @Binding var draggingTabID: UUID?
    let onActivate: () -> Void

    func dropEntered(info: DropInfo) {
        guard let dragged = draggingTabID,
              dragged != targetTabID,
              let fromIdx = pane.tabs.firstIndex(where: { $0.id == dragged }),
              let toIdx = pane.tabs.firstIndex(where: { $0.id == targetTabID }) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.14)) {
            pane.moveTab(from: fromIdx, to: toIdx)
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        if draggingTabID != nil {
            draggingTabID = nil
            return true
        }
        let providers = info.itemProviders(for: [.fileURL])
        if !providers.isEmpty {
            loadDroppedFileURLs(providers) { urls in
                onActivate()
                let optionHeld = NSEvent.modifierFlags.contains(.option)
                let isCrossVol = urls.first.map { !FileSystemService.shared.sameVolume($0, targetURL) } ?? false
                workspace.handleDrop(urls: urls, onto: targetURL, copy: optionHeld || isCrossVol)
            }
            return true
        }
        return false
    }
}

private struct TabChipView: View {
    let tab: TabState
    let index: Int
    let tabCount: Int
    let hasClosedTabs: Bool
    let isSelected: Bool
    let isActivePane: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onDuplicate: () -> Void
    let onCloseOthers: () -> Void
    let onCloseRight: () -> Void
    let onReopenClosed: () -> Void
    let onDropFiles: ([URL], Bool) -> Void

    @State private var isHovered = false
    private var canClose: Bool { tabCount > 1 }

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: FileSystemService.shared.icon(for: tab.currentURL, size: 13))
                .resizable()
                .frame(width: 13, height: 13)
            Text(tab.title)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)

            if canClose && (isHovered || isSelected) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(Color.primary.opacity(isHovered ? 0.1 : 0)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(
                    isSelected
                        ? Color(nsColor: .textBackgroundColor)
                        : (isHovered ? Color.primary.opacity(0.05) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? (isActivePane ? Color.accentColor.opacity(0.35) : Color(nsColor: .separatorColor))
                        : Color.clear,
                    lineWidth: 0.75
                )
        )
        .overlay(
            MiddleClickCatcher {
                if canClose {
                    onClose()
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
        .help("\(tab.currentURL.path)\n提示：中键点击关闭，拖动可调整顺序")
        .contextMenu {
            Button("复制标签页", action: onDuplicate)
            Divider()
            Button("关闭标签页", action: onClose)
                .disabled(!canClose)
            Button("关闭其他标签页", action: onCloseOthers)
                .disabled(tabCount <= 1)
            Button("关闭右侧标签页", action: onCloseRight)
                .disabled(index >= tabCount - 1)
            Divider()
            Button("重新打开关闭的标签页 (⇧⌘T)", action: onReopenClosed)
                .disabled(!hasClosedTabs)
        }
    }
}

private struct MiddleClickCatcher: NSViewRepresentable {
    let onMiddleClick: () -> Void

    func makeNSView(context: Context) -> MiddleClickNSView {
        let view = MiddleClickNSView()
        view.onMiddleClick = onMiddleClick
        return view
    }

    func updateNSView(_ nsView: MiddleClickNSView, context: Context) {
        nsView.onMiddleClick = onMiddleClick
    }

    final class MiddleClickNSView: NSView {
        var onMiddleClick: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .otherMouseDown,
                  event.buttonNumber == 2 else {
                return nil
            }
            return self
        }

        override func otherMouseDown(with event: NSEvent) {
            if event.buttonNumber == 2 {
                onMiddleClick?()
                return
            }
            super.otherMouseDown(with: event)
        }
    }
}
