import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

final class PasteboardService {
    private let imageStore: ImageStore

    init(imageStore: ImageStore) {
        self.imageStore = imageStore
    }

    func write(_ item: ClipItem, plainText: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        switch item.kind {
        case .text, .url:
            pasteboard.setString(fullText(for: item), forType: .string)
        case .richText:
            if !plainText, let data = imageStore.data(path: item.rtfPath) {
                pasteboard.setData(data, forType: .rtf)
            }
            pasteboard.setString(item.text, forType: .string)
        case .image:
            if let image = imageStore.loadImage(path: item.imagePath),
               let tiff = image.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
                if let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    pasteboard.setData(png, forType: .png)
                }
            }
        case .file:
            let urls = item.filePaths.map { URL(fileURLWithPath: $0) as NSURL }
            pasteboard.writeObjects(urls)
        }
    }

    func write(_ items: [ClipItem], plainText: Bool) {
        guard items.count > 1 else {
            if let item = items.first { write(item, plainText: plainText) }
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var objects: [NSPasteboardWriting] = []
        for item in items {
            switch item.kind {
            case .text, .url:
                objects.append(fullText(for: item) as NSString)
            case .richText:
                if !plainText,
                   let data = imageStore.data(path: item.rtfPath),
                   let attributed = NSAttributedString(rtf: data, documentAttributes: nil) {
                    objects.append(attributed)
                } else {
                    objects.append(item.text as NSString)
                }
            case .image:
                if let image = imageStore.loadImage(path: item.imagePath) {
                    objects.append(image)
                }
            case .file:
                objects.append(contentsOf: item.filePaths.map { URL(fileURLWithPath: $0) as NSURL })
            }
        }
        if !objects.isEmpty {
            pasteboard.writeObjects(objects)
        }
    }

    func paste(into app: NSRunningApplication?) {
        guard AXIsProcessTrusted() else { return }
        app?.activate(options: [.activateIgnoringOtherApps])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let source = CGEventSource(stateID: .hidSystemState)
            let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            down?.flags = .maskCommand
            up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    func requestAccessibilityIfNeeded() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    private func fullText(for item: ClipItem) -> String {
        if let path = item.textPath,
           let data = imageStore.data(path: path),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return item.text
    }
}
