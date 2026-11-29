import Foundation

/// Matches the existing mobile `calcXpFromDifficulty` for integer difficulties.
/// This is independent of the desktop race and quit-habit scoring systems.
public enum TaskXP {
    public static func reward(difficulty: Int) -> Int {
        5 + min(10, max(1, difficulty)) * 8
    }
}
