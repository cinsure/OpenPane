import Foundation
import AppKit
import Combine

enum ClipboardOperation {
    case copy
    case cut
}

@MainActor
final class ClipboardService: ObservableObject {
    static let shared = ClipboardService()

    @Published private(set) var items: [URL] = []
    @Published private(set) var operation: ClipboardOperation = .copy

    private var lastChangeCount: Int = -1

    private init() {}

    var cutURLs: Set<URL> {
        guard operation == .cut, NSPasteboard.general.changeCount == lastChangeCount else {
            return []
        }
        return Set(items.map(\.standardizedFileURL))
    }

    var hasPasteableItems: Bool {
        !effectivePastePayload().urls.isEmpty
    }

    func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        writeToSystemPasteboard(urls)
        self.items = urls
        self.operation = .copy
    }

    func cut(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        writeToSystemPasteboard(urls)
        self.items = urls
        self.operation = .cut
    }

    func clearCutIfNeeded() {
        if operation == .cut {
            items = []
            operation = .copy
        }
    }

    func clear() {
        items = []
        operation = .copy
    }

    /// Reads either internal Cut/Copy payload or external Finder NSPasteboard file URLs.
    func effectivePastePayload() -> (urls: [URL], operation: ClipboardOperation) {
        let pb = NSPasteboard.general
        if pb.changeCount == lastChangeCount && !items.isEmpty {
            let existing = items.filter { FileManager.default.fileExists(atPath: $0.path) }
            return (existing, operation)
        }

        // Fallback: user copied files in Finder or another app
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return (urls, .copy)
        }
        return ([], .copy)
    }

    private func writeToSystemPasteboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        lastChangeCount = pb.changeCount
    }
}
