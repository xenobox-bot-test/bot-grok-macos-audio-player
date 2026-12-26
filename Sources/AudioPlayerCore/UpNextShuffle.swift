import Foundation

public enum UpNextShuffle {
    public static func shuffledIDs<G: RandomNumberGenerator>(_ upcomingIDs: [UUID], using generator: inout G) -> [UUID] {
        guard upcomingIDs.count >= 2 else { return upcomingIDs }
        for _ in 0..<16 {
            let candidate = upcomingIDs.shuffled(using: &generator)
            if candidate != upcomingIDs { return candidate }
        }
        var rotated = upcomingIDs
        rotated.append(rotated.removeFirst())
        return rotated
    }

    public static func shuffledIDs(_ upcomingIDs: [UUID]) -> [UUID] {
        var generator = SystemRandomNumberGenerator()
        return shuffledIDs(upcomingIDs, using: &generator)
    }

    public static func shuffledText(count: Int) -> String {
        count == 1 ? "Shuffled Up Next (1 track)" : "Shuffled Up Next (\(count) tracks)"
    }

    public static let restoredText = "Restored the Up Next order from before the shuffle"

    public static func buttonHelp(upcomingCount: Int) -> String {
        upcomingCount < 2 ? "Up Next needs at least two tracks to shuffle" : "Shuffle the \(upcomingCount) tracks in Up Next without changing the track playing"
    }
}
