import SwiftUI

struct QuickInfoSheet: View {
    let items: [FileItem]
    let onAttributesUpdated: () -> Void
    let onDismiss: () -> Void

    @State private var calculatedBytes: Int64?
    @State private var calculatedFiles: Int = 0
    @State private var calculatedFolders: Int = 0

    @State private var isHiddenAttr: Bool = false
    @State private var isLockedAttr: Bool = false
    @State private var posixMode: Int = 0o644
    @State private var statusBanner: String?
    @State private var isErrorBanner: Bool = false

    private var isMulti: Bool { items.count > 1 }
    private var primary: FileItem? { items.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            Divider()

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
                if isMulti {
                    infoRow("项目数量", summaryCountLabel)
                    infoRow("所在位置", commonLocationLabel)
                    infoRow("总大小", formattedMultiSize)
                } else if let item = primary {
                    infoRow("位置", item.url.deletingLastPathComponent().path)
                    infoRow("完整路径", item.url.path)
                    infoRow("大小", formattedSingleSize(item))
                    infoRow("修改时间", item.formattedDate)
                    if let created = item.creationDate {
                        infoRow("创建时间", DateFormatter.localizedString(from: created, dateStyle: .medium, timeStyle: .short))
                    }
                    if item.isSymbolicLink {
                        infoRow("属性", "符号链接 (Symlink)")
                    }
                }
            }

            Divider()

            attributesAndPermissionsSection

            if let statusBanner {
                HStack(spacing: 6) {
                    Image(systemName: isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(isErrorBanner ? Color.red : Color.accentColor)
                    Text(statusBanner)
                        .font(.system(size: 11.5))
                        .foregroundStyle(isErrorBanner ? Color.red : Color.secondary)
                }
            }

            Divider()

            HStack {
                Button(isMulti ? "复制全部路径" : "复制路径") {
                    SystemActions.copyPaths(items.map(\.url))
                    showBanner("已复制 \(items.count) 条路径", isError: false)
                }
                Button("在访达中显示") {
                    SystemActions.revealInFinder(items.map(\.url))
                }
                Spacer()
                Button("关闭", action: onDismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 470)
        .task {
            loadInitialAttributes()
            await computeSizes()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 14) {
            if isMulti {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.accentColor)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("已选择 \(items.count) 个项目")
                        .font(.system(size: 15, weight: .semibold))
                    Text(summaryTypeLabel)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let item = primary {
                Image(nsImage: FileSystemService.shared.icon(for: item.url, size: 48))
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(2)
                    Text(item.typeDescription)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    // MARK: - Editable Attributes & POSIX Permissions

    private var attributesAndPermissionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("属性与权限")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "POSIX %04o", posixMode))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 18) {
                Toggle("隐藏（Hidden）", isOn: $isHiddenAttr)
                    .font(.system(size: 12))
                Toggle("锁定 / 只读", isOn: $isLockedAttr)
                    .font(.system(size: 12))
                Spacer()
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    Text("权限角色").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text("读取 (R)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text("写入 (W)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    Text("执行 (X)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                permissionRow(title: "所有者 (User)", readBit: 0o400, writeBit: 0o200, execBit: 0o100)
                permissionRow(title: "用户组 (Group)", readBit: 0o040, writeBit: 0o020, execBit: 0o010)
                permissionRow(title: "其他人 (Other)", readBit: 0o004, writeBit: 0o002, execBit: 0o001)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )

            HStack {
                Text(isMulti ? "点击应用将批量更新所有已选项目的属性与权限。" : "更改后点击右侧按钮生效。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("应用属性与权限") {
                    applyAttributesAndPermissions()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func permissionRow(title: String, readBit: Int, writeBit: Int, execBit: Int) -> some View {
        GridRow {
            Text(title)
                .font(.system(size: 11.5))
                .frame(width: 112, alignment: .leading)
            Toggle("", isOn: bitBinding(readBit)).labelsHidden()
            Toggle("", isOn: bitBinding(writeBit)).labelsHidden()
            Toggle("", isOn: bitBinding(execBit)).labelsHidden()
        }
    }

    private func bitBinding(_ bit: Int) -> Binding<Bool> {
        Binding(
            get: { (posixMode & bit) != 0 },
            set: { enabled in
                if enabled {
                    posixMode |= bit
                } else {
                    posixMode &= ~bit
                }
            }
        )
    }

    // MARK: - Formatting & Computation

    private var summaryCountLabel: String {
        let folderCount = items.filter(\.isNavigableFolder).count
        let fileCount = items.count - folderCount
        return "\(items.count) 项（\(fileCount) 个文件，\(folderCount) 个文件夹）"
    }

    private var summaryTypeLabel: String {
        let uniqueTypes = Array(Set(items.map(\.typeDescription))).sorted()
        if uniqueTypes.count == 1, let only = uniqueTypes.first {
            return "全部为 \(only)"
        }
        return "多种类型：\(uniqueTypes.prefix(3).joined(separator: "、"))"
    }

    private var commonLocationLabel: String {
        let parents = Set(items.map { $0.url.deletingLastPathComponent().path })
        if parents.count == 1, let only = parents.first {
            return only
        }
        return "多个目录（\(parents.count) 处）"
    }

    private var formattedMultiSize: String {
        if let bytes = calculatedBytes {
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "\(formatted)（含子项共 \(calculatedFiles) 个文件、\(calculatedFolders) 个文件夹）"
        }
        return "正在汇总计算…"
    }

    private func formattedSingleSize(_ item: FileItem) -> String {
        if item.isNavigableFolder {
            if let bytes = calculatedBytes {
                let sizeStr = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                return "\(sizeStr)（\(calculatedFiles) 个文件）"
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

    private func loadInitialAttributes() {
        guard let first = primary else { return }
        let info = FileSystemService.shared.fileAttributesInfo(for: first.url)
        isHiddenAttr = info.isHidden
        isLockedAttr = info.isLocked
        posixMode = info.posixMode
    }

    private func computeSizes() async {
        let urls = items.map(\.url)
        if items.count == 1, let only = items.first, !only.isNavigableFolder {
            calculatedBytes = only.size
            calculatedFiles = 1
            calculatedFolders = 0
            return
        }
        let stats = await FileSystemService.shared.calculateCombinedSize(of: urls)
        calculatedBytes = stats.bytes
        calculatedFiles = stats.fileCount
        calculatedFolders = stats.folderCount
    }

    private func applyAttributesAndPermissions() {
        let urls = items.map(\.url)
        do {
            // Unlock first if currently locked so POSIX/hidden updates succeed, then apply target lock state
            try FileSystemService.shared.setLocked(false, for: urls)
            try FileSystemService.shared.setHidden(isHiddenAttr, for: urls)
            try FileSystemService.shared.setPosixPermissions(posixMode, for: urls)
            if isLockedAttr {
                try FileSystemService.shared.setLocked(true, for: urls)
            }
            onAttributesUpdated()
            showBanner("已更新 \(urls.count) 个项目的属性与权限", isError: false)
        } catch {
            showBanner("更新失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func showBanner(_ text: String, isError: Bool) {
        statusBanner = text
        isErrorBanner = isError
    }
}
