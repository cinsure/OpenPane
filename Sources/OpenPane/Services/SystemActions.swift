import Foundation
import AppKit

enum SystemActions {
    static func openItem(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func openItem(_ url: URL, withApplication appURL: URL) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config)
    }

    static func applications(for url: URL) -> [URL] {
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
        var seen = Set<String>()
        return apps.filter { appURL in
            let name = appURL.deletingPathExtension().lastPathComponent
            return seen.insert(name).inserted
        }.sorted {
            $0.deletingPathExtension().lastPathComponent.localizedStandardCompare(
                $1.deletingPathExtension().lastPathComponent
            ) == .orderedAscending
        }
    }

    static func revealInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func copyPaths(_ urls: [URL]) {
        let text = urls.map(\.path).joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    static func copyNames(_ urls: [URL]) {
        let text = urls.map(\.lastPathComponent).joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    static func openInTerminal(directory: URL) {
        let fm = FileManager.default
        let targetDir: URL
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: directory.path, isDirectory: &isDir), !isDir.boolValue {
            targetDir = directory.deletingLastPathComponent()
        } else {
            targetDir = directory
        }

        // Prefer popular modern terminals if installed, fallback to built-in Terminal.app
        let preferredBundleIDs = [
            "com.mitchellh.ghostty",
            "dev.warp.Warp-Stable",
            "com.googlecode.iterm2",
            "com.apple.Terminal"
        ]

        let config = NSWorkspace.OpenConfiguration()
        for bundleID in preferredBundleIDs {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.open([targetDir], withApplicationAt: appURL, configuration: config)
                return
            }
        }
        NSWorkspace.shared.open(targetDir)
    }

    static func ejectVolume(_ url: URL) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
    }
}
