import CryptoKit
import Foundation

@MainActor
public enum VideoCache {
    public static var sizeLimit = 150_000_000
    private static var inFlight: [URL: Task<URL?, Never>] = [:]

    public static func file(for url: URL) async -> URL? {
        guard !url.isFileURL else { return url }
        let destination = destination(for: url)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: destination.path)
            return destination
        }
        let task = inFlight[url] ?? {
            let created = Task { [sizeLimit] in await download(url, to: destination, sizeLimit: sizeLimit) }
            inFlight[url] = created
            return created
        }()
        let file = await task.value
        if inFlight[url] == task {
            inFlight[url] = nil
        }
        return file
    }

    public static func prefetch(_ urls: [URL]) {
        let remote = urls.filter { !$0.isFileURL }
        guard !remote.isEmpty else { return }
        Task {
            for url in remote {
                _ = await file(for: url)
            }
        }
    }

    // MARK: - Download
    @concurrent
    nonisolated private static func download(_ url: URL, to destination: URL, sizeLimit: Int) async -> URL? {
        do {
            let (temporaryURL, response) = try await URLSession.shared.download(from: url)
            guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else {
                try? FileManager.default.removeItem(at: temporaryURL)
                throw URLError(.badServerResponse)
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            trimCache(keeping: destination, sizeLimit: sizeLimit)
            #if DEBUG
            print("[VideoCache] Video downloaded to the cache.")
            #endif
            return destination
        } catch {
            #if DEBUG
            print("[VideoCache] Video download failed: \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    // MARK: - Files
    nonisolated private static let directory: URL = {
        let url = URL.cachesDirectory.appending(path: "VideoCache", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    nonisolated private static func destination(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name).appendingPathExtension(url.pathExtension.isEmpty ? "mp4" : url.pathExtension)
    }

    nonisolated private static func trimCache(keeping kept: URL, sizeLimit: Int) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        let newestFirst = files
            .map { file in (file, try? file.resourceValues(forKeys: Set(keys))) }
            .sorted { ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }
        var total = 0
        for (file, values) in newestFirst {
            total += values?.fileSize ?? 0
            if total > sizeLimit, file.lastPathComponent != kept.lastPathComponent {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}
