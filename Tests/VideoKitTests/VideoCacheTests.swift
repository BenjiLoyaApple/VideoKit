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
    func fileURLIsReturnedAsItIs() async {
        // Given
        let file = URL.temporaryDirectory.appending(path: "local.mp4")

        // When
        let result = await VideoCache.file(for: file)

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
        let first = try #require(await VideoCache.file(for: url))
        let second = await VideoCache.file(for: url)

        // Then
        #expect(try Data(contentsOf: first) == body)
        #expect(second == first)
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }

    @Test(arguments: [403, 404, 500])
    func errorResponseIsNotCached(status: Int) async {
        // Given
        let url = StubURLProtocol.makeURL()
        StubURLProtocol.respond(to: url, status: status, body: Data("<html>Not Found</html>".utf8))

        // When
        let first = await VideoCache.file(for: url)
        let second = await VideoCache.file(for: url)

        // Then
        #expect(first == nil)
        #expect(second == nil)
        #expect(StubURLProtocol.requestCount(for: url) == 2)
    }

    @Test
    func simultaneousRequestsDownloadOnce() async {
        // Given
        let url = StubURLProtocol.makeURL()
        StubURLProtocol.respond(to: url, status: 200, body: Data("video".utf8))

        // When
        async let first = VideoCache.file(for: url)
        async let second = VideoCache.file(for: url)
        let results = await [first, second]

        // Then
        #expect(results[0] != nil)
        #expect(results[0] == results[1])
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }

    @Test
    func cachedFileKeepsTheURLExtension() async throws {
        // Given
        let url = StubURLProtocol.makeURL(extension: "mov")
        StubURLProtocol.respond(to: url, status: 200, body: Data("video".utf8))

        // When
        let file = try #require(await VideoCache.file(for: url))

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
        let file = await VideoCache.file(for: url)

        // Then
        #expect(file != nil)
        #expect(StubURLProtocol.requestCount(for: url) == 1)
    }
}
