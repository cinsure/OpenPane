import Foundation

struct WorkspacePreset: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var layoutModeRaw: String
    /// Per-pane list of open tab paths (4 panes)
    var paneTabPaths: [[String]]
    var activeTabIndices: [Int]
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        layoutMode: PaneLayoutMode,
        paneTabPaths: [[String]],
        activeTabIndices: [Int],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.layoutModeRaw = layoutMode.rawValue
        self.paneTabPaths = paneTabPaths
        self.activeTabIndices = activeTabIndices
        self.createdAt = createdAt
    }

    var layoutMode: PaneLayoutMode {
        PaneLayoutMode(rawValue: layoutModeRaw) ?? .dualHorizontal
    }
}
