import SwiftUI

struct ArchiveBrowserSheet: View {
    let archiveURL: URL
    let onExtractHere: () -> Void
    let onExtractSubfolder: () -> Void
    let onDismiss: () -> Void

    @State private var entries: [ArchiveEntry] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var previewingEntryID: UUID?

    private var filteredEntries: [ArchiveEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.path.lowercased().contains(q) }
    }

    private var totalUncompressedSize: Int64 {
        entries.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.uncompressedSize) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(nsImage: FileSystemService.shared.icon(for: archiveURL, size: 28))
                    .resizable()
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(archiveURL.lastPathComponent)
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    Text(summarySubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("搜索压缩包内文件…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 8)
                .frame(width: 190, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            // Entries Table
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在读取压缩包索引…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 320)
            } else if let error = errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28))
                        .foregroundStyle(.orange)
                    Text("无法读取压缩包")
                        .font(.system(size: 14, weight: .semibold))
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, minHeight: 320)
            } else if filteredEntries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "archivebox")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text(searchText.isEmpty ? "压缩包为空" : "没有匹配的文件")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 320)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text("路径")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("修改日期")
                            .frame(width: 125, alignment: .leading)
                        Text("原始大小")
                            .frame(width: 80, alignment: .trailing)
                        Text("预览")
                            .frame(width: 44, alignment: .center)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))

                    Divider()

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(filteredEntries) { entry in
                                HStack(spacing: 8) {
                                    Image(systemName: entry.isDirectory ? "folder.fill" : "doc")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
                                        .frame(width: 16)

                                    Text(entry.path)
                                        .font(.system(size: 12, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Text(entry.dateString)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 125, alignment: .leading)

                                    Text(entry.formattedSize)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .frame(width: 80, alignment: .trailing)

                                    Group {
                                        if entry.isDirectory {
                                            Color.clear
                                        } else if previewingEntryID == entry.id {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Button {
                                                previewEntry(entry)
                                            } label: {
                                                Image(systemName: "eye")
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                            .buttonStyle(.plain)
                                            .help("使用 QuickLook 预览此文件")
                                        }
                                    }
                                    .frame(width: 44, alignment: .center)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    if !entry.isDirectory {
                                        previewEntry(entry)
                                    }
                                }

                                Divider().opacity(0.4)
                            }
                        }
                    }
                    .frame(minHeight: 320, maxHeight: 420)
                    .background(Color(nsColor: .textBackgroundColor))
                }
            }

            Divider()

            // Footer
            HStack(spacing: 10) {
                Button("解压到当前目录") {
                    onExtractHere()
                    onDismiss()
                }
                Button("解压到同名文件夹") {
                    onExtractSubfolder()
                    onDismiss()
                }
                .buttonStyle(.borderedProminent)

                Spacer()

                Button("关闭", action: onDismiss)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 680)
        .task {
            await loadArchive()
        }
    }

    private var summarySubtitle: String {
        if isLoading { return "正在分析…" }
        let fileCount = entries.filter { !$0.isDirectory }.count
        let sizeStr = ByteCountFormatter.string(fromByteCount: totalUncompressedSize, countStyle: .file)
        return "共 \(fileCount) 个文件 · 解压后约 \(sizeStr)"
    }

    private func loadArchive() async {
        isLoading = true
        do {
            entries = try await ArchiveService.shared.listEntries(in: archiveURL)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func previewEntry(_ entry: ArchiveEntry) {
        previewingEntryID = entry.id
        Task {
            do {
                let extractedURL = try await ArchiveService.shared.extractSingleEntry(entry.path, from: archiveURL)
                QuickLookService.shared.togglePreview(for: [extractedURL])
            } catch {
                errorMessage = error.localizedDescription
            }
            previewingEntryID = nil
        }
    }
}
