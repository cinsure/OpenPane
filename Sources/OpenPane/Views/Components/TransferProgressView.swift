import SwiftUI

struct TransferProgressOverlay: View {
    let snapshot: TransferProgressSnapshot?
    let onTogglePause: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if let snapshot {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: snapshot.operation == .copy ? "doc.on.doc.fill" : "arrow.right.doc.on.clipboard")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(snapshot.isPaused ? "已暂停 · " : "")\(snapshot.operation.title)到「\(snapshot.destinationName)」")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                Text(snapshot.currentItemName)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 8)

                            Button(action: onTogglePause) {
                                Image(systemName: snapshot.isPaused ? "play.fill" : "pause.fill")
                                    .font(.system(size: 10.5))
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.primary.opacity(0.07)))
                            }
                            .buttonStyle(.plain)
                            .help(snapshot.isPaused ? "继续传输" : "暂停传输")

                            Button(action: onCancel) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(Color.primary.opacity(0.07)))
                            }
                            .buttonStyle(.plain)
                            .help("取消传输")
                        }

                        ProgressView(value: snapshot.fractionCompleted)
                            .progressViewStyle(.linear)

                        HStack(spacing: 8) {
                            Text("\(snapshot.completedItems)/\(snapshot.totalItems) 项")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)

                            if snapshot.totalBytes > 0 {
                                Text("\(formatBytes(snapshot.completedBytes)) / \(formatBytes(snapshot.totalBytes))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if !snapshot.isPaused && snapshot.bytesPerSecond > 1024 {
                                Text("\(formatBytes(Int64(snapshot.bytesPerSecond)))/s")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            if let eta = snapshot.estimatedSecondsRemaining {
                                Text("剩余 \(formatETA(eta))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(12)
                    .frame(width: 340)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.trailing, 18)
            .padding(.bottom, 34)
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.86), value: snapshot != nil)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatETA(_ seconds: TimeInterval) -> String {
        let secs = max(1, Int(seconds.rounded()))
        if secs < 60 { return "\(secs) 秒" }
        let mins = secs / 60
        let rem = secs % 60
        if mins < 60 { return "\(mins) 分 \(rem) 秒" }
        return "\(mins / 60) 小时 \(mins % 60) 分"
    }
}

struct FileConflictSheet: View {
    let conflict: FileConflictInfo
    let onResolve: (ConflictResolution) -> Void

    @State private var applyToAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text("目标位置已存在同名项目")
                        .font(.system(size: 15, weight: .semibold))
                    Text("「\(conflict.itemName)」已在目标目录中存在，请选择处理方式：")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            HStack(spacing: 12) {
                fileComparisonCard(
                    badge: conflict.operation == .copy ? "源文件（待复制）" : "源文件（待移动）",
                    url: conflict.sourceURL,
                    size: conflict.sourceSize,
                    date: conflict.sourceDate,
                    isNewer: isSourceNewer
                )

                fileComparisonCard(
                    badge: "目标位置已有项目",
                    url: conflict.destinationURL,
                    size: conflict.destinationSize,
                    date: conflict.destinationDate,
                    isNewer: isDestNewer
                )
            }

            if conflict.remainingItems > 0 {
                Toggle("为所有后续冲突执行相同操作（还有 \(conflict.remainingItems) 项待处理）", isOn: $applyToAll)
                    .font(.system(size: 12))
            }

            Divider()

            HStack(spacing: 8) {
                Button("取消传输", role: .cancel) {
                    onResolve(ConflictResolution(decision: .cancel, applyToAll: false))
                }

                Spacer()

                Button("跳过") {
                    onResolve(ConflictResolution(decision: .skip, applyToAll: applyToAll))
                }

                Button("保留两者") {
                    onResolve(ConflictResolution(decision: .keepBoth, applyToAll: applyToAll))
                }

                Button("覆盖替换") {
                    onResolve(ConflictResolution(decision: .replace, applyToAll: applyToAll))
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private var isSourceNewer: Bool {
        guard let s = conflict.sourceDate, let d = conflict.destinationDate else { return false }
        return s > d
    }

    private var isDestNewer: Bool {
        guard let s = conflict.sourceDate, let d = conflict.destinationDate else { return false }
        return d > s
    }

    private func fileComparisonCard(
        badge: String,
        url: URL,
        size: Int64,
        date: Date?,
        isNewer: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if isNewer {
                    Text("较新")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                }
            }

            HStack(spacing: 8) {
                Image(nsImage: FileSystemService.shared.icon(for: url, size: 32))
                    .resizable()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(conflict.isDirectory ? "文件夹" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        .font(.system(size: 12, weight: .medium))
                    Text(date.map { DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short) } ?? "未知时间")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Text(url.deletingLastPathComponent().path)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.7)
        )
    }
}
