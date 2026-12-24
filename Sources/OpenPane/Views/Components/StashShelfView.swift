import SwiftUI
import UniformTypeIdentifiers

struct StashShelfView: View {
    @ObservedObject var workspace: WorkspaceStore
    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.accentColor)
                Text("暂存架")
                    .font(.system(size: 12, weight: .semibold))
                Text("\(workspace.stashURLs.count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Divider()
                .frame(height: 20)

            if workspace.stashURLs.isEmpty {
                Text("将任意窗格或访达中的文件拖到此处暂存，或右键选择「加入暂存架」")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(workspace.stashURLs, id: \.self) { url in
                            StashChip(url: url) {
                                workspace.removeFromStash(url)
                            }
                            .onDrag {
                                NSItemProvider(object: url as NSURL)
                            }
                        }
                    }
                }

                Divider()
                    .frame(height: 20)

                HStack(spacing: 6) {
                    Button {
                        workspace.applyStashToActivePane(move: false)
                    } label: {
                        Label("复制到当前", systemImage: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        workspace.applyStashToActivePane(move: true)
                    } label: {
                        Label("移动到当前", systemImage: "arrow.right.doc.on.clipboard")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        workspace.clearStash()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空暂存架")
                }
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    workspace.settings.showStashShelf = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("收起暂存架 (⌥⌘B)")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(
            isDropTargeted
                ? Color.accentColor.opacity(0.14)
                : Color(nsColor: .controlBackgroundColor).opacity(0.75)
        )
        .overlay(
            Rectangle()
                .frame(height: isDropTargeted ? 2 : 0)
                .foregroundStyle(Color.accentColor),
            alignment: .top
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            loadDroppedURLs(providers) { urls in
                workspace.addToStash(urls)
            }
            return true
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
            if !urls.isEmpty { completion(urls) }
        }
    }
}

private struct StashChip: View {
    let url: URL
    let onRemove: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: FileSystemService.shared.icon(for: url, size: 14))
                .resizable()
                .frame(width: 14, height: 14)
            Text(url.lastPathComponent)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(isHovered ? Color.secondary : Color.secondary.opacity(0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
        )
        .onHover { isHovered = $0 }
    }
}
