import Foundation

/// A message of the API's change stream (server-sent events). None of them
/// carries data; the reader fetches it from the normal endpoints.
public enum ChangeEvent: String, Sendable {
    /// The stream is open.
    case hello
    /// A device report has been stored.
    case change

    /// Reads one line of the stream. Each message has a single `event:` line;
    /// heartbeats, data and retry lines are nothing to act on.
    init?(line: String) {
        guard line.hasPrefix("event:") else { return nil }
        self.init(rawValue: line.dropFirst("event:".count).trimmingCharacters(in: .whitespaces))
    }
}

public enum ChangeStreamError: Error, Sendable, Equatable {
    /// The API has no change stream: an older API, or one with it turned off.
    case unavailable
    /// Refused for now, with the wait the API asked for.
    case refused(status: Int, retryAfter: Int?)
}

extension ReportMateAPI {
    /// The stream sends a heartbeat every 15 seconds by default; three missed
    /// ones mean the connection is dead or something is buffering it.
    static let changeStreamSilence: TimeInterval = 45

    /// One connection to `/events/stream`. It finishes when the API ends the
    /// stream, which it does every few minutes, and throws when it cannot open
    /// or the connection drops.
    public func changeEvents() -> AsyncThrowingStream<ChangeEvent, Error> {
        AsyncThrowingStream { continuation in
            let reader = Task {
                do {
                    var request = try await authorizedRequest(url("/events/stream"))
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.timeoutInterval = Self.changeStreamSilence
                    let (bytes, response) = try await streamSession.bytes(for: request)
                    let http = response as? HTTPURLResponse
                    let status = http?.statusCode ?? 0
                    if status == 404 { throw ChangeStreamError.unavailable }
                    guard status == 200 else {
                        throw ChangeStreamError.refused(status: status, retryAfter: http?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
                    }
                    for try await line in bytes.lines {
                        if let event = ChangeEvent(line: line) { continuation.yield(event) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }

    /// Follows the change stream until the task is cancelled or the API turns
    /// out to have none. Callers keep polling underneath: the stream only
    /// hurries a refresh along, so nothing that goes wrong here is reported.
    ///
    /// - Parameters:
    ///   - live: whether a stream is open.
    ///   - changed: there may be something new to fetch.
    @MainActor
    public func followChanges(
        pause: (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        live: (Bool) -> Void,
        changed: () async -> Void
    ) async {
        let firstRetry = 5
        var retry = firstRetry
        while !Task.isCancelled {
            var opened = false
            var asked = 0
            do {
                for try await event in changeEvents() {
                    if event == .hello {
                        opened = true
                        retry = firstRetry
                        live(true)
                    }
                    // `hello` too: a report may have arrived while there was no stream.
                    await changed()
                }
            } catch ChangeStreamError.unavailable {
                live(false)
                return
            } catch ChangeStreamError.refused(_, let retryAfter) {
                asked = retryAfter ?? 0
            } catch {
                // Dropped or unreachable: try again below.
            }
            if Task.isCancelled { return }
            // A stream that was working usually ended on purpose, so reconnect
            // at once and stay live meanwhile.
            if opened {
                await pause(1)
                continue
            }
            live(false)
            await pause(max(retry, asked))
            retry = min(retry * 2, 300)
        }
    }
}
