import Foundation

/// Where "next chapter" and "previous chapter" go from a position, given the chapters' start times.
public enum ChapterSteps {
    public static func next(_ starts: [Double], from position: Double) -> Double? {
        starts.sorted().first { $0 > position + 0.5 }
    }
    /// The start of this chapter, or of the one before when it only just began (like a music player's back button).
    public static func previous(_ starts: [Double], from position: Double) -> Double? {
        let past = starts.sorted().filter { $0 <= position }
        guard let current = past.last else { return nil }
        return position - current > 3 ? current : (past.dropLast().last ?? current)
    }
}
