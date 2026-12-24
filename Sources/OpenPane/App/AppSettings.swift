import Foundation
import SwiftUI

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var layoutMode: PaneLayoutMode {
        didSet { defaults.set(layoutMode.rawValue, forKey: "layoutMode") }
    }

    @Published var viewMode: FileViewMode {
        didSet { defaults.set(viewMode.rawValue, forKey: "viewMode") }
    }

    @Published var sortField: SortField {
        didSet { defaults.set(sortField.rawValue, forKey: "sortField") }
    }

    @Published var sortAscending: Bool {
        didSet { defaults.set(sortAscending, forKey: "sortAscending") }
    }

    @Published var foldersOnTop: Bool {
        didSet { defaults.set(foldersOnTop, forKey: "foldersOnTop") }
    }

    @Published var showHiddenFiles: Bool {
        didSet { defaults.set(showHiddenFiles, forKey: "showHiddenFiles") }
    }

    @Published var showSidebar: Bool {
        didSet { defaults.set(showSidebar, forKey: "showSidebar") }
    }

    @Published var showPreviewPane: Bool {
        didSet { defaults.set(showPreviewPane, forKey: "showPreviewPane") }
    }

    @Published var showStashShelf: Bool {
        didSet { defaults.set(showStashShelf, forKey: "showStashShelf") }
    }

    @Published var favoritePaths: [String] {
        didSet { defaults.set(favoritePaths, forKey: "favoritePaths") }
    }

    @Published var folderTreeRootPaths: [String] {
        didSet { defaults.set(folderTreeRootPaths, forKey: "folderTreeRootPaths") }
    }

    @Published var workspacePresets: [WorkspacePreset] {
        didSet {
            if let encoded = try? JSONEncoder().encode(workspacePresets) {
                defaults.set(encoded, forKey: "workspacePresets")
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let layoutRaw = defaults.string(forKey: "layoutMode") ?? PaneLayoutMode.dualHorizontal.rawValue
        self.layoutMode = PaneLayoutMode(rawValue: layoutRaw) ?? .dualHorizontal

        let viewRaw = defaults.string(forKey: "viewMode") ?? FileViewMode.list.rawValue
        self.viewMode = FileViewMode(rawValue: viewRaw) ?? .list

        let sortRaw = defaults.string(forKey: "sortField") ?? SortField.name.rawValue
        self.sortField = SortField(rawValue: sortRaw) ?? .name

        self.sortAscending = defaults.object(forKey: "sortAscending") as? Bool ?? true
        self.foldersOnTop = defaults.object(forKey: "foldersOnTop") as? Bool ?? true
        self.showHiddenFiles = defaults.object(forKey: "showHiddenFiles") as? Bool ?? false
        self.showSidebar = defaults.object(forKey: "showSidebar") as? Bool ?? true
        self.showPreviewPane = defaults.object(forKey: "showPreviewPane") as? Bool ?? false
        self.showStashShelf = defaults.object(forKey: "showStashShelf") as? Bool ?? false

        if let savedFavs = defaults.stringArray(forKey: "favoritePaths"), !savedFavs.isEmpty {
            self.favoritePaths = savedFavs
        } else {
            self.favoritePaths = Self.defaultFavorites()
        }

        if let savedTreeRoots = defaults.stringArray(forKey: "folderTreeRootPaths") {
            self.folderTreeRootPaths = savedTreeRoots
        } else {
            self.folderTreeRootPaths = Self.defaultFolderTreeRoots()
        }

        if let presetData = defaults.data(forKey: "workspacePresets"),
           let decoded = try? JSONDecoder().decode([WorkspacePreset].self, from: presetData) {
            self.workspacePresets = decoded
        } else {
            self.workspacePresets = []
        }
    }

    static func defaultFavorites() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home,
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Documents"),
            home.appendingPathComponent("Downloads"),
            URL(fileURLWithPath: "/Applications")
        ]
        return candidates
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map(\.path)
    }

    func addFavorite(_ url: URL) {
        let path = url.standardizedFileURL.path
        guard !favoritePaths.contains(path) else { return }
        favoritePaths.append(path)
    }

    func removeFavorite(_ url: URL) {
        let path = url.standardizedFileURL.path
        favoritePaths.removeAll { $0 == path }
    }

    func isFavorite(_ url: URL) -> Bool {
        favoritePaths.contains(url.standardizedFileURL.path)
    }

    // MARK: - Directory Tree Roots

    static func defaultFolderTreeRoots() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        return [home.path, "/"]
    }

    @discardableResult
    func addFolderTreeRoot(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir),
              isDir.boolValue else {
            return false
        }
        let isPackage = (try? standardized.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        guard !isPackage else { return false }
        let path = standardized.path
        guard !folderTreeRootPaths.contains(path) else { return false }
        folderTreeRootPaths.append(path)
        return true
    }

    func removeFolderTreeRoot(_ url: URL) {
        let path = url.standardizedFileURL.path
        folderTreeRootPaths.removeAll { $0 == path }
    }

    func isFolderTreeRoot(_ url: URL) -> Bool {
        folderTreeRootPaths.contains(url.standardizedFileURL.path)
    }

    func moveFolderTreeRoot(_ url: URL, by offset: Int) {
        let path = url.standardizedFileURL.path
        guard let index = folderTreeRootPaths.firstIndex(of: path) else { return }
        let targetIndex = index + offset
        guard targetIndex >= 0 && targetIndex < folderTreeRootPaths.count else { return }
        let item = folderTreeRootPaths.remove(at: index)
        folderTreeRootPaths.insert(item, at: targetIndex)
    }

    func resetFolderTreeRoots() {
        folderTreeRootPaths = Self.defaultFolderTreeRoots()
    }
}
