import Foundation
import MailpitKit
import OpenAPIAsyncHTTPClient
import OpenAPIRuntime
import Testing

/// Integration tests run only when `MAILPIT_TEST_URL` is set, e.g.
///
///     docker run -d --rm -p 8025:8025 -p 1025:1025 axllent/mailpit:v1.30.1
///     MAILPIT_TEST_URL=http://localhost:8025 swift test --filter MailpitKitIntegrationTests
///
/// They are designed for a dedicated test instance. Cleanup uses targeted
/// search-deletes (never delete-all), so a shared instance survives a run,
/// but the `latest` assertion assumes no concurrent senders.
enum TestEnvironment {
    static var baseURL: URL? {
        ProcessInfo.processInfo.environment["MAILPIT_TEST_URL"].flatMap(URL.init(string:))
    }
}

@Suite(
    "Mailpit integration",
    .enabled(if: TestEnvironment.baseURL != nil, "set MAILPIT_TEST_URL to run"),
    .serialized
)
struct MailpitIntegrationTests {

    let client: Client

    init() throws {
        let baseURL = try #require(TestEnvironment.baseURL)
        client = Client(
            serverURL: baseURL,
            configuration: Configuration(dateTranscoder: MailpitDateTranscoder()),
            transport: AsyncHTTPClientTransport()
        )
    }

    /// Polls /api/v1/info until the instance responds, instead of sleeping.
    private func waitUntilReady(timeout: Duration = .seconds(10)) async throws {
        let deadline = ContinuousClock.now + timeout
        var lastError: (any Error)?
        while ContinuousClock.now < deadline {
            do {
                _ = try await client.appInformation(.init()).ok
                return
            } catch {
                lastError = error
                try await Task.sleep(for: .milliseconds(250))
            }
        }
        throw lastError ?? CancellationError()
    }

    // 1x1 PNG, base64 — exactly what /api/v1/send expects for attachment content
    private static let pngBase64 =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    @Test("instance reports application information")
    func applicationInformation() async throws {
        try await waitUntilReady()
        let info = try await client.appInformation(.init()).ok.body.json
        #expect(info.version?.isEmpty == false)
    }

    @Test("full message lifecycle: send, search, read, tag, download, delete")
    func messageLifecycle() async throws {
        try await waitUntilReady()

        let marker = UUID().uuidString
        let subject = "MailpitKit IT \(marker)"
        let searchQuery = #"subject:"\#(marker)""#
        let attachment = try #require(Data(base64Encoded: Self.pngBase64))

        // -- send ------------------------------------------------------------
        let sendOutput = try await client.sendMessageParams(
            .init(
                body: .json(
                    .init(
                        attachments: [.init(content: Self.pngBase64, filename: "pixel.png")],
                        from: .init(email: "alice@example.com", name: "Alice"),
                        html: "<p>Hello from MailpitKit</p>",
                        subject: subject,
                        text: "Hello from MailpitKit",
                        to: [.init(email: "bob@example.com", name: "Bob")]
                    )
                )
            )
        )
        let sentID = try #require(try sendOutput.ok.body.json.id)
        #expect(!sentID.isEmpty)

        // -- list & search ---------------------------------------------------
        let list = try await client.getMessagesParams(
            .init(query: .init(start: 0, limit: 50))
        ).ok.body.json
        #expect(list.messages?.contains { $0.id == sentID } == true)

        let search = try await client.searchParams(
            .init(query: .init(query: searchQuery))
        ).ok.body.json
        #expect(search.messages?.contains { $0.id == sentID } == true)

        // -- full message ----------------------------------------------------
        let message = try await client.getMessageParams(
            .init(path: .init(id: sentID))
        ).ok.body.json
        #expect(message.subject == subject)
        #expect(message.from?.address == "alice@example.com")
        #expect(message.to?.first?.address == "bob@example.com")
        #expect(message.text?.contains("Hello from MailpitKit") == true)
        #expect(message.date != nil, "RFC3339Nano date must decode")

        let part = try #require(message.attachments?.first)
        #expect(part.fileName == "pixel.png")
        #expect(part.checksums?.md5?.isEmpty == false)

        // -- latest alias ----------------------------------------------------
        let latest = try await client.getMessageParams(
            .init(path: .init(id: "latest"))
        ).ok.body.json
        #expect(latest.id == sentID, "assumes no concurrent senders on the test instance")

        // -- headers ---------------------------------------------------------
        let headers = try await client.getHeadersParams(
            .init(path: .init(id: sentID))
        ).ok.body.json.additionalProperties
        #expect(headers["Subject"]?.first?.contains(marker) == true)

        // -- raw source ------------------------------------------------------
        let rawBody = try await client.downloadRawParams(
            .init(path: .init(id: sentID))
        ).ok.body.plainText
        let raw = try await String(collecting: rawBody, upTo: 4 << 20)
        #expect(raw.contains(marker))

        // -- attachment bytes round-trip ---------------------------------------
        let partID = try #require(part.partID)
        let binary = try await client.attachmentParams(
            .init(path: .init(id: sentID, partID: partID))
        ).ok.body.any
        let downloaded = try await Data(collecting: binary, upTo: 4 << 20)
        #expect(downloaded == attachment)

        // -- HTML view (outside /api/v1, same webroot) -------------------------
        let htmlBody = try await client.getMessageHTMLParams(
            .init(path: .init(id: sentID))
        ).ok.body.html
        let html = try await String(collecting: htmlBody, upTo: 4 << 20)
        #expect(html.contains("Hello from MailpitKit"))

        // -- tags --------------------------------------------------------------
        let tag = "mailpitkit-it"
        let renamed = "mailpitkit-it-renamed"
        _ = try await client.setTagsParams(
            .init(body: .json(.init(ids: [sentID], tags: [tag])))
        ).ok
        let tags = try await client.getAllTags(.init()).ok.body.json
        #expect(tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame })

        _ = try await client.renameTagParams(
            .init(path: .init(tag: tag), body: .json(.init(name: renamed)))
        ).ok
        _ = try await client.deleteTagParams(.init(path: .init(tag: renamed))).ok

        // -- read status -------------------------------------------------------
        _ = try await client.setReadStatusParams(
            .init(body: .json(.init(ids: [sentID], read: true)))
        ).ok
        let afterRead = try await client.searchParams(
            .init(query: .init(query: searchQuery))
        ).ok.body.json
        #expect(afterRead.messages?.first { $0.id == sentID }?.read == true)

        // -- targeted cleanup ----------------------------------------------------
        _ = try await client.deleteSearchParams(
            .init(query: .init(query: searchQuery))
        ).ok
        let afterDelete = try await client.searchParams(
            .init(query: .init(query: searchQuery))
        ).ok.body.json
        #expect(afterDelete.messages?.isEmpty == true)
    }

    @Test("error paths map to typed cases")
    func errorPaths() async throws {
        try await waitUntilReady()

        // Unknown message ID -> 404 -> .notFound
        let missing = try await client.getMessageParams(
            .init(path: .init(id: "doesnotexist123"))
        )
        guard case .notFound = missing else {
            Issue.record("expected .notFound, got \(missing)")
            return
        }

        // Chaos on a default instance -> 400 -> .badRequest
        // (.ok is also tolerated in case the instance runs with chaos enabled)
        let chaos = try await client.getChaos(.init())
        switch chaos {
        case .badRequest, .ok:
            break
        default:
            Issue.record("expected .badRequest or .ok, got \(chaos)")
        }
    }
}
