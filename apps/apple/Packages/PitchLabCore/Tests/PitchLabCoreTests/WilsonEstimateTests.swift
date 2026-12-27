import Testing
@testable import PitchLabCore

struct WilsonEstimateTests {
    @Test func webLimitsAndInvalidCounts() throws {
        for (correct, count) in [(1, 0), (0, 0), (-1, 1), (21, 20), (0, -1), (0, Int.max)] {
            #expect(WilsonEstimate(correct: correct, count: count) == nil)
        }
        let half = try #require(WilsonEstimate(correct: 10, count: 20))
        #expect(abs(half.low - 0.2993) < 0.00005)
        #expect(abs(half.high - 0.7007) < 0.00005)
        let none = try #require(WilsonEstimate(correct: 0, count: 20))
        #expect(none.low == 0 && abs(none.high - 0.1611) < 0.00005)
        let all = try #require(WilsonEstimate(correct: 20, count: 20))
        #expect(all.high == 1 && abs(all.low - 0.8389) < 0.00005)
    }
}
