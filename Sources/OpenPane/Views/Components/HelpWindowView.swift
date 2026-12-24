import SwiftUI
import AppKit

@MainActor
final class HelpWindowState: ObservableObject {
    @Published var selectedTopicID: String = HelpTopic.gettingStartedID
    @Published var searchText: String = ""
}

@MainActor
final class HelpWindowController {
    static let shared = HelpWindowController()

    private let state = HelpWindowState()
    private var window: NSWindow?

    private init() {}

    var isKeyWindow: Bool {
        window?.isKeyWindow == true
    }

    func show(topicID: String? = nil) {
        if let topicID, HelpCatalog.topic(withID: topicID) != nil {
            state.selectedTopicID = topicID
            state.searchText = ""
        }

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = HelpWindowView(state: state)
        let hostingController = NSHostingController(rootView: rootView)

        let win = NSWindow(contentViewController: hostingController)
        win.title = "OpenPane 使用帮助"
        win.setContentSize(NSSize(width: 840, height: 580))
        win.minSize = NSSize(width: 680, height: 460)
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.titlebarAppearsTransparent = false
        win.isReleasedWhenClosed = false
        win.center()

        self.window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct HelpWindowView: View {
    @ObservedObject var state: HelpWindowState

    private var filteredTopics: [HelpTopic] {
        HelpCatalog.filteredTopics(matching: state.searchText)
    }

    private var activeTopic: HelpTopic? {
        if let found = filteredTopics.first(where: { $0.id == state.selectedTopicID }) {
            return found
        }
        return filteredTopics.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: state.searchText) { _, newValue in
            let matches = HelpCatalog.filteredTopics(matching: newValue)
            if !matches.contains(where: { $0.id == state.selectedTopicID }),
               let first = matches.first {
                state.selectedTopicID = first.id
            }
        }
    }

    // MARK: - Left Topic Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            // Search Box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                TextField("搜索帮助主题或快捷键…", text: $state.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !state.searchText.isEmpty {
                    Button {
                        state.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
            )
            .padding(12)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    if filteredTopics.isEmpty {
                        Text("未找到匹配的帮助内容")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 16)
                    } else {
                        ForEach(filteredTopics) { topic in
                            let isSelected = activeTopic?.id == topic.id
                            Button {
                                state.selectedTopicID = topic.id
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: topic.icon)
                                        .font(.system(size: 13))
                                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                        .frame(width: 18)
                                    Text(topic.title)
                                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.9))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }

            Divider()

            HStack(spacing: 6) {
                Text("OpenPane \(AboutInfo.shortVersion)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("关于") {
                    AboutInfo.show()
                }
                .font(.system(size: 11))
                .buttonStyle(.link)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 220)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    // MARK: - Right Detail Pane

    private var detailPane: some View {
        Group {
            if let topic = activeTopic {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Topic Header
                        HStack(spacing: 12) {
                            Image(systemName: topic.icon)
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 42, height: 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.12))
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(topic.title)
                                    .font(.system(size: 20, weight: .semibold))
                                Text(topic.subtitle)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Divider()

                        // Topic Sections
                        ForEach(topic.sections) { section in
                            sectionView(section)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(topic.id)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("没有匹配的帮助主题")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button("清空搜索条件") {
                        state.searchText = ""
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func sectionView(_ section: HelpSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.heading)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            ForEach(section.paragraphs, id: \.self) { paragraph in
                Text(paragraph)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !section.bullets.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(section.bullets, id: \.self) { bullet in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(Color.accentColor.opacity(0.8))
                                .frame(width: 5, height: 5)
                                .padding(.top, 6)
                            Text(bullet)
                                .font(.system(size: 13))
                                .foregroundStyle(.primary.opacity(0.9))
                                .lineSpacing(3.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            if !section.shortcuts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(section.shortcuts.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 12) {
                            Text(item.description)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.primary)
                            Spacer(minLength: 8)
                            Text(item.keys)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color(nsColor: .controlBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)

                        if idx < section.shortcuts.count - 1 {
                            Divider()
                                .padding(.leading, 12)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.75)
                )
            }

            if let tip = section.tip {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.accentColor)
                        .padding(.top, 2)
                    Text(tip)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.08))
                )
            }
        }
    }
}
