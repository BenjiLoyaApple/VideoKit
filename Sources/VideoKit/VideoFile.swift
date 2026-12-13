import AVFoundation
import VideoToolbox
import UniformTypeIdentifiers

/// Prepares a picked video for upload: compression, a poster frame, and file helpers.
public nonisolated enum VideoFile {
    /// Makes the video fit a file size, at the best quality that fits.
    ///
    /// A video that already fits `maxFileSize` and `maxResolution` is copied as it is.
    /// Any other video is re-encoded to HEVC with a bitrate worked out from the limit and its length,
    /// so a long clip fits as well as a short one. When it re-encodes, it keeps the orientation,
    /// makes HDR video standard colors, and limits the frame rate to 30 fps.
    ///
    /// ```swift
    /// let file = try await VideoFile.compress(picked, maxFileSize: 15_000_000) { progress = $0 }
    /// ```
    ///
    /// - Parameters:
    ///   - source: The video file.
    ///   - maxFileSize: The largest file size, in bytes.
    ///   - maxResolution: The largest size of the picture.
    ///   - includesAudio: Whether to keep the sound. Leave it out of videos that always play muted.
    ///   - onProgress: Called on the main actor with progress from 0 to 1. It only moves forward.
    /// - Returns: A new MP4 file in the temporary folder. Delete it when you're done.
    /// - Throws: ``VideoError/tooLong(maxFileSize:)`` when the video is too long to fit
    ///   at a watchable quality, ``VideoError/tooLarge(maxFileSize:)`` when even a second attempt
    ///   doesn't fit, or ``VideoError/loadFailed`` when the file has no video.
    @concurrent
    public static func compress(
        _ source: URL,
        maxFileSize: Int,
        maxResolution: VideoResolution = .hd1080,
        includesAudio: Bool = true,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let composition = try await makeComposition(of: source, includesAudio: includesAudio)
        if fileSize(of: source) <= maxFileSize,
           try await fits(composition, within: maxResolution),
           await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough, with: composition, outputFileType: .mp4) {
            let copy = try await passthroughCopy(of: composition)
            if fileSize(of: copy) <= maxFileSize {
                await onProgress(1)
                return copy
            }
            try? FileManager.default.removeItem(at: copy)
        }
        let asset = AVURLAsset(url: source)
        let seconds = max(try await asset.load(.duration).seconds, 0.1)
        let hasAudio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
        let audioBitrate = includesAudio && hasAudio ? 96_000.0 : 0
        var videoBitrate = min(Double(maxFileSize) * 8 * 0.9 / seconds - audioBitrate, maxResolution.maxBitrate)
        guard videoBitrate >= minimumVideoBitrate else { throw VideoError.tooLong(maxFileSize: maxFileSize) }
        for progressRange in [0.0...0.95, 0.95...0.99] {
            guard videoBitrate >= minimumVideoBitrate else { break }
            let output = try await encode(
                asset,
                videoBitrate: videoBitrate,
                audioBitrate: audioBitrate,
                maxResolution: maxResolution,
                seconds: seconds,
                progressRange: progressRange,
                onProgress: onProgress
            )
            let size = fileSize(of: output)
            if size <= maxFileSize {
                await onProgress(1)
                return output
            }
            try? FileManager.default.removeItem(at: output)
            videoBitrate *= Double(maxFileSize) / Double(size) * 0.9
        }
        throw VideoError.tooLarge(maxFileSize: maxFileSize)
    }

    private static let minimumVideoBitrate = 150_000.0
    private static let maxFrameRate = 30.0

    private static func fits(_ composition: AVComposition, within resolution: VideoResolution) async throws -> Bool {
        guard let track = try await composition.loadTracks(withMediaType: .video).first else { return false }
        let size = try await track.load(.naturalSize).applying(try await track.load(.preferredTransform))
        return max(abs(size.width), abs(size.height)) <= resolution.longSide
    }

    private static func encode(
        _ asset: AVAsset,
        videoBitrate: Double,
        audioBitrate: Double,
        maxResolution: VideoResolution,
        seconds: Double,
        progressRange: ClosedRange<Double>,
        onProgress: @MainActor @Sendable (Double) -> Void
    ) async throws -> URL {
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw VideoError.loadFailed }
        let sourceFrameRate = Double(try await videoTrack.load(.nominalFrameRate))
        let frameRate = min(sourceFrameRate > 0 ? sourceFrameRate : maxFrameRate, maxFrameRate)
        var configuration = try await AVVideoComposition.Configuration(for: asset)
        configuration.frameDuration = CMTime(seconds: 1 / frameRate, preferredTimescale: 600)
        configuration.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        configuration.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        configuration.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        configuration.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        let size = outputSize(
            of: configuration.renderSize,
            bitrate: videoBitrate,
            frameRate: frameRate,
            maxLongSide: maxResolution.longSide
        )
        let audioTracks = audioBitrate > 0 ? try await asset.loadTracks(withMediaType: .audio) : []

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        videoOutput.videoComposition = AVVideoComposition(configuration: configuration)
        videoOutput.alwaysCopiesSampleData = false
        let audioOutput = audioTracks.isEmpty ? nil : AVAssetReaderAudioMixOutput(audioTracks: audioTracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2
        ])

        let output = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("mp4")
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(videoBitrate),
                AVVideoExpectedSourceFrameRateKey: frameRate,
                kVTCompressionPropertyKey_DataRateLimits as String: [Int(videoBitrate * 1.5 / 8), 1]
            ]
        ])
        videoInput.expectsMediaDataInRealTime = false
        let audioInput = audioOutput == nil ? nil : AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: Int(audioBitrate)
        ])

        do {
            let videoSamples = reader.outputProvider(for: videoOutput)
            let videoReceiver = writer.inputReceiver(for: videoInput)
            var audioSamples: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>?
            var audioReceiver: AVAssetWriterInput.SampleBufferReceiver?
            if let audioOutput, let audioInput {
                audioSamples = reader.outputProvider(for: audioOutput)
                audioReceiver = writer.inputReceiver(for: audioInput)
            }
            try reader.start()
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            async let video: Void = copyVideo(
                from: videoSamples,
                to: videoReceiver,
                seconds: seconds,
                progressRange: progressRange,
                onProgress: onProgress
            )
            async let audio: Void = copyAudio(from: audioSamples, to: audioReceiver)
            _ = try await (video, audio)
            guard reader.status == .completed else { throw reader.error ?? VideoError.loadFailed }
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? VideoError.loadFailed }
            return output
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func copyVideo(
        from samples: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>,
        to receiver: AVAssetWriterInput.SampleBufferReceiver,
        seconds: Double,
        progressRange: ClosedRange<Double>,
        onProgress: @MainActor @Sendable (Double) -> Void
    ) async throws {
        var reported = 0.0
        try await copySamples(from: samples, to: receiver) { time in
            let fraction = min(max(time.seconds / seconds, 0), 1)
            let progress = progressRange.lowerBound + fraction * (progressRange.upperBound - progressRange.lowerBound)
            if progress - reported >= 0.02 {
                reported = progress
                await onProgress(progress)
            }
        }
    }

    private static func copyAudio(
        from samples: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>?,
        to receiver: AVAssetWriterInput.SampleBufferReceiver?
    ) async throws {
        guard let samples, let receiver else { return }
        try await copySamples(from: samples, to: receiver) { _ in }
    }

    private static func copySamples(
        from samples: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>,
        to receiver: AVAssetWriterInput.SampleBufferReceiver,
        onSample: (CMTime) async -> Void
    ) async throws {
        while let sample = try await samples.next() {
            try Task.checkCancellation()
            let time = sample.presentationTimeStamp
            try await receiver.append(sample)
            await onSample(time)
        }
        receiver.finish()
    }

    private static func outputSize(of renderSize: CGSize, bitrate: Double, frameRate: Double, maxLongSide: CGFloat) -> CGSize {
        let longest = max(renderSize.width, renderSize.height, 1)
        let sides = [maxLongSide, 1280, 960, 640].filter { $0 <= maxLongSide }
        var size = renderSize
        for side in sides {
            let scale = min(1, side / longest)
            size = CGSize(width: even(renderSize.width * scale), height: even(renderSize.height * scale))
            if bitrate / (size.width * size.height * frameRate) >= 0.04 { break }
        }
        return size
    }

    private static func even(_ value: CGFloat) -> CGFloat {
        max(2, (value / 2).rounded() * 2)
    }

    private static func fileSize(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
    }

    /// Returns a frame of the video, upright, to show as its poster.
    ///
    /// - Parameters:
    ///   - video: The video file.
    ///   - time: When to take the frame. The default is the first frame.
    @concurrent
    public static func poster(of video: URL, at time: CMTime = .zero) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: time).image
    }

    /// Copies a file to the temporary folder, such as one chosen with `fileImporter`.
    ///
    /// It opens security-scoped files for the copy. Delete the copy when you're done.
    public static func temporaryCopy(of url: URL) throws -> URL {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        let copy = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension(url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    /// Whether the file extension is a video type.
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

    private static func passthroughCopy(of composition: AVComposition) async throws -> URL {
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw VideoError.loadFailed
        }
        let output = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("mp4")
        try await session.export(to: output, as: .mp4)
        return output
    }
}

