import Foundation

public enum Pillar: String, CaseIterable, Codable, CodingKeyRepresentable, Identifiable, Sendable {
    case physical
    case mental
    case wealth
    case vitality

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .physical: return "Physical"
        case .mental: return "Mental"
        case .wealth: return "Wealth"
        case .vitality: return "Vitality"
        }
    }

    public var archetypeTitle: String {
        switch self {
        case .physical: return "The Vanguard"
        case .mental: return "The Sage"
        case .wealth: return "The Merchant"
        case .vitality: return "The Guardian"
        }
    }

    public var accentHex: String {
        switch self {
        case .physical: return "#ff0055"
        case .mental: return "#00f0ff"
        case .wealth: return "#ffaa00"
        case .vitality: return "#10b981"
        }
    }

    public var symbolName: String {
        switch self {
        case .physical: return "dumbbell.fill"
        case .mental: return "lightbulb.fill"
        case .wealth: return "dollarsign.circle.fill"
        case .vitality: return "heart.fill"
        }
    }
}

public enum TaskScope: String, Codable, Equatable, CaseIterable, Sendable {
    case physical
    case mental
    case wealth
    case vitality
    case general

    public var pillar: Pillar? {
        switch self {
        case .physical: return .physical
        case .mental: return .mental
        case .wealth: return .wealth
        case .vitality: return .vitality
        case .general: return nil
        }
    }

    public init(pillar: Pillar) {
        self = TaskScope(rawValue: pillar.rawValue) ?? .general
    }
}

public enum AppMode: String, Codable, Equatable, CaseIterable, Sendable {
    case tasksOnly = "tasks-only"
    case custom
    case full
}

public enum ExperienceMode: String, Codable, Equatable, CaseIterable, Sendable {
    case challenge
    case tasks
}

public enum ExerciseRank: String, Codable, Equatable, CaseIterable, Sendable {
    case E, D, C, B, A, S

    public var xpMultiplier: Double {
        switch self {
        case .E: return 1.0
        case .D: return 1.2
        case .C: return 1.5
        case .B: return 2.0
        case .A: return 2.5
        case .S: return 3.0
        }
    }
}

public enum ExerciseKind: String, Codable, Equatable, CaseIterable, Sendable {
    case calisthenics
    case gym
}

public struct PillarXP: Codable, Equatable, Sendable {
    public var physical: Int
    public var mental: Int
    public var wealth: Int
    public var vitality: Int

    public init(physical: Int = 0, mental: Int = 0, wealth: Int = 0, vitality: Int = 0) {
        self.physical = max(0, physical)
        self.mental = max(0, mental)
        self.wealth = max(0, wealth)
        self.vitality = max(0, vitality)
    }

    public subscript(pillar: Pillar) -> Int {
        get {
            switch pillar {
            case .physical: return physical
            case .mental: return mental
            case .wealth: return wealth
            case .vitality: return vitality
            }
        }
        set {
            let clamped = max(0, newValue)
            switch pillar {
            case .physical: physical = clamped
            case .mental: mental = clamped
            case .wealth: wealth = clamped
            case .vitality: vitality = clamped
            }
        }
    }

    public var total: Int {
        physical + mental + wealth + vitality
    }
}

public struct AuraConfig: Equatable, Sendable {
    public let name: String
    public let hex: String
    public let pillar: Pillar?

    public init(name: String, hex: String, pillar: Pillar?) {
        self.name = name
        self.hex = hex
        self.pillar = pillar
    }
}

public struct GlobalXPProgress: Equatable, Sendable {
    public let currentLevel: Int
    public let xpInCurrentLevel: Int
    public let xpNeededForNextLevel: Int
    public let progressPercentage: Double

    public init(currentLevel: Int, xpInCurrentLevel: Int, xpNeededForNextLevel: Int, progressPercentage: Double) {
        self.currentLevel = currentLevel
        self.xpInCurrentLevel = xpInCurrentLevel
        self.xpNeededForNextLevel = xpNeededForNextLevel
        self.progressPercentage = progressPercentage
    }
}

public struct AvatarLevelInfo: Equatable, Identifiable, Sendable {
    public var id: Int { level }
    public let level: Int
    public let xpRequired: Int
    public let assetName: String

    public init(level: Int, xpRequired: Int, assetName: String) {
        self.level = level
        self.xpRequired = xpRequired
        self.assetName = assetName
    }
}

public struct AvatarLevelProgress: Equatable, Sendable {
    public let currentLevel: Int
    public let nextLevel: Int?
    public let xpInLevel: Int
    public let xpToNextLevel: Int
    public let progressPercent: Double
    public let currentAssetName: String
    public let nextAssetName: String?
    public let isMaxLevel: Bool
    public let message: String

    public init(
        currentLevel: Int,
        nextLevel: Int?,
        xpInLevel: Int,
        xpToNextLevel: Int,
        progressPercent: Double,
        currentAssetName: String,
        nextAssetName: String?,
        isMaxLevel: Bool,
        message: String
    ) {
        self.currentLevel = currentLevel
        self.nextLevel = nextLevel
        self.xpInLevel = xpInLevel
        self.xpToNextLevel = xpToNextLevel
        self.progressPercent = progressPercent
        self.currentAssetName = currentAssetName
        self.nextAssetName = nextAssetName
        self.isMaxLevel = isMaxLevel
        self.message = message
    }
}

public enum ProgressionEngine {
    public static let totalAvatarLevels = 16
    public static let challengeDurationDays = 15

    public static func calculatePillarLevel(xp: Int) -> Int {
        let level = Int(floor(pow(Double(max(0, xp)) / 100.0, 1.0 / 1.5)))
        return max(1, level)
    }

