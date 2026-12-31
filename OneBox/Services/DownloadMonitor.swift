import Foundation

final class DownloadMonitor {
    var onReady: ((URL) -> Void)?

    private struct Candidate {
        var key: String
        var firstSeen: Date
    }

    private let queue = DispatchQueue(label: "OneBox.DownloadMonitor", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var currentPath: String?
    private var recursive = false
    /// 路径 -> 上次已处理时的「大小|修改时间」，按路径记账：文件被删或改名后会清掉，重新下载同名文件能再次触发
    private var snapshot: [String: String] = [:]
    private var candidates: [String: Candidate] = [:]
    private var configuredEnabled = false
    private var configuredPath: String?
    private var configuredRecursive = false
    private let temporaryExtensions: Set<String> = [
        "crdownload", "download", "part", "tmp", "opdownload", "aria2", "partial"
    ]

    func start() {
        reloadConfiguration()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        queue.async { [weak self] in
            self?.snapshot.removeAll()
            self?.candidates.removeAll()
            self?.currentPath = nil
        }
    }

    func reloadConfiguration() {
        let defaults = UserDefaults.standard
        let enabled = defaults.bool(forKey: "downloadMonitorEnabled")
        let path = defaults.string(forKey: "downloadFolderPath") ?? ""
        let recursive = defaults.bool(forKey: "downloadRecursive")
        if enabled == configuredEnabled,
           path == configuredPath,
           recursive == configuredRecursive,
           enabled ? timer != nil : timer == nil {
            return
        }

        stop()
        configuredEnabled = enabled
        configuredPath = path
        configuredRecursive = recursive
        guard enabled, !path.isEmpty else { return }

        let directory = URL(fileURLWithPath: path, isDirectory: true)
        queue.async { [weak self] in
            guard let self,
                  FileManager.default.fileExists(atPath: path) else {
                return
            }
            self.currentPath = path
            self.recursive = recursive
            self.snapshot = self.snapshotMap(for: self.files(in: directory))
            self.candidates.removeAll()
        }

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.8, repeating: 0.8, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            self?.scan()
        }
        self.timer = timer
        timer.resume()
    }

    func importExistingFiles() {
        let defaults = UserDefaults.standard
        let path = defaults.string(forKey: "downloadFolderPath") ?? ""
        let recursive = defaults.bool(forKey: "downloadRecursive")
        guard !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        queue.async { [weak self] in
            guard let self else { return }
            self.recursive = recursive
            let files = self.files(in: directory).filter { !self.isTemporary($0) }
            self.snapshot = self.snapshotMap(for: files)
            self.candidates.removeAll()
            let callback = self.onReady
            for file in files {
                DispatchQueue.main.async {
                    callback?(file)
                }
            }
        }
    }

    private func scan() {
        guard let currentPath else { return }
        let directory = URL(fileURLWithPath: currentPath, isDirectory: true)
        let files = files(in: directory)
        let currentPaths = Set(files.map(\.path))

        for file in files {
            guard !isTemporary(file), let key = fileKey(for: file) else { continue }
            if snapshot[file.path] == key {
                candidates.removeValue(forKey: file.path)
                continue
            }

            if let candidate = candidates[file.path] {
                if candidate.key == key {
                    if Date().timeIntervalSince(candidate.firstSeen) >= 1.5 {
                        snapshot[file.path] = key
                        candidates.removeValue(forKey: file.path)
                        let callback = onReady
                        DispatchQueue.main.async {
                            callback?(file)
                        }
                    }
                } else {
                    candidates[file.path] = Candidate(key: key, firstSeen: Date())
                }
            } else {
                candidates[file.path] = Candidate(key: key, firstSeen: Date())
            }
        }

        candidates = candidates.filter { currentPaths.contains($0.key) }
        // 已经不在下载目录里的文件从快照中删掉，这样以后重新下载同名文件能再次被识别
        snapshot = snapshot.filter { currentPaths.contains($0.key) }
    }

    private func snapshotMap(for files: [URL]) -> [String: String] {
        var result: [String: String] = [:]
        for file in files where !isTemporary(file) {
            if let key = fileKey(for: file) { result[file.path] = key }
        }
        return result
    }

    private func files(in directory: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let urls: [URL]
        if recursive {
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { return [] }
            var collected: [URL] = []
            while let url = enumerator.nextObject() as? URL {
                collected.append(url)
            }
            urls = collected
        } else {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { return [] }
            urls = contents
        }
        return urls.filter { url in
            (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
    }

    private func fileKey(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return nil
        }
        let size = values.fileSize ?? 0
        let modified = values.contentModificationDate?.timeIntervalSince1970 ?? 0
        return "\(url.path)|\(size)|\(modified)"
    }

    private func isTemporary(_ url: URL) -> Bool {
        temporaryExtensions.contains(url.pathExtension.lowercased())
    }
}
