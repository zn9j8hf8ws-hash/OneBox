import AppKit
import Combine
import Foundation

@MainActor
final class HistoryViewModel: ObservableObject {
    private static let lastModeKey = "lastLibraryMode"

    @Published private(set) var items: [ClipItem] = []
    @Published var searchText = "" {
        didSet { scheduleReload() }
    }
    @Published var kindFilter: ClipFilter = .all {
        didSet {
            guard oldValue != kindFilter else { return }
            reload()
        }
    }
    @Published var selectedID: Int64?
    @Published var selectedClipIDs: Set<Int64> = []
    @Published private(set) var totalCount = 0
    @Published private(set) var downloads: [DownloadItem] = []
    @Published var selectedDownloadID: Int64?
    @Published var selectedDownloadIDs: Set<Int64> = []
    @Published private(set) var downloadTotalCount = 0
    @Published private(set) var missingDownloadIDs: Set<Int64> = []
    @Published var mode: LibraryMode = .clipboard {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.lastModeKey)
            selectedID = nil
            selectedClipIDs = []
            selectedDownloadID = nil
            selectedDownloadIDs = []
            reload()
        }
    }
    @Published private(set) var openGeneration = 0
    @Published private(set) var errorMessage: String?
    @Published private(set) var snippets: [Snippet] = []

    let database: ClipDatabase
    let imageStore: ImageStore
    var onActivate: ((ClipItem, Bool) -> Void)?
    var onPasteSnippet: ((String) -> Void)?
    var onShare: ((ClipItem) -> Void)?
    var onQuickLook: (([URL]) -> Void)?
    var onCopyClips: (([ClipItem]) -> Void)?
    var onWarning: ((String) -> Void)?

    private var pendingReload: DispatchWorkItem?

    init(database: ClipDatabase, imageStore: ImageStore) {
        self.database = database
        self.imageStore = imageStore
        let savedMode = UserDefaults.standard.string(forKey: Self.lastModeKey)
            .flatMap(LibraryMode.init(rawValue:)) ?? .clipboard
        _mode = Published(initialValue: savedMode)
    }

    var selectedItem: ClipItem? {
        guard let selectedID else { return nil }
        return items.first(where: { $0.id == selectedID })
    }

    func open() {
        pendingReload?.cancel()
        searchText = ""
        pendingReload?.cancel()
        reload()
        selectedID = nil
        selectedClipIDs = []
        selectedDownloadID = nil
        selectedDownloadIDs = []
        openGeneration += 1
    }

    func reload() {
        switch mode {
        case .clipboard:
            reloadClipboard()
        case .downloads:
            reloadDownloads()
        }
    }

    func reloadAll() {
        reloadClipboard()
        reloadDownloads()
    }

    private func reloadClipboard() {
        pendingReload?.cancel()
        do {
            items = try database.fetch(search: searchText, kinds: kindFilter.kinds)
            if !(UserDefaults.standard.object(forKey: "sortNewestFirst") as? Bool ?? true) {
                items.sort { left, right in
                    if left.isPinned != right.isPinned { return left.isPinned }
                    return left.createdAt < right.createdAt
                }
            }
            totalCount = try database.count()
            errorMessage = nil
            if let selectedID, !items.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
            let existingIDs = Set(items.map(\.id))
            selectedClipIDs.formIntersection(existingIDs)
            if let selectedID, !selectedClipIDs.contains(selectedID) {
                self.selectedID = selectedClipIDs.first
            } else if selectedID == nil {
                self.selectedID = selectedClipIDs.first
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadDownloads() {
        pendingReload?.cancel()
        do {
            downloads = try database.fetchDownloads(search: searchText)
            if !(UserDefaults.standard.object(forKey: "sortNewestFirst") as? Bool ?? true) {
                downloads.sort { left, right in
                    if left.isPinned != right.isPinned { return left.isPinned }
                    return left.modifiedAt < right.modifiedAt
                }
            }
            downloadTotalCount = try database.downloadCount()
            errorMessage = nil
            if let selectedDownloadID, !downloads.contains(where: { $0.id == selectedDownloadID }) {
                self.selectedDownloadID = nil
            }
            let existingIDs = Set(downloads.map(\.id))
            selectedDownloadIDs.formIntersection(existingIDs)
            if let selectedDownloadID, !selectedDownloadIDs.contains(selectedDownloadID) {
                self.selectedDownloadID = selectedDownloadIDs.first
            } else if selectedDownloadID == nil {
                self.selectedDownloadID = selectedDownloadIDs.first
            }
            refreshMissingDownloads(for: downloads)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func moveSelection(by delta: Int) {
        switch mode {
        case .clipboard:
            guard !items.isEmpty else { return }
            let current = items.firstIndex(where: { $0.id == selectedID })
            let next = current.map { min(max(0, $0 + delta), items.count - 1) }
                ?? (delta < 0 ? items.count - 1 : 0)
            selectedID = items[next].id
            selectedClipIDs = [items[next].id]
        case .downloads:
            guard !downloads.isEmpty else { return }
            let current = downloads.firstIndex(where: { $0.id == selectedDownloadID })
            let next = current.map { min(max(0, $0 + delta), downloads.count - 1) }
                ?? (delta < 0 ? downloads.count - 1 : 0)
            selectedDownloadID = downloads[next].id
            selectedDownloadIDs = [downloads[next].id]
        }
    }

    func activateSelected(plainText: Bool = false) {
        switch mode {
        case .clipboard:
            guard let selectedItem else { return }
            activate(selectedItem, plainText: plainText)
        case .downloads:
            guard let selectedDownload else { return }
            openDownload(selectedDownload)
        }
    }

    func activate(_ item: ClipItem, plainText: Bool = false) {
        if UserDefaults.standard.object(forKey: "moveToTopAfterPaste") as? Bool ?? true {
            try? database.touch(id: item.id)
        }
        onActivate?(item, plainText)
        reload()
    }

    func togglePin(_ item: ClipItem) {
        do {
            try database.setPinned(id: item.id, pinned: !item.isPinned)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var selectedClips: [ClipItem] {
        let selected = items.filter { selectedClipIDs.contains($0.id) }
        if selected.isEmpty, let selectedItem { return [selectedItem] }
        return selected
    }

    func selectClip(_ id: Int64, extending: Bool) {
        if extending {
            if selectedClipIDs.contains(id) {
                selectedClipIDs.remove(id)
                if selectedID == id { selectedID = selectedClipIDs.first }
            } else {
                selectedClipIDs.insert(id)
                selectedID = id
            }
        } else {
            selectedID = id
            selectedClipIDs = [id]
        }
    }

    func selectAllClips() {
        selectedClipIDs = Set(items.map(\.id))
        selectedID = items.first?.id
    }

    func selectClips(ids: Set<Int64>) {
        guard !ids.isEmpty else { return }
        selectedClipIDs = ids
        selectedID = items.first(where: { ids.contains($0.id) })?.id
    }

    func copySelectedClips() {
        let clips = selectedClips
        guard !clips.isEmpty else { return }
        onCopyClips?(clips)
    }

    func delete(_ item: ClipItem) {
        do {
            if let removed = try database.delete(id: item.id) {
                imageStore.removeAssets(for: [removed])
            }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateText(_ item: ClipItem, text: String) {
        guard item.kind == .text || item.kind == .url || item.kind == .richText else { return }
        do {
            try database.updateText(id: item.id, text: text, kind: item.kind)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearAll() {
        do {
            let removed = try database.clearAll()
            imageStore.removeAssets(for: removed)
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var selectedDownload: DownloadItem? {
        guard let selectedDownloadID else { return nil }
        return downloads.first(where: { $0.id == selectedDownloadID })
    }

    var selectedDownloads: [DownloadItem] {
        let items = downloads.filter { selectedDownloadIDs.contains($0.id) }
        if items.isEmpty, let selectedDownload { return [selectedDownload] }
        return items
    }

    var hasMissingDownloads: Bool {
        !missingDownloadIDs.isEmpty
    }

    var downloadGroups: [DownloadHourGroup] {
        let pinned = downloads.filter(\.isPinned)
        let unpinned = downloads.filter { !$0.isPinned }
        let calendar = Calendar.current
        let newestFirst = UserDefaults.standard.object(forKey: "sortNewestFirst") as? Bool ?? true
        let grouped = Dictionary(grouping: unpinned) { item in
            calendar.dateInterval(of: .hour, for: item.modifiedAt)?.start ?? item.modifiedAt
        }
        let keys = grouped.keys.sorted { newestFirst ? $0 > $1 : $0 < $1 }
        let hourFormatter = { (date: Date) -> String in
            let hour = calendar.component(.hour, from: date)
            let clock = String(format: "%02d:00", hour)
            if calendar.isDateInToday(date) { return "今天 \(clock)" }
            if calendar.isDateInYesterday(date) { return "昨天 \(clock)" }
            let month = calendar.component(.month, from: date)
            let day = calendar.component(.day, from: date)
            return "\(month)月\(day)日 \(clock)"
        }

        var result: [DownloadHourGroup] = []
        if !pinned.isEmpty {
            result.append(DownloadHourGroup(id: "pinned", title: "置顶", items: pinned))
        }
        for key in keys {
            let items = (grouped[key] ?? []).sorted {
                newestFirst ? $0.modifiedAt > $1.modifiedAt : $0.modifiedAt < $1.modifiedAt
            }
            result.append(DownloadHourGroup(
                id: "hour-\(key.timeIntervalSince1970)",
                title: hourFormatter(key),
                items: items
            ))
        }
        return result
    }

    func selectDownload(_ id: Int64, extending: Bool) {
        if extending {
            toggleDownloadSelection(id)
        } else {
            selectedDownloadID = id
            selectedDownloadIDs = [id]
        }
    }

    func toggleDownloadSelection(_ id: Int64) {
        if selectedDownloadIDs.contains(id) {
            selectedDownloadIDs.remove(id)
            if selectedDownloadID == id {
                selectedDownloadID = selectedDownloadIDs.first
            }
        } else {
            selectedDownloadIDs.insert(id)
            selectedDownloadID = id
        }
    }

    func selectAllDownloads() {
        selectedDownloadIDs = Set(downloads.map(\.id))
        selectedDownloadID = downloads.first?.id
    }

    func selectDownloads(ids: Set<Int64>) {
        guard !ids.isEmpty else { return }
        selectedDownloadIDs = ids
        selectedDownloadID = downloads.first(where: { ids.contains($0.id) })?.id
    }

    func copySelectedDownloads() {
        let selected = selectedDownloads
        let available = selected.filter { !missingDownloadIDs.contains($0.id) }
        let missingCount = selected.count - available.count
        let urls = available.map { URL(fileURLWithPath: $0.filePath) as NSURL }
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls)
        if missingCount > 0 {
            onWarning?("\(missingCount) 个文件已丢失，未复制")
        }
    }

    func previewSelectedDownloads() {
        let urls = selectedDownloads
            .filter { !missingDownloadIDs.contains($0.id) }
            .map { URL(fileURLWithPath: $0.filePath) }
        guard !urls.isEmpty else { return }
        onQuickLook?(urls)
    }

    func openDownload(_ item: DownloadItem) {
        NSWorkspace.shared.open(URL(fileURLWithPath: item.filePath))
    }

    func revealDownload(_ item: DownloadItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.filePath)])
    }

    func copyDownloadPath(_ item: DownloadItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(item.filePath, forType: .string)
    }

    func removeDownload(_ item: DownloadItem) {
        do {
            try database.deleteDownload(id: item.id)
            reloadDownloads()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeDownloads(_ items: [DownloadItem]) {
        let ids = Set(items.map(\.id))
        guard !ids.isEmpty else { return }
        do {
            try database.deleteDownloads(ids: ids)
            reloadDownloads()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleDownloadPin(_ item: DownloadItem) {
        do {
            try database.setDownloadPinned(id: item.id, pinned: !item.isPinned)
            reloadDownloads()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearDownloads() {
        do {
            try database.clearDownloads()
            reloadDownloads()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearMissingDownloads() {
        do {
            for item in downloads where missingDownloadIDs.contains(item.id) {
                try database.deleteDownload(id: item.id)
            }
            reloadDownloads()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshMissingDownloads(for items: [DownloadItem]) {
        let snapshot = items
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let missing = Set(snapshot.filter {
                !FileManager.default.fileExists(atPath: $0.filePath)
            }.map(\.id))
            DispatchQueue.main.async {
                guard let self,
                      self.downloads.map(\.id) == snapshot.map(\.id) else { return }
                self.missingDownloadIDs = missing
            }
        }
    }

    func deleteSelected() {
        switch mode {
        case .clipboard:
            let ids = Set(selectedClips.map(\.id))
            guard !ids.isEmpty else { return }
            do {
                let removed = try database.delete(ids: ids)
                imageStore.removeAssets(for: removed)
                reload()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .downloads:
            removeDownloads(selectedDownloads)
        }
    }

    func selectAllInCurrentMode() {
        if mode == .downloads {
            selectAllDownloads()
        } else {
            selectAllClips()
        }
    }

    func copySelection() {
        if mode == .downloads {
            copySelectedDownloads()
        } else {
            copySelectedClips()
        }
    }

    func copy(_ item: ClipItem) {
        onCopyClips?([item])
    }

    @discardableResult
    func clearSelectionIfNeeded() -> Bool {
        let hasSelection = mode == .clipboard
            ? !selectedClipIDs.isEmpty
            : !selectedDownloadIDs.isEmpty
        guard hasSelection else { return false }
        clearSelection()
        return true
    }

    func clearSelection() {
        selectedID = nil
        selectedClipIDs.removeAll()
        selectedDownloadID = nil
        selectedDownloadIDs.removeAll()
    }

    func loadSnippets() {
        do {
            snippets = try database.fetchSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addSnippet(title: String, content: String, group: String = "") {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            _ = try database.addSnippet(title: title, content: trimmed, group: group)
            loadSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updateSnippet(_ snippet: Snippet, title: String, content: String, group: String = "") {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try database.updateSnippet(id: snippet.id, title: title, content: trimmed, group: group)
            loadSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteSnippet(_ snippet: Snippet) {
        do {
            try database.deleteSnippet(id: snippet.id)
            loadSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func pasteSnippet(_ snippet: Snippet) {
        onPasteSnippet?(snippet.content)
    }

    /// 把某条拖到目标条目前面；跨分组拖动时同时改分组。
    func moveSnippet(id: Int64, before targetID: Int64) {
        guard id != targetID,
              let moving = snippets.first(where: { $0.id == id }),
              let target = snippets.first(where: { $0.id == targetID }) else { return }
        do {
            if moving.groupName != target.groupName {
                try database.moveSnippet(id: id, toGroup: target.groupName)
            }
            var ids = snippets
                .filter { $0.groupName == target.groupName && $0.id != id }
                .map(\.id)
            let insertAt = ids.firstIndex(of: targetID) ?? ids.count
            ids.insert(id, at: insertAt)
            try database.updateSnippetOrder(ids)
            loadSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 拖到组末尾：移到该组最后（跨组时同时改分组）
    func moveSnippetToEnd(id: Int64, group: String) {
        guard let moving = snippets.first(where: { $0.id == id }) else { return }
        do {
            if moving.groupName != group {
                try database.moveSnippet(id: id, toGroup: group)
            }
            var ids = snippets
                .filter { $0.groupName == group && $0.id != id }
                .map(\.id)
            ids.append(id)
            try database.updateSnippetOrder(ids)
            loadSnippets()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func copySnippet(_ snippet: Snippet) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(snippet.content, forType: .string)
    }

    func share(_ item: ClipItem) {
        onShare?(item)
    }

    private func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }
}