    public static func calculateGlobalLevel(totalXP: Int) -> Int {
        let level = Int(floor(pow(Double(max(0, totalXP)) / 100.0, 1.0 / 1.5)))
        return max(1, level)
    }

    public static func globalXPProgress(totalXP: Int) -> GlobalXPProgress {
        let clampedXP = max(0, totalXP)
        let currentLevel = calculateGlobalLevel(totalXP: clampedXP)
        let xpForCurrent = Int(floor(100.0 * pow(Double(currentLevel), 1.5)))
        let xpForNext = Int(floor(100.0 * pow(Double(currentLevel + 1), 1.5)))
        let xpInCurrent = max(0, clampedXP - xpForCurrent)
        let xpNeeded = max(1, xpForNext - xpForCurrent)
        let pct = min(100.0, max(0.0, (Double(xpInCurrent) / Double(xpNeeded)) * 100.0))
        return GlobalXPProgress(
            currentLevel: currentLevel,
            xpInCurrentLevel: xpInCurrent,
            xpNeededForNextLevel: xpNeeded,
            progressPercentage: pct
        )
    }

    public static func dominantAura(for pillarXP: PillarXP) -> AuraConfig {
        if pillarXP.total == 0 {
            return AuraConfig(name: "Neutral", hex: "#71717a", pillar: nil)
        }
        let ordered: [(Pillar, Int)] = [
            (.physical, pillarXP.physical),
            (.mental, pillarXP.mental),
            (.wealth, pillarXP.wealth),
            (.vitality, pillarXP.vitality),
        ].sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return Pillar.allCases.firstIndex(of: lhs.0) ?? 0 < Pillar.allCases.firstIndex(of: rhs.0) ?? 0
        }
        guard let top = ordered.first, top.1 > 0 else {
            return AuraConfig(name: "Neutral", hex: "#71717a", pillar: nil)
        }
        switch top.0 {
        case .physical: return AuraConfig(name: "Crimson", hex: "#ff0055", pillar: .physical)
        case .mental: return AuraConfig(name: "Azure", hex: "#00f0ff", pillar: .mental)
        case .wealth: return AuraConfig(name: "Radiant Gold", hex: "#ffaa00", pillar: .wealth)
        case .vitality: return AuraConfig(name: "Emerald", hex: "#10b981", pillar: .vitality)
        }
    }

    public static func userTitle(globalLevel: Int, dominantPillar: Pillar?) -> String {
        let rank: String
        if globalLevel >= 50 {
            rank = "Ascendant"
        } else if globalLevel >= 25 {
            rank = "Champion"
        } else if globalLevel >= 10 {
            rank = "Warrior"
        } else if globalLevel >= 5 {
            rank = "Novice"
        } else {
            rank = "Initiate"
        }

        guard let pillar = dominantPillar else { return rank }
        let suffix: String
        switch pillar {
        case .physical: suffix = "Vanguard"
        case .mental: suffix = "Sage"
        case .wealth: suffix = "Merchant"
        case .vitality: suffix = "Guardian"
        }
        return "\(rank) \(suffix)"
    }

    public static let avatarLevels: [AvatarLevelInfo] = (1...totalAvatarLevels).map { level in
        let required: Int
        if level == 1 {
            required = 0
        } else if level == 2 {
            required = 10
        } else {
            required = Int(floor(1.15 * pow(Double(level), 3.0)))
        }
        let assetIndex = level == 16 ? 17 : level
        return AvatarLevelInfo(level: level, xpRequired: required, assetName: "avatar-\(assetIndex)")
    }

    public static func avatarMessage(for level: Int) -> String {
        if level <= 3 { return "Your journey begins... Keep pushing!" }
        if level <= 6 { return "You're building momentum!" }
        if level <= 9 { return "Halfway there — stay disciplined!" }
        if level <= 12 { return "The real challenge starts now!" }
        if level <= 14 { return "You're in the final stretch!" }
        return "MAXIMUM EVOLUTION ACHIEVED!"
    }

    public static func avatarLevelProgress(totalXP: Int) -> AvatarLevelProgress {
        let clampedXP = max(0, totalXP)
        let current = avatarLevels.last(where: { clampedXP >= $0.xpRequired }) ?? avatarLevels[0]
        let next = current.level < totalAvatarLevels ? avatarLevels[current.level] : nil

        let xpInLevel = max(0, clampedXP - current.xpRequired)
        let xpToNext = next.map { max(1, $0.xpRequired - current.xpRequired) } ?? 0
        let percent: Double
        if let next, xpToNext > 0 {
            let raw = (Double(xpInLevel) / Double(next.xpRequired - current.xpRequired)) * 100.0
            percent = min(100.0, max(0.0, raw))
        } else {
            percent = 100.0
        }

        return AvatarLevelProgress(
            currentLevel: current.level,
            nextLevel: next?.level,
            xpInLevel: xpInLevel,
            xpToNextLevel: xpToNext,
            progressPercent: percent,
            currentAssetName: current.assetName,
            nextAssetName: next?.assetName,
            isMaxLevel: current.level == totalAvatarLevels,
            message: avatarMessage(for: current.level)
        )
    }

    public static func workoutSetXP(rank: ExerciseRank, streak: Int, comboCount: Int) -> Int {
        let baseXP = 10.0
        let streakBonus = min(Double(max(0, streak)) * 0.05, 0.5)
        let comboBonus = min(Double(max(0, comboCount)) * 0.10, 0.5)
        return Int((baseXP * rank.xpMultiplier * (1.0 + streakBonus + comboBonus)).rounded())
    }

    public static func generalPillarShare(totalXP: Int) -> Int {
        Int(ceil(Double(max(0, totalXP)) / 4.0))
    }
}
