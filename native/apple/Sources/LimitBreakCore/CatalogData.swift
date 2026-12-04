import Foundation

public struct SenseiInfo: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let chapterNumber: Int
    public let name: String
    public let title: String
    public let quote: String
    public let accentHex: String
    public let wallpaperAsset: String?
    public let isAvailable: Bool
    public let requiresPasscode: Bool

    public init(
        id: String,
        chapterNumber: Int,
        name: String,
        title: String,
        quote: String,
        accentHex: String,
        wallpaperAsset: String?,
        isAvailable: Bool,
        requiresPasscode: Bool
    ) {
        self.id = id
        self.chapterNumber = chapterNumber
        self.name = name
        self.title = title
        self.quote = quote
        self.accentHex = accentHex
        self.wallpaperAsset = wallpaperAsset
        self.isAvailable = isAvailable
        self.requiresPasscode = requiresPasscode
    }
}

public struct CatalogExercise: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let muscleGroup: String
    public let kind: ExerciseKind
    public let difficultyRank: ExerciseRank
    public let description: String

    public init(
        id: String,
        name: String,
        muscleGroup: String,
        kind: ExerciseKind,
        difficultyRank: ExerciseRank,
        description: String
    ) {
        self.id = id
        self.name = name
        self.muscleGroup = muscleGroup
        self.kind = kind
        self.difficultyRank = difficultyRank
        self.description = description
    }
}

public struct RoutineExercise: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let exerciseID: String
    public var customName: String?
    public var sets: Int
    public var reps: Int
    public var order: Int

    public init(
        id: String = UUID().uuidString,
        exerciseID: String,
        customName: String? = nil,
        sets: Int = 3,
        reps: Int = 10,
        order: Int = 0
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.customName = customName
        self.sets = min(10, max(1, sets))
        self.reps = min(100, max(1, reps))
        self.order = order
    }
}

public struct WorkoutRoutine: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public let isCustom: Bool
    public var exercises: [RoutineExercise]

    public init(id: String = UUID().uuidString, name: String, isCustom: Bool, exercises: [RoutineExercise]) {
        self.id = id
        self.name = name
        self.isCustom = isCustom
        self.exercises = exercises
    }
}

public struct BattleLogEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let workoutName: String
    public let xpEarned: Int

    public init(id: String = UUID().uuidString, date: Date = Date(), workoutName: String, xpEarned: Int) {
        self.id = id
        self.date = date
        self.workoutName = workoutName
        self.xpEarned = max(0, xpEarned)
    }
}

public struct DailyCoreQuest: Identifiable, Equatable, Sendable {
    public let id: String
    public let pillar: Pillar
    public let questDescription: String
    public let xpReward: Int

    public init(id: String, pillar: Pillar, questDescription: String, xpReward: Int) {
        self.id = id
        self.pillar = pillar
        self.questDescription = questDescription
        self.xpReward = xpReward
    }
}

public struct AchievementDef: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let description: String
    public let symbolName: String
    public let accentHex: String

    public init(id: String, title: String, description: String, symbolName: String, accentHex: String) {
        self.id = id
        self.title = title
        self.description = description
        self.symbolName = symbolName
        self.accentHex = accentHex
    }

    public func isSatisfied(by state: LimitBreakState) -> Bool {
        guard let profile = state.profile else { return false }
        switch id {
        case "a_first_blood":
            return profile.pillarXP.physical > 0
        case "a_dedication":
            return profile.currentStreak >= 3
        case "a_power_over_9000":
            return profile.globalLevel >= 5
        case "a_creator":
            return !state.customWorkouts.isEmpty
        case "a_mastery":
            return profile.pillarXP.total >= 10_000 || profile.pillarXP.physical >= 10_000
        case "a_balanced_warrior":
            return Pillar.allCases.allSatisfy {
                ProgressionEngine.calculatePillarLevel(xp: profile.pillarXP[$0]) >= 5
            }
        default:
            return false
        }
    }
}

