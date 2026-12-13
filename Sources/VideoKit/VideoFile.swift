import AVFoundation
import UniformTypeIdentifiers

public nonisolated enum VideoFile {
    @concurrent
    public static func compress(
        _ source: URL,
        maxFileSize: Int,
        includesAudio: Bool = false,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let outputs = try await withThrowingTaskGroup(of: URL?.self) { group in
            group.addTask {
                let composition = try await makeComposition(of: source, includesAudio: includesAudio)
                return try await export(composition, preset: AVAssetExportPresetHEVC1920x1080, onProgress: onProgress)
            }
            group.addTask {
                let composition = try await makeComposition(of: source, includesAudio: includesAudio)
                guard await AVAssetExportSession.compatibility(
                    ofExportPreset: AVAssetExportPresetPassthrough,
                    with: composition,
                    outputFileType: .mp4
                ) else { return nil }
                return try await export(composition, preset: AVAssetExportPresetPassthrough)
            }
            var outputs: [URL] = []
            do {
                for try await output in group {
                    if let output {
                        outputs.append(output)
                    }
                }
            } catch {
                for output in outputs {
                    try? FileManager.default.removeItem(at: output)
                }
                throw error
            }
            return outputs
        }

        let sized = outputs.map { (url: $0, size: (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max) }
        guard let smallest = sized.min(by: { $0.size < $1.size }) else { throw VideoError.loadFailed }
        for output in sized where output.url != smallest.url {
            try? FileManager.default.removeItem(at: output.url)
        }
        guard smallest.size <= maxFileSize else {
            try? FileManager.default.removeItem(at: smallest.url)
            throw VideoError.tooLarge(maxFileSize: maxFileSize)
        }
        return smallest.url
    }

    @concurrent
    public static func poster(of video: URL, at time: CMTime = .zero) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: time).image
    }

    public static func temporaryCopy(of url: URL) throws -> URL {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension(url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    public static func isVideo(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }

    private static func makeComposition(of source: URL, includesAudio: Bool) async throws -> AVMutableComposition {
        let asset = AVURLAsset(url: source)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoError.loadFailed
        }
        let range = CMTimeRange(start: .zero, duration: try await asset.load(.duration))

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw VideoError.loadFailed
        }
        try track.insertTimeRange(range, of: videoTrack, at: .zero)
        track.preferredTransform = try await videoTrack.load(.preferredTransform)
        if includesAudio {
            for audioTrack in try await asset.loadTracks(withMediaType: .audio) {
                try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
                    .insertTimeRange(range, of: audioTrack, at: .zero)
            }
        }
        return composition
    }

    private static func export(
        _ composition: AVComposition,
        preset: String,
        onProgress: (@MainActor @Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard let session = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw VideoError.loadFailed
        }
        let output = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("mp4")
        guard let onProgress else {
            try await session.export(to: output, as: .mp4)
            return output
        }
        let states = session.states(updateInterval: 0.2)
        let observer = Task {
            for await state in states {
                if case .exporting(let progress) = state {
                    await onProgress(progress.fractionCompleted)
                }
            }
        }
        defer { observer.cancel() }
        try await session.export(to: output, as: .mp4)
        await onProgress(1)
        return output
    }
}

public nonisolated enum VideoError: LocalizedError {
    case loadFailed
    case tooLarge(maxFileSize: Int)

    public var errorDescription: String? {
        switch self {
        case .loadFailed:
            String(localized: "Failed to load the selected video.")
        case .tooLarge(let maxFileSize):
            String(localized: "The video is larger than \(maxFileSize.formatted(.byteCount(style: .file))).")
        }
    }
}
