import SwiftUI

struct QuickInfoSheet: View {
    let item: FileItem
    let onDismiss: () -> Void

    @State private var folderBytes: Int64?
    @State private var folderFileCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: FileSystemService.shared.icon(for: item.url, size: 48))
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                    Text(item.typeDescription)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 8) {
                infoRow("位置", item.url.deletingLastPathComponent().path)
                infoRow("完整路径", item.url.path)
                infoRow("大小", formattedSizeDetail)
                infoRow("修改时间", item.formattedDate)
                if let created = item.creationDate {
                    infoRow("创建时间", DateFormatter.localizedString(from: created, dateStyle: .medium, timeStyle: .short))
                }
                if item.isSymbolicLink {
                    infoRow("属性", "符号链接 (Symlink)")
                }
            }

            Divider()

            HStack {
                Button("复制路径") {
                    SystemActions.copyPaths([item.url])
                }
                Button("在访达中显示") {
                    SystemActions.revealInFinder([item.url])
                }
                Spacer()
                Button("关闭", action: onDismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 430)
        .task {
            if item.isNavigableFolder {
                let result = await FileSystemService.shared.calculateDirectorySize(at: item.url)
                folderBytes = result.bytes
                folderFileCount = result.itemCount
            }
        }
    }

    private var formattedSizeDetail: String {
        if item.isNavigableFolder {
            if let bytes = folderBytes, let count = folderFileCount {
                let sizeStr = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                return "\(sizeStr)（\(count) 个文件）"
            }
            return "正在计算…"
        }
        let formatted = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
        return "\(formatted)（\(item.size.formatted()) 字节）"
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(value)
                .font(.system(size: 12))
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }
}
