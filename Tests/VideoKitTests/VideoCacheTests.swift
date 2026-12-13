import Foundation
import Testing
@testable import VideoKit

@MainActor
@Suite(.serialized)
struct VideoCacheTests {
    init() {
        URLProtocol.registerClass(StubURLProtocol.self)
    }

    @Test
    func fileURLIsReturnedAsItIs() async throws {
        // Given
        let file = URL.temporaryDirectory.appending(path: "local.mp4")

        // When
        let result = try await VideoCache.file(for: file)

        // Then
        #expect(result == file)
    }

    @Test
    func successfulDownloadIsKeptOnDisk() async throws {
        // Given
        let url = StubURLProtocol.makeURL()
        let body = Data("video".utf8)
        StubURLProtocol.respond(to: url, status: 200, body: body)

        // When
        let first = try await VideoCache.file(for: url)
        let second = try await VideoCache.file(for: url)

        // Then
        #expect(try Data(contentsOf: first) == body)
        #expect(second == first)
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }

    @Test(arguments: [403, 404, 500])
    func errorResponseThrowsAndIsNotCached(status: Int) async {
        // Given
        let url = StubURLProtocol.makeURL()
        StubURLProtocol.respond(to: url, status: status, body: Data("<html>Not Found</html>".utf8))

        // When
        let first = await #expect(throws: VideoError.downloadFailed) { try await VideoCache.file(for: url) }
        let second = await #expect(throws: VideoError.downloadFailed) { try await VideoCache.file(for: url) }

        // Then
        #expect(first != nil)
        #expect(second != nil)
        #expect(VideoCache.cachedFile(for: url) == nil)
        #expect(StubURLProtocol.requestCount(for: url) == 2)
    }

    @Test
    func simultaneousRequestsDownloadOnce() async throws {
        // Given
        let url = StubURLProtocol.makeURL()
        StubURLProtocol.respond(to: url, status: 200, body: Data("video".utf8))

        // When
        async let first = VideoCache.file(for: url)
        async let second = VideoCache.file(for: url)
        let results = try await [first, second]

        // Then
        #expect(results[0] == results[1])
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }

    @Test
    func cachedFileKeepsTheURLExtension() async throws {
        // Given
        let url = StubURLProtocol.makeURL(extension: "mov")
        StubURLProtocol.respond(to: url, status: 200, body: Data("video".utf8))

        // When
        let file = try await VideoCache.file(for: url)

        // Then
        #expect(file.pathExtension == "mov")
    }

    @Test
    func prefetchDownloadsAheadOfTime() async throws {
        // Given
        let url = StubURLProtocol.makeURL()
        StubURLProtocol.respond(to: url, status: 200, body: Data("video".utf8))

        // When
        VideoCache.prefetch([url])
        try await Task.sleep(for: .milliseconds(500))
        let file = VideoCache.cachedFile(for: url)

        // Then
        #expect(file != nil)
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }

    @Test
    func downloadsGoThroughTheGivenSession() async throws {
        // Given
        let url = URL(string: "https://videokit.session/\(UUID().uuidString).mp4")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SessionStubURLProtocol.self]
        VideoCache.session = URLSession(configuration: configuration)
        defer { VideoCache.session = .shared }

        // When
        let file = try await VideoCache.file(for: url)

        // Then
        #expect(try Data(contentsOf: file) == Data("from session".utf8))
    }
}

private final class SessionStubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("from session".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