public struct SkillNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let description: String
    public let requiredLevel: Int
    public let requiredNodeIDs: [String]

    public init(id: String, name: String, description: String, requiredLevel: Int, requiredNodeIDs: [String]) {
        self.id = id
        self.name = name
        self.description = description
        self.requiredLevel = requiredLevel
        self.requiredNodeIDs = requiredNodeIDs
    }
}

public struct SkillTreeDef: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let accentHex: String
    public let pillar: Pillar
    public let nodes: [SkillNode]

    public init(id: String, name: String, accentHex: String, pillar: Pillar, nodes: [SkillNode]) {
        self.id = id
        self.name = name
        self.accentHex = accentHex
        self.pillar = pillar
        self.nodes = nodes
    }
}

public enum LimitBreakCatalog {
    public static let secretModePasscode = "007BOND"

    public static let senseis: [SenseiInfo] = [
        SenseiInfo(
            id: "sensei_2",
            chapterNumber: 1,
            name: "Xander Volt",
            title: "Vanguard Protocol",
            quote: "\"Weakness is a choice. Today, you choose strength.\"",
            accentHex: "#ff0055",
            wallpaperAsset: "avatar-18",
            isAvailable: true,
            requiresPasscode: false
        ),
        SenseiInfo(
            id: "sensei_1",
            chapterNumber: 2,
            name: "Becoming Bane",
            title: "The Blueprint",
            quote: "\"You merely adopted the dark; I was born in it, molded by it.\"",
            accentHex: "#00f0ff",
            wallpaperAsset: "wallpaper-bane",
            isAvailable: false,
            requiresPasscode: false
        ),
        SenseiInfo(
            id: "sensei_4",
            chapterNumber: 3,
            name: "Becoming John Wick",
            title: "Focus & Willpower",
            quote: "\"I need a weapon.\"",
            accentHex: "#a855f7",
            wallpaperAsset: "wallpaper-wick",
            isAvailable: false,
            requiresPasscode: false
        ),
        SenseiInfo(
            id: "sensei_3",
            chapterNumber: 0,
            name: "LOCKED IN",
            title: "Top Secret (Invite Only)",
            quote: "\"Classified.\"",
            accentHex: "#ffaa00",
            wallpaperAsset: nil,
            isAvailable: true,
            requiresPasscode: true
        ),
    ]

    public static let exercises: [CatalogExercise] = [
        CatalogExercise(
            id: "ex_1",
            name: "Standard Push-up",
            muscleGroup: "Chest",
            kind: .calisthenics,
            difficultyRank: .E,
            description: "The foundation of all pushing strength. Keep your core tight."
        ),
        CatalogExercise(
            id: "ex_2",
            name: "Diamond Push-up",
            muscleGroup: "Triceps",
            kind: .calisthenics,
            difficultyRank: .D,
            description: "Hands close together under the chest. Focuses heavily on the triceps."
        ),
        CatalogExercise(
            id: "ex_3",
            name: "Pull-up",
            muscleGroup: "Back",
            kind: .calisthenics,
            difficultyRank: .C,
            description: "Pull your body up until your chin clears the bar. The ultimate back builder."
        ),
        CatalogExercise(
            id: "ex_4",
            name: "Muscle-up",
            muscleGroup: "Full Body",
            kind: .calisthenics,
            difficultyRank: .A,
            description: "Explosive pull-up transitioning into a straight bar dip."
        ),
        CatalogExercise(
            id: "ex_5",
            name: "Barbell Bench Press",
            muscleGroup: "Chest",
            kind: .gym,
            difficultyRank: .D,
            description: "Classic horizontal push for maximum pec development."
        ),
        CatalogExercise(
            id: "ex_6",
            name: "Barbell Squat",
            muscleGroup: "Legs",
            kind: .gym,
            difficultyRank: .C,
            description: "The king of all leg exercises. Go below parallel if mobility allows."
        ),
        CatalogExercise(
            id: "ex_7",
            name: "Deadlift",
            muscleGroup: "Back/Legs",
            kind: .gym,
            difficultyRank: .B,
            description: "Pick heavy stuff off the floor. Builds the entire posterior chain."
        ),
    ]

