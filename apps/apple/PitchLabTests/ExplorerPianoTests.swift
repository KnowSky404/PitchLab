import SwiftUI
import Testing
@testable import PitchLab

@MainActor
struct ExplorerPianoTests {
    @Test func everyKeyKeepsItsOwnTapArea() throws {
        for scale: CGFloat in [0.8, 1, 1.4] {
            let minimum = ExplorerPiano.minimumWidth(scale: scale)
            for width: CGFloat in [minimum, max(minimum, 362), 740] {
                let size = CGSize(width: width, height: 228 * max(1, scale))
                let keys = ExplorerPiano.keys(in: size, scale: scale)
                try #require(keys.map(\.id) == Array(0..<12))
                let naturals = keys.filter { !$0.sharp }
                let raised = keys.filter(\.sharp)
                try #require(naturals.map(\.id) == [0, 2, 4, 5, 7, 9, 11])
                #expect(raised.map(\.id) == [1, 3, 6, 8, 10])
                func hits(_ x: CGFloat, _ y: CGFloat) -> [Int] {
                    keys.filter { key in
                        key.hitArea.path(in: key.frame).contains(CGPoint(x: x, y: y))
                    }.map(\.id)
                }
                for (index, key) in naturals.enumerated() {
                    #expect(key.frame.width >= 44)
                    #expect(abs(key.frame.minX - CGFloat(index) * width / 7) < 1e-8)
                    #expect(hits(key.frame.midX, 10) == [key.id])
                    for x in [key.frame.minX + 1, key.frame.maxX - 1] {
                        #expect(hits(x, size.height - 44) == [key.id])
                    }
                }
                for (key, edge) in zip(raised, [1, 2, 4, 5, 6]) {
                    #expect(key.frame.width >= 44 && key.frame.height >= 44)
                    #expect(size.height - key.frame.height >= 44)
                    #expect(abs(key.frame.midX - width * CGFloat(edge) / 7) < 1e-8)
                    for x in [key.frame.minX + 1, key.frame.maxX - 1] {
                        #expect(hits(x, 1) == [key.id])
                        #expect(hits(x, key.frame.maxY - 1) == [key.id])
                    }
                    #expect(hits(key.frame.minX + 1, key.frame.maxY + 1) == [key.id - 1])
                    #expect(hits(key.frame.maxX - 1, key.frame.maxY + 1) == [key.id + 1])
                }
            }
        }
    }
}
