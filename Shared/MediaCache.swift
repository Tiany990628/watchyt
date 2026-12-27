import Foundation
import CryptoKit

/// Battery: replay from local cache instead of re-downloading.
/// Progressive MP4 (Douyin/Bilibili/muxed) is stored after first play;
/// HLS segments ride the enlarged URLCache. Caps keep storage bounded.
enum MediaCache {
    #if os(watchOS)
    static let diskCap = 256 * 1024 * 1024
    #else
    static let diskCap = 512 * 1024 * 1024
    #endif
    static let maxFileBytes = 80 * 1024 * 1024

    static func configure() {
        URLCache.shared = URLCache(memoryCapacity: 16 * 1024 * 1024,
                                   diskCapacity: diskCap,
                                   directory: cacheDirectory)
    }

    static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MediaCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func fileURL(for remote: URL) -> URL {
        let digest = SHA256.hash(data: Data(remote.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(name + ".mp4")
    }

    static func cachedFile(for remote: URL) -> URL? {
        let file = fileURL(for: remote)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        // Touch for LRU.
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        return file
    }

    /// Background-store a progressive file for replay. Skips huge files.
    static func storeInBackground(remote: URL, headers: [String: String]) {
        let dest = fileURL(for: remote)
        guard !FileManager.default.fileExists(atPath: dest.path) else { return }
        Task.detached(priority: .background) {
            var request = URLRequest(url: remote)
            headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
            guard let (temp, response) = try? await URLSession.shared.download(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let size = (try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? Int) ?? 0
            guard size > 0, size <= maxFileBytes else { return }
            try? FileManager.default.moveItem(at: temp, to: dest)
            trim()
        }
    }

    static func trim() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: cacheDirectory,
                                                      includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var entries: [(URL, Int, Date)] = files.compactMap {
            guard $0.pathExtension == "mp4",
                  let values = try? $0.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return ($0, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.1 }
        entries.sort { $0.2 < $1.2 }
        for entry in entries where total > diskCap {
            try? fm.removeItem(at: entry.0)
            total -= entry.1
        }
    }
}
