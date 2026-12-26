import AppKit

/// Non-hit-testing overlay view that renders a native translucent accent-colored marquee box
/// above table rows or collection grid tiles.
final class MarqueeOverlayView: NSView {
    var selectionRect: NSRect = .zero {
        didSet {
            isHidden = selectionRect.isEmpty
            needsDisplay = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !selectionRect.isEmpty else { return }
        let insetRect = selectionRect.insetBy(dx: 0.5, dy: 0.5)
        guard insetRect.width > 0 && insetRect.height > 0 else { return }

        let path = NSBezierPath(roundedRect: insetRect, xRadius: 3, yRadius: 3)
        NSColor.controlAccentColor.withAlphaComponent(0.14).setFill()
        path.fill()

        NSColor.controlAccentColor.withAlphaComponent(0.75).setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
}

extension NSPasteboard {
    /// Reads dropped or copied file URLs from the pasteboard, always converting macOS
    /// file-reference URLs (`file:///.file/id=...`) back to real standardized filesystem path URLs.
    func readResolvedFileURLs() -> [URL] {
        if let rawURLs = readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !rawURLs.isEmpty {
            return rawURLs.map(\.resolvedFileURL)
        }
        if let items = pasteboardItems {
            var resolved: [URL] = []
            for item in items {
                if let str = item.string(forType: .fileURL),
                   let url = URL(string: str) {
                    resolved.append(url.resolvedFileURL)
                }
            }
            return resolved
        }
        return []
    }
}
