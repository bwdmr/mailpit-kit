import Foundation
import HTTPTypes
import MailpitKit
import OpenAPIRuntime
import Testing

/// Fixtures mirror Mailpit v1.30.1's actual wire format, verified against
/// internal/storage/structs.go: PascalCase keys via Go's default marshalling,
/// except the deliberate snake_case `messages_count` / `messages_unread`
/// counters on the list/search wrapper. Dates use Go's RFC3339Nano, which
/// emits fractional seconds only when non-zero — both variants appear below
/// on purpose.
enum Fixtures {

    static let messageID = "4oRBnPtCXgAqZniRhzLNmS"

    static let messagesSummary = #"""
        {
          "messages": [
            {
              "ID": "4oRBnPtCXgAqZniRhzLNmS",
              "MessageID": "20260612074123.1234@example.com",
              "Read": false,
              "From": { "Name": "Alice", "Address": "alice@example.com" },
              "To": [ { "Name": "Bob", "Address": "bob@example.com" } ],
              "Cc": [],
              "Bcc": [],
              "ReplyTo": [],
              "Subject": "Welcome aboard",
              "Created": "2026-06-12T09:41:23.456789+02:00",
              "Username": "smtpuser",
              "Tags": ["onboarding"],
              "Size": 1024,
              "Attachments": 1,
              "Snippet": "Hello Bob, welcome to the team"
            }
          ],
          "messages_count": 42,
          "messages_unread": 7,
          "start": 0,
          "tags": ["onboarding"],
          "total": 42,
          "unread": 7
        }
        """#

    /// Full message. `Date` deliberately has *no* fractional seconds to
    /// exercise the transcoder's fallback path end-to-end.
    static let message = #"""
        {
          "ID": "4oRBnPtCXgAqZniRhzLNmS",
          "MessageID": "20260612074123.1234@example.com",
          "From": { "Name": "Alice", "Address": "alice@example.com" },
          "To": [ { "Name": "Bob", "Address": "bob@example.com" } ],
          "Cc": [],
          "Bcc": [],
          "ReplyTo": [],
          "ReturnPath": "alice@example.com",
          "Subject": "Welcome aboard",
          "Date": "2026-06-12T07:41:23Z",
          "Username": "smtpuser",
          "Tags": ["onboarding"],
          "Text": "Hello Bob, welcome to the team",
          "HTML": "<p>Hello Bob, welcome to the team</p>",
          "Size": 1024,
          "Inline": [],
          "Attachments": [
            {
              "PartID": "2",
              "FileName": "logo.png",
              "ContentType": "image/png",
              "ContentID": "",
              "Size": 68,
              "Checksums": {
                "MD5": "0cc175b9c0f1b6a831c399e269772661",
                "SHA1": "86f7e437faa5a7fce15d1ddcb9eaeaea377667b8",
                "SHA256": "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"
              }
            }
          ],
          "ListUnsubscribe": {
            "Header": "<mailto:unsub@example.com>, <https://example.com/unsub>",
            "Links": ["mailto:unsub@example.com", "https://example.com/unsub"],
            "Errors": "",
            "HeaderPost": "List-Unsubscribe=One-Click"
          }
        }
        """#

    static let headers = #"""
        {
          "Subject": ["Welcome aboard"],
          "Received": [
            "from mta1.example.com by mailpit; Fri, 12 Jun 2026 07:41:23 +0000",
            "from client.example.com by mta1.example.com; Fri, 12 Jun 2026 07:41:22 +0000"
          ]
        }
        """#

    static let sendResponse = #"{ "ID": "4oRBnPtCXgAqZniRhzLNmS" }"#

    static let tags = #"["alpha", "beta"]"#

    static let rawMessage =
        "From: alice@example.com\r\nTo: bob@example.com\r\nSubject: Welcome aboard\r\n\r\nHello Bob"
}


/// Captures every request the generated client sends through the mock
/// transport so tests can assert on method, path, query, and body.
actor RequestRecorder {
    struct Recorded: Sendable {
        let request: HTTPRequest
        let body: Data?
    }

    private(set) var all: [Recorded] = []

    func record(_ request: HTTPRequest, body: Data?) {
        all.append(Recorded(request: request, body: body))
    }

    var last: Recorded? { all.last }
}

/// A `ClientTransport` that never touches the network: it records the
/// serialized request and returns a canned response, exercising the full
/// serialization/deserialization pipeline of the generated client.
struct MockTransport: ClientTransport {
    let recorder: RequestRecorder
    let respond: @Sendable (HTTPRequest) async throws -> (HTTPResponse, HTTPBody?)

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var collected: Data?
        if let body {
            collected = try await Data(collecting: body, upTo: 8 * 1024 * 1024)
        }
        await recorder.record(request, body: collected)
        return try await respond(request)
    }
}

/// Canned responses matching Mailpit's actual wire behavior. Note that all
/// error responses (400 and 404) arrive as `text/plain; charset=utf-8` because
/// Mailpit sets Content-Type after WriteHeader, which Go's net/http ignores.
enum Canned {
    static func json(
        _ body: String, status: HTTPResponse.Status = .ok
    ) -> (HTTPResponse, HTTPBody?) {
        (
            HTTPResponse(status: status, headerFields: [.contentType: "application/json"]),
            HTTPBody(body)
        )
    }

    static func text(
        _ body: String, status: HTTPResponse.Status = .ok
    ) -> (HTTPResponse, HTTPBody?) {
        (
            HTTPResponse(
                status: status, headerFields: [.contentType: "text/plain; charset=utf-8"]),
            HTTPBody(body)
        )
    }

    static func html(_ body: String) -> (HTTPResponse, HTTPBody?) {
        (
            HTTPResponse(
                status: .ok, headerFields: [.contentType: "text/html; charset=utf-8"]),
            HTTPBody(body)
        )
    }

    static func binary(
        _ data: Data, contentType: String = "application/octet-stream"
    ) -> (HTTPResponse, HTTPBody?) {
        (
            HTTPResponse(status: .ok, headerFields: [.contentType: contentType]),
            HTTPBody(data)
        )
    }
}

/// Builds a generated `Client` wired to a mock transport plus the recorder
/// observing it. Always uses `MailpitDateTranscoder`, mirroring production use.
func makeMockClient(
    respond: @escaping @Sendable (HTTPRequest) async throws -> (HTTPResponse, HTTPBody?)
) -> (client: Client, recorder: RequestRecorder) {
    let recorder = RequestRecorder()
    let client = Client(
        serverURL: URL(string: "http://localhost:8025")!,
        configuration: Configuration(dateTranscoder: MailpitDateTranscoder()),
        transport: MockTransport(recorder: recorder, respond: respond)
    )
    return (client, recorder)
}

/// Decodes a captured request body as a JSON object for key-level assertions.
func jsonObject(_ data: Data?) throws -> [String: Any] {
    let data = try #require(data, "expected a request body")
    let object = try JSONSerialization.jsonObject(with: data)
    return try #require(object as? [String: Any], "expected a JSON object body")
}

/// Parses the query items of a recorded request path (which includes the
/// query string), with percent-encoding resolved.
func queryItems(ofPath path: String) throws -> [String: String] {
    let components = try #require(URLComponents(string: "http://localhost\(path)"))
    var result: [String: String] = [:]
    for item in components.queryItems ?? [] {
        result[item.name] = item.value
    }
    return result
}
