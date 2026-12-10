import AppKit
import PDFKit
import UniformTypeIdentifiers
import SwiftUI

struct PrintEntry: Identifiable {
    enum Status: Equatable {
        case pending
        case printing
        case done
        case failed
    }

    let id = UUID()
    let url: URL
    let pages: Int?
    let isSupported: Bool
    var selected: Bool
    var status: Status = .pending

    var name: String { url.lastPathComponent }

    var pagesText: String {
        guard let pages else { return "—" }
        return "\(pages) 页"
    }
}

@MainActor
final class PrintModel: ObservableObject {
    @Published var entries: [PrintEntry] = []
    @Published var isPrinting = false
    @Published var skipNextTime = false

    let printerName: String

    init() {
        printerName = NSPrintInfo.shared.printer.name
        skipNextTime = UserDefaults.standard.bool(forKey: "printSkipConfirm")
    }

    var selectedCount: Int {
        entries.filter { $0.selected && $0.isSupported }.count
    }

    var totalPages: Int {
        entries.filter { $0.selected && $0.isSupported }.compactMap(\.pages).reduce(0, +)
    }

    var summary: String {
        let pages = totalPages > 0 ? " · 约 \(totalPages) 页" : ""
        return "共 \(entries.count) 个文件\(pages)"
    }

    func load(urls: [URL]) {
        entries = urls.map { url in
            let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            let ext = url.pathExtension.lowercased()
            let isPDF: Bool = type?.conforms(to: .pdf) ?? (ext == "pdf")
            let isImage: Bool = type?.conforms(to: .image) ?? ["png", "jpg", "jpeg", "heic", "gif", "tiff", "bmp", "webp"].contains(ext)
            var pages: Int?
            if isPDF, let document = PDFDocument(url: url) {
                pages = document.pageCount
            } else if isImage {
                pages = 1
            }
            return PrintEntry(
                url: url,
                pages: pages,
                isSupported: isPDF || isImage,
                selected: isPDF || isImage
            )
        }
    }

    func start() {
        guard !isPrinting else { return }
        let queue = entries.filter { $0.selected && $0.isSupported }
        guard !queue.isEmpty else { return }
        isPrinting = true
        UserDefaults.standard.set(skipNextTime, forKey: "printSkipConfirm")
        advance(queue, index: 0)
    }

    private func advance(_ queue: [PrintEntry], index: Int) {
        guard index < queue.count else {
            isPrinting = false
            return
        }
        let entry = queue[index]
        if let position = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[position].status = .printing
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            let ok = Self.printOne(entry.url)
            guard let self else { return }
            if let position = self.entries.firstIndex(where: { $0.id == entry.id }) {
                self.entries[position].status = ok ? .done : .failed
            }
            self.advance(queue, index: index + 1)
        }
    }

    private static func printOne(_ url: URL) -> Bool {
        if let document = PDFDocument(url: url),
           let operation = document.printOperation(
               for: NSPrintInfo.shared,
               scalingMode: .pageScaleToFit,
               autoRotate: true
           ) {
            operation.showsPrintPanel = false
            operation.showsProgressPanel = false
            return operation.run()
        }
        if let image = NSImage(contentsOf: url) {
            let info = NSPrintInfo.shared
            let bounds = info.imageablePageBounds
            let view = NSImageView(frame: NSRect(origin: .zero, size: bounds.size))
            view.image = image
            view.imageScaling = .scaleProportionallyUpOrDown
            let operation = NSPrintOperation(view: view, printInfo: info)
            operation.showsPrintPanel = false
            operation.showsProgressPanel = false
            return operation.run()
        }
        return false
    }
}

struct PrintConfirmView: View {
    @ObservedObject var model: PrintModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("批量打印")
                    .font(.system(size: 13, weight: .semibold))
                Text(model.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            ScrollView {
                VStack(spacing: 0) {
                    ForEach($model.entries) { $entry in
                        row(entry: $entry)
                        Divider().opacity(0.4)
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 320)

            Divider()

            HStack(spacing: 8) {
                Text("打印机")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text(model.printerName)
                    .font(.system(size: 11))
                Spacer()
                Toggle("下次不再询问", isOn: $model.skipNextTime)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            HStack {
                Spacer()
                Button("取消") { onClose() }
                    .keyboardShortcut(.cancelAction)
                Button(model.isPrinting ? "打印中…" : "打印 \(model.selectedCount) 个") {
                    model.start()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.isPrinting || model.selectedCount == 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(width: 460)
    }

    @ViewBuilder
    private func row(entry: Binding<PrintEntry>) -> some View {
        let value = entry.wrappedValue
        HStack(spacing: 10) {
            Toggle("", isOn: entry.selected)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!value.isSupported || model.isPrinting)

            Image(systemName: value.isSupported ? "doc.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(value.isSupported ? Color.secondary : Color.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(value.name)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(value.isSupported ? value.pagesText : "需要在对应应用中手动打印")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            statusView(value.status)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func statusView(_ status: PrintEntry.Status) -> some View {
        switch status {
        case .pending:
            EmptyView()
        case .printing:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.system(size: 12))
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
                .font(.system(size: 12))
        }
    }
}

@MainActor
final class PrintCoordinator {
    private var window: NSWindow?
    private let model = PrintModel()

    func present(urls: [URL]) {
        model.load(urls: urls)

        if UserDefaults.standard.bool(forKey: "printSkipConfirm") {
            model.skipNextTime = true
            model.start()
            return
        }

        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "批量打印"
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        let hosting = NSHostingView(rootView: PrintConfirmView(model: model) { [weak self] in
            self?.window?.orderOut(nil)
        })
        window?.contentView = hosting
        window?.setContentSize(hosting.fittingSize)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