    public static func exercise(id: String) -> CatalogExercise? {
        exercises.first { $0.id == id }
    }

    public static let presetWorkouts: [WorkoutRoutine] = [
        WorkoutRoutine(
            id: "w_1",
            name: "Beginner Push Routine",
            isCustom: false,
            exercises: [
                RoutineExercise(id: "we_1", exerciseID: "ex_1", sets: 3, reps: 10, order: 1),
                RoutineExercise(id: "we_2", exerciseID: "ex_2", sets: 3, reps: 8, order: 2),
            ]
        ),
        WorkoutRoutine(
            id: "w_2",
            name: "The Iron Path (Full Body)",
            isCustom: false,
            exercises: [
                RoutineExercise(id: "we_3", exerciseID: "ex_6", sets: 4, reps: 8, order: 1),
                RoutineExercise(id: "we_4", exerciseID: "ex_5", sets: 4, reps: 8, order: 2),
                RoutineExercise(id: "we_5", exerciseID: "ex_7", sets: 3, reps: 5, order: 3),
            ]
        ),
    ]

    public static let coreQuests: [DailyCoreQuest] = [
        DailyCoreQuest(id: "q_1", pillar: .physical, questDescription: "30 Pushups, 30 Squats, 30 Situps", xpReward: 50),
        DailyCoreQuest(id: "q_2", pillar: .vitality, questDescription: "Drink 1.5L of Water", xpReward: 30),
        DailyCoreQuest(id: "q_3", pillar: .mental, questDescription: "Learn 1 new concept about a topic you're passionate about", xpReward: 50),
        DailyCoreQuest(id: "q_4", pillar: .wealth, questDescription: "1 Hour of Focused Work", xpReward: 80),
    ]

