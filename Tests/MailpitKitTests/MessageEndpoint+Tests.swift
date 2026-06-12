import Foundation
import MailpitKit
import OpenAPIRuntime
import Testing

@Suite("Message read endpoints (mock transport)")
struct MessageEndpointTests {

    @Test("GET /api/v1/messages renders pagination and decodes the summary wrapper")
    func listMessages() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.json(Fixtures.messagesSummary) }

        let output = try await client.getMessagesParams(
            .init(query: .init(start: 10, limit: 25))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .get)
        let path = try #require(recorded.request.path)
        #expect(path.hasPrefix("/api/v1/messages?"))
        let query = try queryItems(ofPath: path)
        #expect(query["start"] == "10")
        #expect(query["limit"] == "25")

        let summary = try output.ok.body.json
        // snake_case wrapper counters must map onto camelCase properties
        #expect(summary.messagesCount == 42)
        #expect(summary.messagesUnread == 7)
        #expect(summary.total == 42)

        let first = try #require(summary.messages?.first)
        #expect(first.id == Fixtures.messageID)
        #expect(first.from?.address == "alice@example.com")
        #expect(first.read == false)
        #expect(first.attachments == 1)
        #expect(first.username == "smtpuser")

        // Created carries fractional seconds and a +02:00 offset
        let created = try #require(first.created)
        let expected = try MailpitDateTranscoder().decode("2026-06-12T07:41:23.456789Z")
        #expect(abs(created.timeIntervalSince(expected)) < 0.001)
    }

    @Test("GET /api/v1/message/latest decodes the full message, no-fraction date included")
    func getLatestMessage() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.json(Fixtures.message) }

        let output = try await client.getMessageParams(.init(path: .init(id: "latest")))

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.path == "/api/v1/message/latest")

        let message = try output.ok.body.json
        #expect(message.id == Fixtures.messageID)
        #expect(message.subject == "Welcome aboard")
        #expect(message.returnPath == "alice@example.com")
        #expect(message.username == "smtpuser")
        #expect(message.text == "Hello Bob, welcome to the team")

        // Date without fractional seconds must decode via the fallback path
        let date = try #require(message.date)
        let expected = try MailpitDateTranscoder().decode("2026-06-12T07:41:23Z")
        #expect(abs(date.timeIntervalSince(expected)) < 0.001)

        let attachment = try #require(message.attachments?.first)
        #expect(attachment.partID == "2")
        #expect(attachment.fileName == "logo.png")
        #expect(attachment.checksums?.md5 == "0cc175b9c0f1b6a831c399e269772661")
        #expect(attachment.checksums?.sha256?.count == 64)

        let unsubscribe = try #require(message.listUnsubscribe)
        #expect(unsubscribe.links?.count == 2)
        #expect(unsubscribe.headerPost == "List-Unsubscribe=One-Click")
    }

    @Test("GET /api/v1/message/{ID}/headers decodes as name -> [values]")
    func headersDecodeAsStringArrays() async throws {
        let (client, _) = makeMockClient { _ in Canned.json(Fixtures.headers) }

        let output = try await client.getHeadersParams(
            .init(path: .init(id: Fixtures.messageID))
        )

        let headers = try output.ok.body.json.additionalProperties
        // Repeating headers must surface as arrays, not be silently dropped
        #expect(headers["Received"]?.count == 2)
        #expect(headers["Subject"] == ["Welcome aboard"])
    }

    @Test("GET /api/v1/message/{ID}/raw returns the plain-text source")
    func rawDownload() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text(Fixtures.rawMessage) }

        let output = try await client.downloadRawParams(
            .init(path: .init(id: Fixtures.messageID))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.path == "/api/v1/message/\(Fixtures.messageID)/raw")

        let body = try output.ok.body.plainText
        let text = try await String(collecting: body, upTo: 1 << 20)
        #expect(text == Fixtures.rawMessage)
    }

    @Test("GET /api/v1/message/{ID}/part/{PartID} accepts the part's real content type")
    func attachmentDownload() async throws {
        let payload = Data((0..<256).map { UInt8($0) })
        // Mailpit serves the part's actual Content-Type, not octet-stream —
        // the spec's */* wildcard must accept it.
        let (client, recorder) = makeMockClient { _ in
            Canned.binary(payload, contentType: "image/png")
        }

        let output = try await client.attachmentParams(
            .init(path: .init(id: Fixtures.messageID, partID: "2"))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.path == "/api/v1/message/\(Fixtures.messageID)/part/2")

        let body = try output.ok.body.any
        let data = try await Data(collecting: body, upTo: 1 << 20)
        #expect(data == payload)
    }

    @Test("404 with text/plain body maps to the typed .notFound case")
    func notFoundMapsToTypedCase() async throws {
        let (client, _) = makeMockClient { _ in
            Canned.text("404 page not found", status: .notFound)
        }

        let output = try await client.getMessageParams(
            .init(path: .init(id: "doesnotexist123"))
        )

        guard case .notFound(let response) = output else {
            Issue.record("expected .notFound, got \(output)")
            return
        }
        let text = try await String(collecting: response.body.plainText, upTo: 1024)
        #expect(text == "404 page not found")
    }
}
