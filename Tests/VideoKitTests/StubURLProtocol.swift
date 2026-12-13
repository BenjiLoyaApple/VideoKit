import Foundation
import Synchronization

final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    static let host = "videokit.test"
    private static let responses = Mutex<[URL: (status: Int, body: Data)]>([:])
    private static let requestCounts = Mutex<[URL: Int]>([:])

    static func respond(to url: URL, status: Int, body: Data) {
        responses.withLock { $0[url] = (status, body) }
    }

    static func requestCount(for url: URL) -> Int {
        requestCounts.withLock { $0[url] ?? 0 }
    }

    static func makeURL(extension pathExtension: String = "mp4") -> URL {
        URL(string: "https://\(host)/\(UUID().uuidString).\(pathExtension)")!
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == host
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        Self.requestCounts.withLock { $0[url, default: 0] += 1 }
        let stub: (status: Int, body: Data) = Self.responses.withLock { $0[url] } ?? (status: 404, body: Data())
        let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