    public static let mainTasks: [Pillar: [String]] = [
        .physical: [
            "Do 10 Pushups (or knee pushups).",
            "Do 20 Squats.",
            "Complete 1 Push Day (chest/shoulders/triceps focused).",
            "Complete 1 Pull Day (back/biceps focused).",
            "Complete 1 Leg Day.",
            "Complete 1 Active Recovery Day (15+ mins of yoga or mobility stretching).",
            "Complete a 2.5km run (or a 45-minute brisk walk).",
            "Core burnout: Do 3 sets of planks, holding each to maximum failure.",
            "Complete a 15-minute high-intensity interval training (HIIT) session.",
            "The Century Mark: Do 50 pushups and 50 squats cumulatively throughout the day.",
            "Complete a 5km run (or hit 12,000 steps in one day).",
            "Try a completely new physical activity (bouldering, a martial arts class, swimming laps).",
            "Complete a heavy compound lifting session OR an advanced calisthenics routine.",
            "Endurance check: Complete 1 hour of continuous, unbroken cardio (cycling, running, or fast rucking).",
            "The \"Half-Murph\" Challenge: 800m run, 50 pull-ups (or inverted rows), 100 pushups, 150 squats, 800m run.",
        ],
        .mental: [
            "Read 5 pages of a non-fiction or educational book.",
            "Sit in complete silence or meditate for 5 minutes.",
            "Brain dump: Write down 3 main goals for the week and map out the first steps.",
            "Learn 5 new words in a foreign language or research a brand new concept.",
            "Morning clarity: No social media or email for the first hour after waking up.",
            "Read 15 pages of a book.",
            "Journal for 10 minutes about a current obstacle in your life and how to solve it.",
            "Meditate for 15 uninterrupted minutes.",
            "Complete a 1-hour \"Deep Work\" session (phone in another room, single-task focus).",
            "Watch an educational documentary or listen to a dense, informative podcast instead of entertainment.",
            "Digital detox: Absolutely no screens 2 hours before going to sleep.",
            "The Feynman Technique: Teach a complex concept you recently learned to someone else (or write an essay explaining it).",
            "Complete a 2-hour \"Deep Work\" session.",
            "24-hour social media and entertainment fast.",
            "The Scholar: Read 50+ pages of a dense book in one sitting, followed immediately by a 20-minute reflection meditation.",
        ],
        .vitality: [
            "Drink 1 large glass of water immediately upon waking up.",
            "Get outside for at least 15 minutes of direct sunlight.",
            "Eat at least one serving of dark green vegetables today.",
            "No caffeine consumption after 2:00 PM.",
            "Hydration check: Drink 2.5 to 3 liters of water throughout the day.",
            "Prioritize rest: Get into bed early enough to secure exactly 8 hours of sleep.",
            "Cook a healthy, whole-food meal entirely from scratch.",
            "Take a 30-second cold shower at the end of your regular warm shower.",
            "Consume strictly zero processed sugar for 24 hours.",
            "Spend 20 minutes walking in nature (park, forest, beach) without looking at your phone.",
            "Meal prep: Batch cook healthy lunches or dinners for the next 3 days.",
            "Take a full 2-minute cold shower.",
            "Do a 15-minute wind-down stretching routine right before bed.",
            "Consume absolutely zero processed foods or takeout for 48 hours (whole foods only).",
            "The Perfect Vitality Day: 8 hours of sleep, 3 liters of water, zero sugar/processed food, 15 minutes of morning sunlight, and a 3-minute cold shower.",
        ],
        .wealth: [
            "The Baseline: Log into all your accounts and calculate your exact current net worth. (You can't manage what you don't measure).",
            "The Brain dump: Write down 10 ideas for a side hustle, product, or service you could potentially charge money for—no matter how silly they seem.",
            "Market Research: Pick your best idea from Task 2 and find 3 people or companies who are already doing it successfully. Take notes on how they do it.",
            "Skill Audit: Write down 3 skills you currently possess that people pay for, and identify 1 new \"high-income\" skill you need to learn.",
            "The Micro-Offer: Define one specific service or product you can offer right now, and write down exactly what you would charge for it.",
            "Digital Storefront: Update your LinkedIn profile, resume, or portfolio to actively highlight the value and skills you identified in Task 4.",
            "Cold Outreach Lv. 1: Send one professional message or email to someone you want to work with, learn from, or eventually sell to.",
            "Upskill Sprint: Spend 1 entirely uninterrupted hour learning a specific tool or concept related to your high-income skill (e.g., a tutorial on SEO, coding, copywriting, or sales).",
            "Public Proof: Publish one piece of content (a post, short video, or article) that showcases your expertise or documents what you are currently building.",
            "The Hitlist: Build a spreadsheet with 10 actual, contactable prospects (potential clients, employers, or customers) for your offer.",
            "Cold Outreach Lv. 2: Send tailored, high-effort pitches to 5 of the prospects on your hitlist.",
            "The Builder's Block: Spend 2 uninterrupted hours strictly building your MVP (Minimum Viable Product) or writing out the exact fulfillment process for your service.",
            "The Follow-Up: Follow up with everyone you pitched in Task 7 and Task 11 who hasn't responded. (Often the hardest mental block to push through).",
            "The Direct Ask: Look someone in the eye (or get on a phone/Zoom call) and directly ask for a sale, a raise, or a paid contract. You must face a \"yes\" or \"no\" directly.",
            "The Launch: Officially launch your product to the public, secure your first paying client for your new service, or land an interview/contract for a higher-paying role.",
        ],
    ]

