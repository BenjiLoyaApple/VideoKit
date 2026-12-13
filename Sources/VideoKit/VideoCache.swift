import CryptoKit
import Foundation

@MainActor
public enum VideoCache {
    public static var sizeLimit = 150_000_000
    public static var session = URLSession.shared
    public static var cacheKey: @MainActor (URL) -> String = { $0.absoluteString }
    private static var inFlight: [String: Task<URL, any Error>] = [:]

    public static func file(for url: URL) async throws -> URL {
        if let cached = cachedFile(for: url) {
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: cached.path)
            return cached
        }
        let key = cacheKey(url)
        let destination = destination(for: key, pathExtension: url.pathExtension)
        let task = inFlight[key] ?? {
            let created = Task { [session, sizeLimit] in
                try await download(url, to: destination, session: session, sizeLimit: sizeLimit)
            }
            inFlight[key] = created
            return created
        }()
        defer {
            if inFlight[key] == task {
                inFlight[key] = nil
            }
        }
        return try await task.value
    }

    public static func prefetch(_ urls: [URL]) {
        let remote = urls.filter { !$0.isFileURL }
        guard !remote.isEmpty else { return }
        Task {
            for url in remote {
                _ = try? await file(for: url)
            }
        }
    }

    public static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func cachedFile(for url: URL) -> URL? {
        guard !url.isFileURL else { return url }
        let destination = destination(for: cacheKey(url), pathExtension: url.pathExtension)
        return FileManager.default.fileExists(atPath: destination.path) ? destination : nil
    }

    // MARK: - Download
    @concurrent
    nonisolated private static func download(_ url: URL, to destination: URL, session: URLSession, sizeLimit: Int) async throws -> URL {
        let (temporaryURL, response) = try await session.download(from: url)
        guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw VideoError.downloadFailed(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        trimCache(keeping: destination, sizeLimit: sizeLimit)
        return destination
    }

    // MARK: - Files
    nonisolated private static let directory: URL = {
        let url = URL.cachesDirectory.appending(path: "VideoCache", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    nonisolated private static func destination(for key: String, pathExtension: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name).appendingPathExtension(pathExtension.isEmpty ? "mp4" : pathExtension)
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
