import AppKit
import Carbon.HIToolbox
import SwiftUI

struct HotKeySpec: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    var display: String {
        var value = ""
        if modifiers & UInt32(controlKey) != 0 { value += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { value += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { value += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { value += "⌘" }
        return value + label
    }

    static var main: HotKeySpec {
        load(prefix: "mainHotKey", fallback: HotKeySpec(
            keyCode: UInt32(kVK_ANSI_F),
            modifiers: UInt32(optionKey),
            label: "F"
        ))
    }

    static var sequential: HotKeySpec {
        load(prefix: "sequentialHotKey", fallback: HotKeySpec(
            keyCode: UInt32(kVK_ANSI_V),
            modifiers: UInt32(optionKey | shiftKey),
            label: "V"
        ))
    }

    static var snippets: HotKeySpec {
        load(prefix: "snippetsHotKey", fallback: HotKeySpec(
            keyCode: UInt32(kVK_ANSI_S),
            modifiers: UInt32(optionKey | shiftKey),
            label: "S"
        ))
    }

    static func from(event: NSEvent) -> HotKeySpec? {
        let modifiers = modifiers(from: event.modifierFlags)
        guard modifiers != 0 else { return nil }
        return HotKeySpec(
            keyCode: UInt32(event.keyCode),
            modifiers: modifiers,
            label: label(for: event.keyCode, characters: event.charactersIgnoringModifiers)
        )
    }

    static func modifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }

    func save(prefix: String) {
        let defaults = UserDefaults.standard
        defaults.set(Int(keyCode), forKey: "\(prefix)Code")
        defaults.set(Int(modifiers), forKey: "\(prefix)Modifiers")
        defaults.set(label, forKey: "\(prefix)Label")
    }

    private static func load(prefix: String, fallback: HotKeySpec) -> HotKeySpec {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "\(prefix)Code") != nil else { return fallback }
        return HotKeySpec(
            keyCode: UInt32(defaults.integer(forKey: "\(prefix)Code")),
            modifiers: UInt32(defaults.integer(forKey: "\(prefix)Modifiers")),
            label: defaults.string(forKey: "\(prefix)Label") ?? fallback.label
        )
    }

    private static func label(for keyCode: UInt16, characters: String?) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        default:
            let value = characters?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return value.isEmpty ? "Key\(keyCode)" : value.uppercased()
        }
    }
}

struct HotKeyRecorderButton: View {
    let display: String
    let onRecord: (HotKeySpec) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button(isRecording ? "请按快捷键…" : display) {
            startRecording()
        }
        .buttonStyle(.bordered)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            guard let spec = HotKeySpec.from(event: event) else {
                NSSound.beep()
                return nil
            }
            onRecord(spec)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