    public static let skillTrees: [SkillTreeDef] = [
        SkillTreeDef(
            id: "st_push",
            name: "The Push Paradigm",
            accentHex: "#ff0055",
            pillar: .physical,
            nodes: [
                SkillNode(id: "sk_pushup", name: "Standard Pushup", description: "The foundation of all pushing strength.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_diamond", name: "Diamond Pushup", description: "Focuses power into the triceps and inner chest.", requiredLevel: 3, requiredNodeIDs: ["sk_pushup"]),
                SkillNode(id: "sk_archer", name: "Archer Pushup", description: "Unilateral loading to simulate one-arm pushing.", requiredLevel: 6, requiredNodeIDs: ["sk_diamond"]),
                SkillNode(id: "sk_onearm", name: "One-Arm Pushup", description: "Total mastery of terrestrial gravity.", requiredLevel: 10, requiredNodeIDs: ["sk_archer"]),
                SkillNode(id: "sk_planche", name: "Planche", description: "Defy physics. Float above the earth.", requiredLevel: 15, requiredNodeIDs: ["sk_onearm"]),
            ]
        ),
        SkillTreeDef(
            id: "st_pull",
            name: "The Pull Ascension",
            accentHex: "#ff0055",
            pillar: .physical,
            nodes: [
                SkillNode(id: "sk_pullup", name: "Standard Pullup", description: "Pull your own weight.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_lsit_pullup", name: "L-Sit Pullup", description: "Engage the core while ascending.", requiredLevel: 4, requiredNodeIDs: ["sk_pullup"]),
                SkillNode(id: "sk_muscleup", name: "Muscle Up", description: "Transition from pull to push in mid-air.", requiredLevel: 8, requiredNodeIDs: ["sk_lsit_pullup"]),
                SkillNode(id: "sk_frontlever", name: "Front Lever", description: "Hold the body parallel to the ground using only lat strength.", requiredLevel: 12, requiredNodeIDs: ["sk_muscleup"]),
            ]
        ),
        SkillTreeDef(
            id: "st_mental",
            name: "The Scholar Path",
            accentHex: "#00f0ff",
            pillar: .mental,
            nodes: [
                SkillNode(id: "sk_read", name: "Novice Reader", description: "Read 1 book.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_speed", name: "Speed Reading", description: "Double your ingestion rate.", requiredLevel: 5, requiredNodeIDs: ["sk_read"]),
                SkillNode(id: "sk_synthesize", name: "Thought Synthesis", description: "Combine ideas across domains.", requiredLevel: 10, requiredNodeIDs: ["sk_speed"]),
            ]
        ),
        SkillTreeDef(
            id: "st_mental_mindful",
            name: "The Mindful Practitioner",
            accentHex: "#a855f7",
            pillar: .mental,
            nodes: [
                SkillNode(id: "sk_meditate", name: "Still Water", description: "Meditate for 10 minutes continuously.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_focus", name: "Deep Focus", description: "Maintain unbreakable flow state.", requiredLevel: 6, requiredNodeIDs: ["sk_meditate"]),
                SkillNode(id: "sk_ego", name: "Ego Dissolution", description: "Separate the observer from the observed.", requiredLevel: 15, requiredNodeIDs: ["sk_focus"]),
            ]
        ),
        SkillTreeDef(
            id: "st_wealth",
            name: "The Merchant Code",
            accentHex: "#ffaa00",
            pillar: .wealth,
            nodes: [
                SkillNode(id: "sk_budget", name: "Basic Budgeting", description: "Track every expense.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_invest", name: "Market Investor", description: "Deploy capital for growth.", requiredLevel: 5, requiredNodeIDs: ["sk_budget"]),
                SkillNode(id: "sk_founder", name: "Empire Builder", description: "Create scalable systems.", requiredLevel: 10, requiredNodeIDs: ["sk_invest"]),
            ]
        ),
        SkillTreeDef(
            id: "st_wealth_investor",
            name: "The Asset Allocator",
            accentHex: "#ffaa00",
            pillar: .wealth,
            nodes: [
                SkillNode(id: "sk_save", name: "Emergency Fund", description: "Build a 3-month strategic reserve.", requiredLevel: 2, requiredNodeIDs: []),
                SkillNode(id: "sk_dividends", name: "Yield Farming", description: "Reinvest all continuous cash flows.", requiredLevel: 8, requiredNodeIDs: ["sk_save"]),
                SkillNode(id: "sk_compound", name: "The Eighth Wonder", description: "Master geometric progression of capital.", requiredLevel: 20, requiredNodeIDs: ["sk_dividends"]),
            ]
        ),
        SkillTreeDef(
            id: "st_vitality",
            name: "The Restorative Arts",
            accentHex: "#10b981",
            pillar: .vitality,
            nodes: [
                SkillNode(id: "sk_sleep", name: "Circadian Rhythm", description: "Wake without alarms.", requiredLevel: 1, requiredNodeIDs: []),
                SkillNode(id: "sk_fast", name: "Intermittent Fast", description: "Control your metabolic state.", requiredLevel: 5, requiredNodeIDs: ["sk_sleep"]),
                SkillNode(id: "sk_zen", name: "Unbreakable Calm", description: "Stress no longer affects you.", requiredLevel: 10, requiredNodeIDs: ["sk_fast"]),
            ]
        ),
        SkillTreeDef(
            id: "st_vitality_endurance",
            name: "The Endless Engine",
            accentHex: "#10b981",
            pillar: .vitality,
            nodes: [
                SkillNode(id: "sk_walk", name: "Constant Motion", description: "Hit 10,000 steps daily.", requiredLevel: 2, requiredNodeIDs: []),
                SkillNode(id: "sk_run", name: "The Runner's High", description: "Sustain zone 2 cardio for 45 minutes.", requiredLevel: 7, requiredNodeIDs: ["sk_walk"]),
                SkillNode(id: "sk_vo2max", name: "Aerobic Supremacy", description: "Maximize your VO2 Max limit.", requiredLevel: 14, requiredNodeIDs: ["sk_run"]),
            ]
        ),
    ]

