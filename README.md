# OneBox

OneBox is a local-first macOS clipboard history app built with SwiftUI and AppKit.

## Current scope

- Clipboard capture for text, rich text, images, URLs, and files
- Searchable history with type filters, pinning, editing, and deletion
- Natural-day retention
- Global `Option+F` shortcut and `Option+Shift+V` sequential paste
- Menu bar app with a floating glass window
- Jelly capsule feedback after copying
- Snippets, sharing, scroll-to-top, edge docking, and window pinning
- Accent colors and adjustable glass opacity, highlight, and refraction
- Launch at login, silent start, hidden menu bar icon, and Dock visibility toggle
- Download folder monitoring with a separate download list
- Quick Look preview for download files
- Finder-style icon grid for downloads
- Download multi-selection with Cmd+A, Cmd+C, Space preview, and batch removal
- Basic drag-out for download files and clipboard rows
- Single-click copy/paste behavior for clipboard items, matching the original TieZ flow
- Editable global and sequential-paste shortcuts
- Marquee selection, sort direction, group visibility, and recursive download monitoring
- Download favorites, invalid-download cleanup, and full-screen window level option
- Auto-hide on focus loss with global-shortcut recall

## Not yet ported

- Native file-promise drag sessions and drag-success animation
- Collapsible vertical groups (the current UI uses segmented group switching)

## Build

```sh
xcodegen generate
xcodebuild -project OneBox.xcodeproj -scheme OneBox -configuration Debug build
```

## License

GPL-3.0. See `LICENSE`.
