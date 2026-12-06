import Foundation
import Testing
import TimelineCore

@Suite("TimeRange")
struct TimeRangeTests {
    @Test("computes a half-open duration")
    func computesDuration() throws {
        let range = try TimeRange(
            start: RationalTime(num: 1, den: 2),
            end: RationalTime(num: 5, den: 6)
        )

        #expect(range.start == (try RationalTime(num: 1, den: 2)))
        #expect(range.end == (try RationalTime(num: 5, den: 6)))
        #expect(range.duration == (try RationalTime(num: 1, den: 3)))
        #expect(!range.isEmpty)
    }

    @Test("rejects a reversed range")
    func rejectsReversedRange() throws {
        let start = try RationalTime(num: 1, den: 2)
        let end = try RationalTime(num: 1, den: 3)

        #expect(throws: TimeRangeError.negativeDuration) {
            _ = try TimeRange(start: start, end: end)
        }
    }

    @Test("allows an empty range")
    func allowsEmptyRange() throws {
        let time = try RationalTime(num: 1, den: 2)
        let range = try TimeRange(start: time, end: time)

        #expect(range.isEmpty)
        #expect(!range.contains(time))
    }

    @Test("contains start but not end")
    func usesHalfOpenBounds() throws {
        let range = try TimeRange(
            start: RationalTime(num: 0, den: 1),
            end: RationalTime(num: 1, den: 2)
        )

        #expect(range.contains(try RationalTime(num: 0, den: 1)))
        #expect(range.contains(try RationalTime(num: 1, den: 4)))
        #expect(!range.contains(try RationalTime(num: 1, den: 2)))
        #expect(!range.contains(try RationalTime(num: 1, den: 1)))
    }

    @Test("rejects a duration that overflows Int64")
    func rejectsOverflowingDuration() throws {
        let start = try RationalTime(num: .min, den: 1)
        let end = try RationalTime(num: .max, den: 1)

        #expect(throws: TimeRangeError.overflow) {
            _ = try TimeRange(start: start, end: end)
        }
    }

    @Test("round-trips through JSON")
    func roundTripsThroughJSON() throws {
        let range = try TimeRange(
            start: RationalTime(num: 1, den: 3),
            end: RationalTime(num: 2, den: 3)
        )
        let data = try JSONEncoder().encode(range)
        let decoded = try JSONDecoder().decode(TimeRange.self, from: data)

        #expect(decoded == range)
    }

    @Test("encodes the documented JSON shape")
    func encodesDocumentedJSONShape() throws {
        let range = try TimeRange(
            start: RationalTime(num: 1, den: 3),
            end: RationalTime(num: 2, den: 3)
        )
        let data = try JSONEncoder().encode(range)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["start", "end"])
        #expect(object["duration"] == nil)
    }

    @Test("rejects a reversed range in JSON")
    func rejectsReversedRangeInJSON() {
        let data = Data(#"{"start": {"num": 1, "den": 1}, "end": {"num": 0, "den": 1}}"#.utf8)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(TimeRange.self, from: data)
        }
    }
}
