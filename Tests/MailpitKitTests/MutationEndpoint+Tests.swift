import Foundation
import MailpitKit
import OpenAPIRuntime
import Testing

@Suite("Mutating endpoints (mock transport)")
struct MutationEndpointTests {

    @Test("POST /api/v1/send serialises PascalCase keys and decodes the ID")
    func sendMessage() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.json(Fixtures.sendResponse) }

        let output = try await client.sendMessageParams(
            .init(
                body: .json(
                    .init(
                        from: .init(email: "alice@example.com", name: "Alice"),
                        subject: "Welcome aboard",
                        text: "Hello Bob",
                        to: [.init(email: "bob@example.com", name: "Bob")]
                    )
                )
            )
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .post)
        #expect(recorded.request.path == "/api/v1/send")

        // Wire format must be PascalCase (Go's default marshalling)
        let body = try jsonObject(recorded.body)
        let from = try #require(body["From"] as? [String: Any])
        #expect(from["Email"] as? String == "alice@example.com")
        #expect(from["Name"] as? String == "Alice")
        let to = try #require(body["To"] as? [[String: Any]])
        #expect(to.first?["Email"] as? String == "bob@example.com")
        #expect(body["Subject"] as? String == "Welcome aboard")
        #expect(body["Text"] as? String == "Hello Bob")
        // lowercase variants must NOT appear
        #expect(body["from"] == nil)
        #expect(body["subject"] == nil)

        #expect(try output.ok.body.json.id == Fixtures.messageID)
    }

    @Test("PUT /api/v1/messages (read status) sends Read/IDs and accepts plain-text ok")
    func setReadStatus() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text("ok") }

        let output = try await client.setReadStatusParams(
            .init(body: .json(.init(ids: [Fixtures.messageID], read: true)))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .put)
        #expect(recorded.request.path == "/api/v1/messages")
        let body = try jsonObject(recorded.body)
        #expect(body["Read"] as? Bool == true)
        #expect(body["IDs"] as? [String] == [Fixtures.messageID])

        let text = try await String(collecting: output.ok.body.plainText, upTo: 1024)
        #expect(text == "ok")
    }

    @Test("PUT /api/v1/tags sends IDs/Tags")
    func setTags() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text("ok") }

        _ = try await client.setTagsParams(
            .init(body: .json(.init(ids: [Fixtures.messageID], tags: ["alpha", "beta"])))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .put)
        #expect(recorded.request.path == "/api/v1/tags")
        let body = try jsonObject(recorded.body)
        #expect(body["IDs"] as? [String] == [Fixtures.messageID])
        #expect(body["Tags"] as? [String] == ["alpha", "beta"])
    }

    @Test("PUT /api/v1/tags/{Tag} renames via path parameter and Name body")
    func renameTag() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text("ok") }

        _ = try await client.renameTagParams(
            .init(path: .init(tag: "alpha"), body: .json(.init(name: "gamma")))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.path == "/api/v1/tags/alpha")
        let body = try jsonObject(recorded.body)
        #expect(body["Name"] as? String == "gamma")
    }

    @Test("GET /api/v1/tags decodes the bare string array")
    func getAllTags() async throws {
        let (client, _) = makeMockClient { _ in Canned.json(Fixtures.tags) }

        let output = try await client.getAllTags(.init())
        #expect(try output.ok.body.json == ["alpha", "beta"])
    }

    @Test("DELETE /api/v1/messages sends the IDs body")
    func deleteMessages() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text("ok") }

        _ = try await client.deleteMessagesParams(
            .init(body: .json(.init(ids: [Fixtures.messageID])))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .delete)
        #expect(recorded.request.path == "/api/v1/messages")
        let body = try jsonObject(recorded.body)
        #expect(body["IDs"] as? [String] == [Fixtures.messageID])
    }

    @Test("GET /api/v1/search percent-encodes the query and uses string pagination")
    func searchEncodesQuery() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.json(Fixtures.messagesSummary) }

        let searchQuery = #"subject:"Welcome aboard" tag:onboarding"#
        _ = try await client.searchParams(
            .init(query: .init(query: searchQuery, start: "0", limit: "50"))
        )

        let recorded = try #require(await recorder.last)
        let path = try #require(recorded.request.path)
        #expect(path.hasPrefix("/api/v1/search?"))
        let query = try queryItems(ofPath: path)
        #expect(query["query"] == searchQuery)
        #expect(query["start"] == "0")
        #expect(query["limit"] == "50")
    }

    @Test("DELETE /api/v1/search carries the query parameter")
    func deleteSearch() async throws {
        let (client, recorder) = makeMockClient { _ in Canned.text("ok") }

        _ = try await client.deleteSearchParams(
            .init(query: .init(query: #"subject:"Welcome aboard""#))
        )

        let recorded = try #require(await recorder.last)
        #expect(recorded.request.method == .delete)
        let query = try queryItems(ofPath: try #require(recorded.request.path))
        #expect(query["query"] == #"subject:"Welcome aboard""#)
    }

    @Test("400 with text/plain body maps to the typed .badRequest case")
    func badRequestMapsToTypedCase() async throws {
        let (client, _) = makeMockClient { _ in
            Canned.text("invalid request body", status: .badRequest)
        }

        let output = try await client.setTagsParams(
            .init(body: .json(.init(ids: [], tags: [])))
        )

        guard case .badRequest(let response) = output else {
            Issue.record("expected .badRequest, got \(output)")
            return
        }
        let text = try await String(collecting: response.body.plainText, upTo: 1024)
        #expect(text == "invalid request body")
    }

    @Test("Chaos endpoint returns .badRequest on instances without chaos enabled")
    func chaosDisabledIsBadRequest() async throws {
        let (client, _) = makeMockClient { _ in
            Canned.text("chaos is not enabled", status: .badRequest)
        }

        let output = try await client.getChaos(.init())

        guard case .badRequest = output else {
            Issue.record("expected .badRequest, got \(output)")
            return
        }
    }
}
