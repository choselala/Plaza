import Foundation

/// Where a window goes when it takes a video's shape.
public enum FitFrame {
    /// Same width and centre as now; smaller when that would be taller than the screen.
    public static func video(_ aspect: Double, in now: CGRect, screen: CGRect) -> CGRect {
        let width = min(now.width, screen.width, screen.height * aspect)
        return place(CGSize(width: width.rounded(), height: (width / aspect).rounded()), around: now, screen: screen)
    }
    public static func place(_ s: CGSize, around now: CGRect, screen: CGRect) -> CGRect {
        let size = CGSize(width: min(s.width, screen.width), height: min(s.height, screen.height))
        let x = min(max(now.midX - size.width / 2, screen.minX), screen.maxX - size.width)
        let y = min(max(now.midY - size.height / 2, screen.minY), screen.maxY - size.height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
}
