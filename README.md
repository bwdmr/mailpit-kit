# MailpitKit

A Swift client for the [Mailpit](https://github.com/axllent/mailpit) REST API,
generated from its OpenAPI specification. Built for writing email assertions
in integration tests — plays nicely with the Vapor ecosystem (SwiftNIO,
AsyncHTTPClient) without depending on Vapor itself.

Validated against Mailpit v1.30.1.

## Usage

```swift
import MailpitKit
import OpenAPIAsyncHTTPClient

let client = Client(
    serverURL: URL(string: "http://localhost:8025")!,
    configuration: .init(dateTranscoder: MailpitDateTranscoder()),
    transport: AsyncHTTPClientTransport()
)

// the message your app just sent
let message = try await client.getMessageParams(
    .init(path: .init(id: "latest"))
).ok.body.json

#expect(message.subject == "Welcome aboard")
```

The `MailpitDateTranscoder` is not optional decoration — Mailpit emits
RFC 3339 dates with and without fractional seconds, and the default
transcoder rejects one of the two.

#### Regenerate Openapi Specification
_run the command to lint the modified openapi.json_

```sh
nerdctl run --rm \
  -v "$PWD/Sources/MailpitKit/openapi.json:/openapi.json:ro" \
  -v "$PWD/Sources/MailpitKit/redocly.yaml:/redocly.yaml:ro" \
  node:22 \
  npx @redocly/cli lint /openapi.json \
    --config=/redocly.yaml
```



#### Regenerate Project Files
_using the build time generation based output results in the generated files to be present **only** in the build folder_
_run the command to generate files using the openapi generator plugin_

```sh
swift package plugin \
  --allow-writing-to-package-directory \
  generate-code-from-openapi
```



#### Reset Generation
_in any case the build process stops working reset it._

```sh
rm -rf .build
rm -rf .swiftpm
rm -rf ~/Library/Developer/Xcode/DerivedData/mailpit-kit-*
```
