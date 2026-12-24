import SwiftUI
import AppKit
import PDFKit
import QuickLookThumbnailing

struct PreviewInspectorView: View {
    @ObservedObject var pane: PaneController
    @ObservedObject var workspace: WorkspaceStore

    private var selectedItems: [FileItem] {
        pane.selectedItems
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("预览与详情")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        workspace.settings.showPreviewPane = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("隐藏预览面板 (⌥⌘P)")
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            if selectedItems.isEmpty {
                emptySelectionView
            } else if selectedItems.count > 1 {
                multiSelectionView
            } else if let item = selectedItems.first {
                SingleItemPreviewView(item: item, workspace: workspace)
                    .id(item.url)
            }
        }
        .frame(minWidth: 250, idealWidth: 290, maxWidth: 420)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.35))
    }

    private var emptySelectionView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(nsImage: FileSystemService.shared.icon(for: pane.currentURL, size: 54))
                .resizable()
                .frame(width: 54, height: 54)
            Text(pane.activeTab.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            Text("\(pane.displayedItems.count) 个项目")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text("选择任意文件或文件夹\n在此实时预览内容")
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var multiSelectionView: some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .frame(width: 76, height: 76)
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.top, 18)

                VStack(spacing: 4) {
                    Text("已选择 \(selectedItems.count) 个项目")
                        .font(.system(size: 14.5, weight: .semibold))
                    let totalSize = pane.selectedTotalSize
                    if totalSize > 0 {
                        Text("文件总大小：\(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                VStack(spacing: 8) {
                    inspectorActionButton("批量重命名 (⇧⌘R)", icon: "textformat.abc") {
                        workspace.openBatchRename(in: pane)
                    }
                    inspectorActionButton("压缩为 ZIP", icon: "archivebox") {
                        workspace.compressSelectedToZip(in: pane)
                    }
                    inspectorActionButton("加入文件暂存架", icon: "tray.and.arrow.down") {
                        workspace.addToStash(selectedItems.map(\.url))
                    }
                    inspectorActionButton("复制全部路径", icon: "doc.on.clipboard") {
                        SystemActions.copyPaths(selectedItems.map(\.url))
                        workspace.showToast("已复制 \(selectedItems.count) 条路径", icon: "doc.on.clipboard")
                    }
                    inspectorActionButton("移到废纸篓", icon: "trash", isDestructive: true) {
                        workspace.trashSelected(in: pane)
                    }
                }
            }
            .padding(14)
        }
    }

    private func inspectorActionButton(
        _ title: String,
        icon: String,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
            }
            .foregroundStyle(isDestructive ? Color.red : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct SingleItemPreviewView: View {
    let item: FileItem
    @ObservedObject var workspace: WorkspaceStore

    @State private var previewImage: NSImage?
    @State private var imagePixelSize: CGSize?
    @State private var textSnippet: String?
    @State private var textLineCount: Int = 0
    @State private var folderSummary: (bytes: Int64, files: Int, sampleNames: [String])?
    @State private var isLoadingPreview = false

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "heic", "gif", "bmp", "tif", "tiff", "icns"
    ]

    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "yaml", "yml", "toml", "xml", "plist",
        "swift", "py", "js", "ts", "tsx", "jsx", "html", "css", "scss", "sh", "zsh",
        "bash", "c", "h", "cpp", "hpp", "m", "mm", "rs", "go", "java", "kt", "rb",
        "php", "sql", "csv", "log", "ini", "conf", "env", "gitignore", "dockerfile"
    ]

    private var isImage: Bool { Self.imageExtensions.contains(item.fileExtension) }
    private var isPDF: Bool { item.fileExtension == "pdf" }
    private var isArchive: Bool { ArchiveService.shared.isArchive(item.url) }
    private var isTextLike: Bool {
        if item.isNavigableFolder { return false }
        if Self.textExtensions.contains(item.fileExtension) { return true }
        let lower = item.name.lowercased()
        return ["readme", "license", "makefile", "dockerfile", "podfile", "gemfile"].contains(lower)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Visual preview card
                previewSurface
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Title & Type
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .textSelection(.enabled)
                        .lineLimit(3)
                    Text(item.typeDescription)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                // Quick action pills
                HStack(spacing: 6) {
                    compactAction("打开", icon: "arrow.up.forward.app") {
                        workspace.activePane.activateItem(item)
                    }
                    compactAction("预览", icon: "eye") {
                        QuickLookService.shared.togglePreview(for: [item.url])
                    }
                    if isArchive {
                        compactAction("浏览", icon: "archivebox") {
                            workspace.openArchiveBrowser(for: item.url)
                        }
                    } else {
                        compactAction("暂存", icon: "tray.and.arrow.down") {
                            workspace.addToStash([item.url])
                        }
                    }
                }

                if isArchive {
                    Button {
                        workspace.extractArchive(item.url, createSubfolder: true)
                    } label: {
                        HStack {
                            Image(systemName: "arrow.down.doc")
                            Text("解压到同名文件夹")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Divider()

                // Metadata rows
                VStack(alignment: .leading, spacing: 7) {
                    metaRow("大小", sizeLabel)
                    if let px = imagePixelSize {
                        metaRow("分辨率", "\(Int(px.width)) × \(Int(px.height)) px")
                    }
                    if isTextLike && textLineCount > 0 {
                        metaRow("预览行数", "\(textLineCount) 行")
                    }
                    metaRow("修改时间", item.formattedDate)
                    if let created = item.creationDate {
                        metaRow("创建时间", DateFormatter.localizedString(from: created, dateStyle: .short, timeStyle: .short))
                    }
                }

                if let summary = folderSummary, !summary.sampleNames.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 5) {
                        Text("目录内容预览")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(summary.sampleNames, id: \.self) { name in
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.tertiary)
                                Text(name)
                                    .font(.system(size: 11.5))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                }

                Divider()

                // Path copy footer
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("完整路径")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("复制") {
                            SystemActions.copyPaths([item.url])
                            workspace.showToast("已复制路径", icon: "doc.on.clipboard")
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                    }
                    Text(item.url.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(4)
                }
            }
            .padding(12)
        }
        .task {
            await loadPreviewContent()
        }
    }

    @ViewBuilder
    private var previewSurface: some View {
        if isPDF {
            EmbeddedPDFPreview(url: item.url)
                .frame(height: 240)
        } else if isTextLike, let snippet = textSnippet {
            ScrollView([.vertical, .horizontal]) {
                Text(snippet)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.9))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(height: 210)
        } else if let img = previewImage {
            Image(nsImage: img)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 220)
                .padding(8)
        } else {
            ZStack {
                VStack(spacing: 8) {
                    Image(nsImage: FileSystemService.shared.icon(for: item.url, size: 64))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 64, height: 64)
                    if isLoadingPreview {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                .padding(.vertical, 28)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var sizeLabel: String {
        if item.isNavigableFolder {
            if let s = folderSummary {
                let bytesStr = ByteCountFormatter.string(fromByteCount: s.bytes, countStyle: .file)
                return "\(bytesStr)（\(s.files) 个文件）"
            }
            return "计算中…"
        }
        return item.formattedSize
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .multilineTextAlignment(.trailing)
        }
    }

    private func compactAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    private func loadPreviewContent() async {
        isLoadingPreview = true
        defer { isLoadingPreview = false }

        let url = item.url

        if item.isNavigableFolder {
            let names: [String] = await Task.detached(priority: .utility) {
                let list = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
                return list.filter { !$0.hasPrefix(".") }.sorted().prefix(8).map { $0 }
            }.value
            let stats = await FileSystemService.shared.calculateDirectorySize(at: url)
            guard !Task.isCancelled else { return }
            folderSummary = (stats.bytes, stats.itemCount, names)
            return
        }

        if isPDF { return }

        if isImage {
            let result: (NSImage?, CGSize?) = await Task.detached(priority: .userInitiated) {
                guard let img = NSImage(contentsOf: url) else { return (nil, nil) }
                let rep = img.representations.first
                let px: CGSize?
                if let rep, rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
                    px = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
                } else {
                    px = img.size
                }
                return (img, px)
            }.value
            guard !Task.isCancelled else { return }
            previewImage = result.0
            imagePixelSize = result.1
            return
        }

        if isTextLike {
            let result: (String?, Int) = await Task.detached(priority: .userInitiated) {
                guard let handle = try? FileHandle(forReadingFrom: url) else { return (nil, 0) }
                defer { try? handle.close() }
                let data = handle.readData(ofLength: 48 * 1024)
                guard !data.isEmpty else { return ("（空文件）", 0) }
                if let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                    let lines = str.split(separator: "\n", omittingEmptySubsequences: false).count
                    return (str, lines)
                }
                return (nil, 0)
            }.value
            guard !Task.isCancelled else { return }
            textSnippet = result.0
            textLineCount = result.1
            return
        }

        // Fallback: generate native macOS QuickLook thumbnail (video, Office, Keynote, etc.)
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 480, height: 360),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )
        if let thumb = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            guard !Task.isCancelled else { return }
            previewImage = thumb.nsImage
        }
    }
}

private struct EmbeddedPDFPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .clear
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}
