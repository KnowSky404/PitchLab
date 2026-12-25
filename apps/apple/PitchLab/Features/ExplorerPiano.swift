import SwiftUI

/// A single octave, ordered by pitch. Sharps occupy the gaps between natural
/// notes except E–F and B–C. Only the lower, exposed parts carry white-key text.
struct ExplorerPiano {
    // Leave a point above the 44 pt target for layout and accessibility frame rounding.
    private static func minimumSharpWidth(scale: CGFloat) -> CGFloat { 45 * max(1, scale) }

    static func minimumWidth(scale: CGFloat) -> CGFloat { 7 * (minimumSharpWidth(scale: scale) + 4) }

    struct Key: Identifiable {
        let id: Int
        let frame: CGRect
        let sharp: Bool
        let hitArea: HitArea
    }

    /// Cut the black keys out of the natural keys' hit regions. Both layers
    /// use the same measurements, including the corners of the raised keys.
    struct HitArea: Shape {
        var left: CGFloat = 0
        var right: CGFloat = 0
        var depth: CGFloat = 0

        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + depth))
            path.addLine(to: CGPoint(x: rect.minX + left, y: rect.minY + depth))
            path.addLine(to: CGPoint(x: rect.minX + left, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - right, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - right, y: rect.minY + depth))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + depth))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
            return path
        }
    }

    static func keys(in size: CGSize, scale: CGFloat) -> [Key] {
        let naturals = [0, 2, 4, 5, 7, 9, 11]
        let step = size.width / 7
        let width = max(minimumSharpWidth(scale: scale), size.width * 0.09)
        let depth = size.height * 0.58
        var keys: [Key] = []
        for (i, pitch) in naturals.enumerated() {
            let x = CGFloat(i) * step
            let raisedLeft = i > 0 && pitch - naturals[i - 1] == 2
            let raisedRight = i + 1 < naturals.count && naturals[i + 1] - pitch == 2
            let cut = HitArea(left: raisedLeft ? width / 2 : 0,
                              right: raisedRight ? width / 2 : 0, depth: depth)
            keys.append(Key(id: pitch, frame: CGRect(x: x, y: 0, width: step, height: size.height),
                            sharp: false, hitArea: cut))
            if raisedRight {
                let frame = CGRect(x: x + step - width / 2, y: 0, width: width, height: depth)
                keys.append(Key(id: pitch + 1, frame: frame, sharp: true, hitArea: HitArea()))
            }
        }
        return keys
    }
}
