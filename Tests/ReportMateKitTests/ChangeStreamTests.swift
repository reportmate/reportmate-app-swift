import Foundation
import Testing
@testable import ReportMateKit

/// Answers each connection with the next scripted response.
private final class StreamStub: URLProtocol {
    nonisolated(unsafe) static var answers: [(status: Int, headers: [String: String], body: String)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.requests.append(request)
        let answer = Self.answers.isEmpty ? (status: 404, headers: [:], body: "") : Self.answers.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized)
struct ChangeStreamTests {
    private struct Followed {
        var live: [Bool] = []
        var changes = 0
        var pauses: [Int] = []
    }

    private func follow(_ answers: [(status: Int, headers: [String: String], body: String)]) async -> Followed {
        StreamStub.answers = answers
        StreamStub.requests = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StreamStub.self]
        let api = ReportMateAPI(
            configuration: AppConfiguration(baseURL: "https://reportmate.example.com", authMethod: .apiKey, apiKey: "SAMPLE1"),
            session: URLSession(configuration: configuration))
        var seen = Followed()
        await api.followChanges(
            pause: { seen.pauses.append($0) },
            live: { seen.live.append($0) },
            changed: { seen.changes += 1 })
        return seen
    }

    @Test func readsOnlyTheEventLines() {
        #expect(ChangeEvent(line: "event: hello") == .hello)
        #expect(ChangeEvent(line: "event: change") == .change)
        #expect(ChangeEvent(line: "event: ping") == nil)
        #expect(ChangeEvent(line: "data: {}") == nil)
        #expect(ChangeEvent(line: "retry: 5000") == nil)
    }

    @Test func anApiWithoutTheStreamIsAskedOnce() async {
        let seen = await follow([(404, [:], "")])
        #expect(StreamStub.requests.count == 1)
        #expect(StreamStub.requests.first?.url?.path == "/api/v1/events/stream")
        #expect(StreamStub.requests.first?.value(forHTTPHeaderField: "X-API-Key") == "SAMPLE1")
        #expect(seen.live == [false])
        #expect(seen.changes == 0)
        #expect(seen.pauses.isEmpty)
    }

    @Test func anOpenStreamReportsChangesAndReconnectsAtOnce() async {
        let body = "retry: 5000\nevent: hello\ndata: {}\n\nevent: ping\ndata: {}\n\nevent: change\ndata: {}\n\n"
        let seen = await follow([(200, ["Content-Type": "text/event-stream"], body)])
        #expect(seen.live == [true, false])
        #expect(seen.changes == 2)
        #expect(seen.pauses == [1])
    }

    @Test func refusalsBackOffAndHonourRetryAfter() async {
        let seen = await follow([(503, ["Retry-After": "30"], ""), (500, [:], ""), (429, ["Retry-After": "60"], "")])
        #expect(seen.pauses == [30, 10, 60])
        #expect(seen.live == [false, false, false, false])
        #expect(StreamStub.requests.count == 4)
    }
}
