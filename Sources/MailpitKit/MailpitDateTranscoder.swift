import Foundation
import OpenAPIRuntime

/// Decodes and encodes Mailpit's date fields.
///
/// Mailpit serialises `time.Time` values with Go's RFC3339Nano layout, which
/// emits fractional seconds only when they are non-zero. OpenAPIRuntime's
/// default `.iso8601` transcoder rejects fractional timestamps and
/// `.iso8601WithFractionalSeconds` rejects whole-second timestamps, so a
/// Mailpit client must accept both variants.
///
/// Pass it via the client configuration:
/// `Client(serverURL:configuration: .init(dateTranscoder: MailpitDateTranscoder()), transport:)`
public struct MailpitDateTranscoder: DateTranscoder, Sendable {

    public init() {}

    public func encode(_ date: Date) throws -> String {
        Self.makeFormatter(fractionalSeconds: true).string(from: date)
    }

    public func decode(_ dateString: String) throws -> Date {
        if let date = Self.makeFormatter(fractionalSeconds: true).date(from: dateString) {
            return date
        }
        if let date = Self.makeFormatter(fractionalSeconds: false).date(from: dateString) {
            return date
        }
        throw DecodingError.dataCorrupted(
            DecodingError.Context(
                codingPath: [],
                debugDescription: "Expected an RFC 3339 date string, got: \(dateString)"
            )
        )
    }

    /// `ISO8601DateFormatter` is documented as thread-safe but is not marked
    /// `Sendable`, so a fresh instance per call keeps strict concurrency clean.
    private static func makeFormatter(fractionalSeconds: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions =
            fractionalSeconds
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter
    }
}
