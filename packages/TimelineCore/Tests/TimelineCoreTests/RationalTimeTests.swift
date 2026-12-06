import Foundation
import Testing
import TimelineCore

@Suite("RationalTime")
struct RationalTimeTests {
    @Test("normalizes by gcd")
    func normalizesCommonFactors() throws {
        let half = try RationalTime(num: 2, den: 4)
        let equivalent = try RationalTime(num: 50, den: 100)

        #expect(half.num == 1)
        #expect(half.den == 2)
        #expect(half == equivalent)
    }

    @Test("canonicalizes zero")
    func normalizesZero() throws {
        let zero = try RationalTime(num: 0, den: 99)

        #expect(zero.num == 0)
        #expect(zero.den == 1)
        #expect(zero == RationalTime.zero)
    }

    @Test("keeps the sign in the numerator")
    func keepsSignInNumerator() throws {
        let value = try RationalTime(num: -2, den: 4)

        #expect(value.num == -1)
        #expect(value.den == 2)
    }

    @Test("normalizes Int64.min without trapping")
    func handlesInt64Min() throws {
        let value = try RationalTime(num: .min, den: 2)

        #expect(value.num == Int64.min / 2)
        #expect(value.den == 1)
    }

    @Test("rejects non-positive denominators", arguments: [0, -1, Int64.min])
    func rejectsNonPositiveDenominator(den: Int64) {
        #expect(throws: RationalTimeError.nonPositiveDenominator(den)) {
            _ = try RationalTime(num: 1, den: den)
        }
    }

    @Test("compares exact values when cross products exceed Int64")
    func comparesWideProductsExactly() throws {
        let larger = try RationalTime(num: .max - 1, den: .max)
        let smaller = try RationalTime(num: .max - 2, den: .max - 1)

        #expect(larger > smaller)
        #expect(smaller < larger)
        #expect(larger != smaller)
    }

    @Test("compares negative and zero values")
    func comparesNegativeAndZero() throws {
        let negative = try RationalTime(num: -1, den: 2)
        let positive = try RationalTime(num: 1, den: 2)

        #expect(negative < RationalTime.zero)
        #expect(RationalTime.zero < positive)
        #expect(negative < positive)
    }

    @Test("compares products with different high words")
    func comparesDifferentHighWords() throws {
        let base = Int64(1) << 40
        let smaller = try RationalTime(num: base + 1, den: base)
        let larger = try RationalTime(num: base, den: base - 1)
        let negatedLarger = try -larger
        let negatedSmaller = try -smaller

        #expect(smaller < larger)
        #expect(negatedLarger < negatedSmaller)
    }

    @Test("adds fractions")
    func addsFractions() throws {
        let sum = try RationalTime(num: 1, den: 2) + RationalTime(num: 1, den: 3)

        #expect(sum == (try RationalTime(num: 5, den: 6)))
    }

    @Test("reduces the result after addition")
    func reducesAfterAddition() throws {
        let sum = try RationalTime(num: 1, den: 6) + RationalTime(num: 1, den: 3)

        #expect(sum == (try RationalTime(num: 1, den: 2)))
    }

    @Test("uses the least common denominator")
    func usesLeastCommonDenominator() throws {
        let sum = try RationalTime(num: 1, den: 6) + RationalTime(num: 1, den: 10)

        #expect(sum == (try RationalTime(num: 4, den: 15)))
    }

    @Test("subtracts fractions")
    func subtractsFractions() throws {
        let difference = try RationalTime(num: 5, den: 6) - RationalTime(num: 1, den: 2)

        #expect(difference == (try RationalTime(num: 1, den: 3)))
    }

    @Test("subtracts a negative fraction")
    func subtractsNegativeFraction() throws {
        let difference = try RationalTime(num: 1, den: 2) - RationalTime(num: -1, den: 3)

        #expect(difference == (try RationalTime(num: 5, den: 6)))
    }

    @Test("produces a negative difference")
    func producesNegativeDifference() throws {
        let difference = try RationalTime(num: 1, den: 3) - RationalTime(num: 1, den: 2)

        #expect(difference == (try RationalTime(num: -1, den: 6)))
    }

    @Test("cancels large equal values")
    func cancelsLargeEqualValues() throws {
        let value = try RationalTime(num: .max - 1, den: .max)
        let negated = try -value
        let sum = try value + negated

        #expect(sum == .zero)
    }

    @Test("throws on addition overflow")
    func throwsOnAdditionOverflow() throws {
        let maximum = try RationalTime(num: .max, den: 1)
        let one = try RationalTime(num: 1, den: 1)

        #expect(throws: RationalTimeError.overflow) {
            _ = try maximum + one
        }
    }

    @Test("throws on subtraction overflow")
    func throwsOnSubtractionOverflow() throws {
        let minimum = try RationalTime(num: .min, den: 1)
        let one = try RationalTime(num: 1, den: 1)

        #expect(throws: RationalTimeError.overflow) {
            _ = try minimum - one
        }
    }

    @Test("throws when the left cross product overflows")
    func throwsOnLeftProductOverflow() throws {
        let maximum = try RationalTime(num: .max, den: 1)
        let half = try RationalTime(num: 1, den: 2)

        #expect(throws: RationalTimeError.overflow) {
            _ = try maximum + half
        }
    }

    @Test("throws when the right cross product overflows")
    func throwsOnRightProductOverflow() throws {
        let maximum = try RationalTime(num: .max, den: 1)
        let half = try RationalTime(num: 1, den: 2)

        #expect(throws: RationalTimeError.overflow) {
            _ = try half + maximum
        }
    }

    @Test("throws when the common denominator overflows")
    func throwsOnDenominatorOverflow() throws {
        let left = try RationalTime(num: 1, den: .max - 1)
        let right = try RationalTime(num: -1, den: .max - 2)

        #expect(throws: RationalTimeError.overflow) {
            _ = try left + right
        }
    }

    @Test("negates values")
    func negatesValues() throws {
        let value = try RationalTime(num: 1, den: 2)
        let negated = try -value

        #expect(negated == (try RationalTime(num: -1, den: 2)))
    }

    @Test("throws when negating Int64.min")
    func throwsWhenNegatingInt64Min() throws {
        let minimum = try RationalTime(num: .min, den: 1)

        #expect(throws: RationalTimeError.overflow) {
            _ = try -minimum
        }
    }

    @Test("round-trips through JSON")
    func roundTripsThroughJSON() throws {
        let value = try RationalTime(num: -3, den: 7)
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(RationalTime.self, from: data)

        #expect(decoded == value)
    }

    @Test("encodes the documented JSON shape")
    func encodesDocumentedJSONShape() throws {
        let data = try JSONEncoder().encode(try RationalTime(num: 3, den: 4))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(Set(object.keys) == ["num", "den"])
        #expect((object["num"] as? NSNumber)?.int64Value == 3)
        #expect((object["den"] as? NSNumber)?.int64Value == 4)
    }

    @Test("decodes and normalizes JSON")
    func decodesAndNormalizesJSON() throws {
        let data = Data(#"{"num": 2, "den": 4}"#.utf8)
        let decoded = try JSONDecoder().decode(RationalTime.self, from: data)

        #expect(decoded == (try RationalTime(num: 1, den: 2)))
    }

    @Test("rejects a zero denominator in JSON")
    func rejectsZeroDenominatorInJSON() {
        let data = Data(#"{"num": 1, "den": 0}"#.utf8)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(RationalTime.self, from: data)
        }
    }

    @Test("uses value equality in sets")
    func hashesEqualValues() throws {
        let values: Set<RationalTime> = [
            try RationalTime(num: 1, den: 2),
            try RationalTime(num: 2, den: 4),
            try RationalTime(num: 50, den: 100)
        ]

        #expect(values.count == 1)
    }
}