    public static let achievements: [AchievementDef] = [
        AchievementDef(id: "a_first_blood", title: "First Blood", description: "Complete your first Physical quest or workout.", symbolName: "target", accentHex: "#ff0055"),
        AchievementDef(id: "a_dedication", title: "Iron Discipline", description: "Reach a 3-day training streak.", symbolName: "flame.fill", accentHex: "#ffaa00"),
        AchievementDef(id: "a_power_over_9000", title: "It's Over 9000!", description: "Reach Power Level 5.", symbolName: "bolt.fill", accentHex: "#00f0ff"),
        AchievementDef(id: "a_creator", title: "The Architect", description: "Forge your first custom workout routine.", symbolName: "star.fill", accentHex: "#a855f7"),
        AchievementDef(id: "a_mastery", title: "Limit Breaker", description: "Accumulate 10,000 Total XP.", symbolName: "trophy.fill", accentHex: "#ffffff"),
        AchievementDef(id: "a_balanced_warrior", title: "Balanced Warrior", description: "Reach Level 5 in all Four Pillars.", symbolName: "scalemass.fill", accentHex: "#10b981"),
    ]

    public static let workoutQuotes: [String] = [
        "Pain is just weakness leaving the body.",
        "The only bad workout is the one that didn't happen.",
        "Your body can stand almost anything. It's your mind you have to convince.",
        "Fall seven times, stand up eight.",
        "Today's pain is tomorrow's power.",
        "Discipline is choosing between what you want NOW and what you want MOST.",
        "The last three or four reps is what makes the muscle grow.",
        "Suffer the pain of discipline or suffer the pain of regret.",
        "No shortcuts. No excuses. Just results.",
        "You don't have to be extreme, just consistent.",
    ]

    public static let sageQuotes: [String] = [
        "The mind is not a vessel to be filled, but a fire to be kindled.",
        "He who has a why to live can bear almost any how.",
        "We suffer more often in imagination than in reality.",
        "It is not that we have a short time to live, but that we waste a lot of it.",
        "The happiness of your life depends upon the quality of your thoughts.",
    ]
}
