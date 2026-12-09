import Foundation

final class RetentionService {
    var onPurge: (([ClipItem]) -> Void)?
    var onDownloadsPurged: (([DownloadItem]) -> Void)?

    private let database: ClipDatabase
    private let imageStore: ImageStore
    private var timer: Timer?

    init(database: ClipDatabase, imageStore: ImageStore) {
        self.database = database
        self.imageStore = imageStore
    }

    func start() {
        purgeExpired()
        stop()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.purgeExpired()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func purgeExpired() {
        let defaults = UserDefaults.standard
        let days = max(1, defaults.integer(forKey: "retentionDays"))
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let cutoff = calendar.date(byAdding: .day, value: -(days - 1), to: today) else {
            return
        }
        if let removed = try? database.purgeExpired(before: cutoff), !removed.isEmpty {
            imageStore.removeAssets(for: removed)
            onPurge?(removed)
        }

        let downloadDays = max(1, defaults.integer(forKey: "downloadRetentionDays"))
        guard let downloadCutoff = calendar.date(byAdding: .day, value: -(downloadDays - 1), to: today) else {
            return
        }
        if let removedDownloads = try? database.purgeExpiredDownloads(before: downloadCutoff),
           !removedDownloads.isEmpty {
            onDownloadsPurged?(removedDownloads)
        }
    }
}
