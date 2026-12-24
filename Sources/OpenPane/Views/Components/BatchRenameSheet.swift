import SwiftUI

struct BatchRenameSheet: View {
    let items: [FileItem]
    let onApply: ([BatchRenamePreviewRow]) -> Void
    let onCancel: () -> Void

    @State private var config = BatchRenameConfig()

    private var previewRows: [BatchRenamePreviewRow] {
        BatchRenameService.preview(items: items, config: config)
    }

    private var changedCount: Int {
        previewRows.filter(\.isChanged).count
    }

    private var hasConflicts: Bool {
        previewRows.contains(where: { $0.isChanged && $0.hasConflict })
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "textformat.abc")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("批量重命名（\(items.count) 个项目）")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Toggle("保留扩展名", isOn: $config.preserveExtension)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            // Mode Picker + Config Controls
            VStack(alignment: .leading, spacing: 12) {
                Picker("模式", selection: $config.mode) {
                    ForEach(BatchRenameMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                modeControls
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            // Live Before -> After Preview Table
            VStack(spacing: 0) {
                HStack {
                    Text("原文件名")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.tertiary)
                        .frame(width: 24)
                    Text("新文件名预览")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))

                Divider()

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(previewRows) { row in
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(nsImage: FileSystemService.shared.icon(for: row.item.url, size: 15))
                                        .resizable()
                                        .frame(width: 15, height: 15)
                                    Text(row.item.name)
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10))
                                    .foregroundStyle(row.isChanged ? Color.accentColor : Color.secondary.opacity(0.3))
                                    .frame(width: 20)

                                HStack(spacing: 5) {
                                    Text(row.newName.isEmpty ? "（名称不能为空）" : row.newName)
                                        .font(.system(size: 12, weight: row.isChanged ? .medium : .regular))
                                        .foregroundStyle(
                                            row.hasConflict
                                                ? Color.red
                                                : (row.isChanged ? Color.primary : Color.secondary)
                                        )
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    if row.hasConflict {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.red)
                                            .help("文件名冲突或无效")
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .background(row.hasConflict ? Color.red.opacity(0.08) : Color.clear)

                            Divider().opacity(0.45)
                        }
                    }
                }
                .frame(minHeight: 200, maxHeight: 300)
                .background(Color(nsColor: .textBackgroundColor))
            }

            Divider()

            // Footer Buttons
            HStack {
                if hasConflicts {
                    Label("存在重名或无效文件名，请调整规则", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                } else {
                    Text("将修改 \(changedCount) / \(items.count) 个项目（支持 ⌘Z 一键撤销）")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("执行重命名") {
                    onApply(previewRows)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(changedCount == 0 || hasConflicts)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 640)
    }

    @ViewBuilder
    private var modeControls: some View {
        switch config.mode {
        case .replace:
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("查找内容").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField("输入要替换的文本或正则…", text: $config.findText)
                            .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("替换为").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField("留空表示删除匹配内容", text: $config.replaceText)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                HStack(spacing: 18) {
                    Toggle("使用正则表达式 (Regex)", isOn: $config.useRegex)
                        .toggleStyle(.checkbox)
                    Toggle("区分大小写", isOn: $config.caseSensitive)
                        .toggleStyle(.checkbox)
                    Spacer()
                }
                .font(.system(size: 12))
            }

        case .affix:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("添加前缀").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("例如：2026_", text: $config.prefix)
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("添加后缀（扩展名之前）").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("例如：_final", text: $config.suffix)
                        .textFieldStyle(.roundedBorder)
                }
            }

        case .sequence:
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    if !config.keepOriginalName {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("基础名称").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("File", text: $config.baseName)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("分隔符").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField("_", text: $config.separator)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 65)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("起始编号").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField("1", value: $config.startIndex, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 75)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("位数补零").font(.system(size: 11)).foregroundStyle(.secondary)
                        Stepper("\(config.paddingDigits) 位", value: $config.paddingDigits, in: 1...6)
                            .font(.system(size: 12))
                    }
                    Spacer()
                }
                HStack {
                    Toggle("保留原文件名并追加序号", isOn: $config.keepOriginalName)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 12))
                    Spacer()
                }
            }

        case .transformCase:
            HStack(spacing: 12) {
                Text("转换规则")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Picker("规则", selection: $config.caseStyle) {
                    ForEach(CaseTransformStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
                Spacer()
            }
        }
    }
}