/// The largest size of the picture after compression.
public nonisolated enum VideoResolution: Sendable {
    /// 720p: up to 1280 pixels on the long side.
    case hd720
    /// 1080p: up to 1920 pixels on the long side.
    case hd1080
    /// 4K: up to 3840 pixels on the long side.
    case uhd4K

    var maxBitrate: Double {
        switch self {
        case .hd720: 3_000_000
        case .hd1080: 6_000_000
        case .uhd4K: 20_000_000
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

/// An error from VideoKit, with a message to show people.
public nonisolated enum VideoError: LocalizedError, Equatable {
    /// The video couldn't be loaded, or the file has no video.
    case loadFailed
    /// The video couldn't be made smaller than the limit.
    case tooLarge(maxFileSize: Int)
    /// The video is too long to fit the limit at a watchable quality.
    case tooLong(maxFileSize: Int)
    /// The server answered with an error status code.
    case downloadFailed(statusCode: Int)

    public var errorDescription: String? {
        switch self {
        case .loadFailed:
            String(localized: "Failed to load the selected video.", bundle: .module)
        case .tooLarge(let maxFileSize):
            String(localized: "The video is larger than \(maxFileSize.formatted(.byteCount(style: .file))).", bundle: .module)
        case .tooLong(let maxFileSize):
            String(localized: "The video is too long to fit in \(maxFileSize.formatted(.byteCount(style: .file))).", bundle: .module)
        case .downloadFailed:
            String(localized: "The video couldn't be downloaded.", bundle: .module)
        }
    }
}
