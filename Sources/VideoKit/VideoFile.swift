import AVFoundation
import UniformTypeIdentifiers

public nonisolated enum VideoFile {
    @concurrent
    public static func compress(
        _ source: URL,
        maxFileSize: Int,
        maxResolution: VideoResolution = .hd1080,
        includesAudio: Bool = true,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let composition = try await makeComposition(of: source, includesAudio: includesAudio)
        if try await fits(composition, within: maxResolution),
           await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough, with: composition, outputFileType: .mp4) {
            let copy = try await export(composition, preset: AVAssetExportPresetPassthrough)
            if fileSize(of: copy) <= maxFileSize {
                await onProgress(1)
                return copy
            }
            try? FileManager.default.removeItem(at: copy)
        }
        let compressed = try await export(composition, preset: maxResolution.preset, onProgress: onProgress)
        guard fileSize(of: compressed) <= maxFileSize else {
            try? FileManager.default.removeItem(at: compressed)
            throw VideoError.tooLarge(maxFileSize: maxFileSize)
        }
        return compressed
    }

    private static func fits(_ composition: AVComposition, within resolution: VideoResolution) async throws -> Bool {
        guard let track = try await composition.loadTracks(withMediaType: .video).first else { return false }
        let size = try await track.load(.naturalSize).applying(try await track.load(.preferredTransform))
        return max(abs(size.width), abs(size.height)) <= resolution.longSide
    }

    private static func fileSize(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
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

public nonisolated enum VideoResolution: Sendable {
    case hd720
    case hd1080
    case uhd4K

    var preset: String {
        switch self {
        case .hd720: AVAssetExportPreset1280x720
        case .hd1080: AVAssetExportPresetHEVC1920x1080
        case .uhd4K: AVAssetExportPresetHEVC3840x2160
        }
    }

    var longSide: CGFloat {
        switch self {
        case .hd720: 1280
        case .hd1080: 1920
        case .uhd4K: 3840
        }
    }
}

public nonisolated enum VideoError: LocalizedError, Equatable {
    case loadFailed
    case tooLarge(maxFileSize: Int)
    case downloadFailed

    public var errorDescription: String? {
        switch self {
        case .loadFailed:
            String(localized: "Failed to load the selected video.", bundle: .module)
        case .tooLarge(let maxFileSize):
            String(localized: "The video is larger than \(maxFileSize.formatted(.byteCount(style: .file))).", bundle: .module)
        case .downloadFailed:
            String(localized: "The video couldn't be downloaded.", bundle: .module)
        }
    }
}
