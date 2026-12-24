# OpenPane — Project & Agent Maintenance Guide

## Overview
**OpenPane** is a lightweight, native macOS multi-pane file manager written in Swift (AppKit + SwiftUI) targeting macOS 14.0+, combining QSpace-style multi-pane efficiency with Windows File Explorer ergonomics and native macOS light/dark aesthetics.

## Architecture
```
Sources/OpenPane/
├── App/
│   ├── OpenPaneApp.swift          # App entry point, WindowGroup, menu bar commands & text-focus-safe shortcuts
│   ├── AppDelegate.swift          # NSApplicationDelegate + QLPreviewPanel responder chain
│   ├── AboutInfo.swift            # Native About panel metadata (author & contact)
│   └── AppSettings.swift          # UserDefaults persistence (layout, sort, sidebar/preview/stash, favorites, presets)
├── Models/
│   ├── FileItem.swift             # File metadata & VolumeInfo models
│   ├── PaneLayout.swift           # Layout modes, view modes, sort fields, new-file templates
│   ├── PaneState.swift            # TabState, PaneController, WorkspaceStore, UndoRecord, ToastMessage
│   └── WorkspacePreset.swift      # Codable saved multi-pane workspace snapshots
├── Services/
│   ├── FileSystemService.swift    # Async directory listing/search, sorting, CRUD file mutations, icon cache
│   ├── ClipboardService.swift     # Windows-style Cut/Copy/Paste synced with NSPasteboard
│   ├── DirectoryWatcher.swift     # DispatchSource real-time folder change watcher (debounced)
│   ├── QuickLookService.swift     # Native QLPreviewPanel coordinator
│   ├── ArchiveService.swift       # ZIP/TAR inspection (no-extract), compression, and extraction
│   ├── BatchRenameService.swift   # 4-mode batch renamer with collision checks & two-phase swap-safe execution
│   └── SystemActions.swift        # Open With, Open in Terminal, Reveal in Finder, Copy Path, Eject Volume
└── Views/
    ├── MainWorkspaceView.swift    # Root layout: Sidebar + MultiPane + PreviewInspector + StashShelf + Toolbar
    ├── Sidebar/SidebarView.swift  # Quick Access, Volumes with capacity bars, lazy-loaded Directory Tree
    ├── Pane/                      # TabBarView, AddressBarView, NativeFileTableView (AppKit), FileGridView, PaneContainerView
    ├── Inspector/PreviewInspectorView.swift  # Live right-hand preview (Image, PDF, Text/Code, Folder, Multi-select)
    └── Components/                # SplitView, BatchRenameSheet, ArchiveBrowserSheet, StashShelfView, QuickInfoSheet, ToastOverlay
```

## Engineering Conventions
- **Zero third-party dependencies** unless strongly justified — prefer Apple native frameworks (`AppKit`, `SwiftUI`, `PDFKit`, `Quartz`, `QuickLookThumbnailing`).
- **System Light/Dark Mode**: Never hardcode light/dark background or text colors; always use semantic colors (`Color(nsColor: .textBackgroundColor)`, `.windowBackgroundColor`, `.controlBackgroundColor`, `.separatorColor`, `.accentColor`, `.primary`, `.secondary`).
- **Concurrency**: UI stores (`WorkspaceStore`, `PaneController`, `AppSettings`, `ClipboardService`) are `@MainActor`. All disk I/O, recursive search, folder size calculation, archive CLI calls, and preview file reads MUST run off the main actor (`Task.detached`).
- **Shortcuts Safety**: Never let global file shortcuts (`⌘C`, `⌘X`, `⌘V`, `⌘Z`, `⌘A`) steal keystrokes while an `NSTextView` / `NSTextField` field editor is first responder.
- **Undoability**: Any destructive or mutating file operation (rename, batch rename, move, copy, create, trash) should push an `UndoRecord` onto `WorkspaceStore.undoStack`.

## Build & Package Commands
```bash
# Run unit tests
swift test

# Build & package macOS .app bundle (Release)
./scripts/build-app.sh release

# Build Debug & run quickly
swift run OpenPane

# Validate bundle
plutil -lint dist/OpenPane.app/Contents/Info.plist
codesign --verify --deep --strict dist/OpenPane.app
```
Note: Inside nested sandboxed environments where SwiftPM's internal `sandbox-exec` cannot nest, pass `SWIFT_BUILD_FLAGS="--disable-sandbox" ./scripts/build-app.sh release`.
