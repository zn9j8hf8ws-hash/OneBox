import Foundation

final class SequentialPasteQueue {
    private var ids: [Int64] = []
    private var lastActionWasPaste = false

    func record(_ id: Int64) {
        if lastActionWasPaste {
            ids.removeAll()
            lastActionWasPaste = false
        }
        ids.append(id)
    }

    func next() -> Int64? {
        guard !ids.isEmpty else { return nil }
        lastActionWasPaste = true
        return ids.removeFirst()
    }

    func reset() {
        ids.removeAll()
        lastActionWasPaste = false
    }
}
