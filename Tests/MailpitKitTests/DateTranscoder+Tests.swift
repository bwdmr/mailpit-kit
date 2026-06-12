import Foundation
import MailpitKit
import Testing

@Suite("MailpitDateTranscoder")
struct DateTranscoderTests {

    let transcoder = MailpitDateTranscoder()

    @Test("decodes timestamps with fractional seconds (RFC3339Nano)")
    func decodesFractional() throws {
        let date = try transcoder.decode("2026-06-12T07:41:23.456789Z")
        let whole = try transcoder.decode("2026-06-12T07:41:23Z")
        #expect(abs(date.timeIntervalSince(whole) - 0.456789) < 0.001)
    }

    @Test("decodes timestamps without fractional seconds (Go omits zero nanos)")
    func decodesWholeSeconds() throws {
        // Must not throw — this is the case the default .iso8601WithFractionalSeconds rejects
        _ = try transcoder.decode("2026-06-12T07:41:23Z")
    }

    @Test("decodes timezone offsets")
    func decodesOffsets() throws {
        let offset = try transcoder.decode("2026-06-12T09:41:23.5+02:00")
        let utc = try transcoder.decode("2026-06-12T07:41:23.5Z")
        #expect(abs(offset.timeIntervalSince(utc)) < 0.001)
    }

    @Test("decodes Go's zero time (unset dates)")
    func decodesZeroTime() throws {
        _ = try transcoder.decode("0001-01-01T00:00:00Z")
    }

    @Test("encode/decode round-trips to the same instant")
    func roundTrips() throws {
        let original = try transcoder.decode("2026-06-12T07:41:23.123Z")
        let decoded = try transcoder.decode(try transcoder.encode(original))
        #expect(abs(decoded.timeIntervalSince(original)) < 0.001)
    }

    @Test("rejects non-date input")
    func rejectsGarbage() {
        #expect(throws: (any Error).self) {
            _ = try transcoder.decode("not-a-date")
        }
        #expect(throws: (any Error).self) {
            _ = try transcoder.decode("12.06.2026 07:41")
        }
    }
}
