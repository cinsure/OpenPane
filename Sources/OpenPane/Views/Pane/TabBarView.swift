import SwiftUI

struct TabBarView: View {
    @ObservedObject var pane: PaneController
    let isActivePane: Bool
    let onActivate: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(pane.tabs.enumerated()), id: \.element.id) { index, tab in
                        TabChipView(
                            title: tab.title,
                            icon: FileSystemService.shared.icon(for: tab.currentURL, size: 13),
                            isSelected: index == pane.activeTabIndex,
                            isActivePane: isActivePane,
                            canClose: pane.tabs.count > 1,
                            onSelect: {
                                onActivate()
                                pane.selectTab(at: index)
                            },
                            onClose: {
                                onActivate()
                                pane.closeTab(at: index)
                            }
                        )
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

private struct TabChipView: View {
    let title: String
    let icon: NSImage
    let isSelected: Bool
    let isActivePane: Bool
    let canClose: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 13, height: 13)
            Text(title)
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
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
    }
}
