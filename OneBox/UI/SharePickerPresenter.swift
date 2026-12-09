import AppKit

enum SharePickerPresenter {
    private static var activePicker: NSSharingServicePicker?
    private static var activeAnchor: NSView?

    static func show(items: [Any], in window: NSWindow?) {
        guard !items.isEmpty, let window, let contentView = window.contentView else { return }
        activeAnchor?.removeFromSuperview()

        let anchor = NSView(frame: NSRect(x: window.frame.width / 2, y: window.frame.height / 2, width: 1, height: 1))
        contentView.addSubview(anchor)
        activeAnchor = anchor

        let picker = NSSharingServicePicker(items: items)
        activePicker = picker
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }
}
