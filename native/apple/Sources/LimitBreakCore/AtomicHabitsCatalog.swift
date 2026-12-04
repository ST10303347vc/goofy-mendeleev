import Foundation

public struct BookChapter: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let pdfFile: String
    public let xpReward: Int

    public init(id: String, title: String, pdfFile: String, xpReward: Int) {
        self.id = id
        self.title = title
        self.pdfFile = pdfFile
        self.xpReward = xpReward
    }
}

public struct BookSection: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let chapters: [BookChapter]

    public init(id: String, title: String, chapters: [BookChapter]) {
        self.id = id
        self.title = title
        self.chapters = chapters
    }
}

public enum ChapterParagraph: Equatable, Sendable {
    case summaryHeader
    case sectionHeading(String)
    case quote(String)
    case body(String)
}

public enum AtomicHabitsCatalog {
    public static let bookTitle = "Atomic Habits"
    public static let bookAuthor = "James Clear"

    public static let sections: [BookSection] = [
        BookSection(
            id: "sec-fundamentals",
            title: "The Fundamentals",
            chapters: [
                BookChapter(id: "ah-ch01", title: "The Surprising Power of Atomic Habits", pdfFile: "01_The Surprising Power of Atomic Habits.pdf", xpReward: 15),
                BookChapter(id: "ah-ch02", title: "How Your Habits Shape Your Identity (and Vice Versa)", pdfFile: "02_How Your Habits Shape Your Identity (and Vice Versa).pdf", xpReward: 25),
                BookChapter(id: "ah-ch03", title: "How to Build Better Habits in 4 Simple Steps", pdfFile: "03_How to Build Better Habits in 4 Simple Steps.pdf", xpReward: 12),
            ]
        ),
        BookSection(
            id: "sec-law1",
            title: "The 1st Law — Make It Obvious",
            chapters: [
                BookChapter(id: "ah-ch04", title: "The Man Who Didn't Look Right", pdfFile: "04_The Man Who Didn't Look Right.pdf", xpReward: 8),
                BookChapter(id: "ah-ch05", title: "The Best Way to Start a New Habit", pdfFile: "05_The Best Way to Start a New Habit.pdf", xpReward: 12),
                BookChapter(id: "ah-ch06", title: "Motivation Is Overrated; Environment Often Matters More", pdfFile: "06_Motivation Is Overrated; Environment Often Matters More.pdf", xpReward: 12),
                BookChapter(id: "ah-ch07", title: "The Secret to Self-Control", pdfFile: "07_The Secret to Self-Control.pdf", xpReward: 8),
            ]
        ),
        BookSection(
            id: "sec-law2",
            title: "The 2nd Law — Make It Attractive",
            chapters: [
                BookChapter(id: "ah-ch08", title: "How to Make a Habit Irresistible", pdfFile: "08_How to Make a Habit Irresistible.pdf", xpReward: 22),
                BookChapter(id: "ah-ch09", title: "The Role of Family and Friends in Shaping Your Habits", pdfFile: "09_The Role of Family and Friends in Shaping Your Habits.pdf", xpReward: 12),
                BookChapter(id: "ah-ch10", title: "How to Find and Fix the Causes of Your Bad Habits", pdfFile: "10_How to Find and Fix the Causes of Your Bad Habits.pdf", xpReward: 8),
            ]
        ),
        BookSection(
            id: "sec-law3",
            title: "The 3rd Law — Make It Easy",
            chapters: [
                BookChapter(id: "ah-ch11", title: "Walk Slowly, but Never Backward", pdfFile: "11_Walk Slowly, but Never Backward.pdf", xpReward: 15),
                BookChapter(id: "ah-ch12", title: "The Law of Least Effort", pdfFile: "12_The Law of Least Effort.pdf", xpReward: 12),
                BookChapter(id: "ah-ch13", title: "How to Stop Procrastinating by Using the Two-Minute Rule", pdfFile: "13_How to Stop Procrastinating by Using the Two-Minute Rule.pdf", xpReward: 15),
                BookChapter(id: "ah-ch14", title: "How to Make Good Habits Inevitable and Bad Habits Impossible", pdfFile: "14_How to Make Good Habits Inevitable and Bad Habits Impossible.pdf", xpReward: 8),
            ]
        ),
        BookSection(
            id: "sec-law4",
            title: "The 4th Law — Make It Satisfying",
            chapters: [
                BookChapter(id: "ah-ch15", title: "The Cardinal Rule of Behavior Change", pdfFile: "15_The Cardinal Rule of Behavior Change.pdf", xpReward: 8),
                BookChapter(id: "ah-ch16", title: "How to Stick with Good Habits Every Day", pdfFile: "16_How to Stick with Good Habits Every Day.pdf", xpReward: 8),
                BookChapter(id: "ah-ch17", title: "How an Accountability Partner Can Change Everything", pdfFile: "17_How an Accountability Partner Can Change Everything.pdf", xpReward: 12),
            ]
        ),
        BookSection(
            id: "sec-advanced",
            title: "Advanced Tactics",
            chapters: [
                BookChapter(id: "ah-ch18", title: "The Truth About Talent (When Genes Matter and When They Don't)", pdfFile: "18_The Truth About Talent (When Genes Matter and When They Don't).pdf", xpReward: 12),
                BookChapter(id: "ah-ch19", title: "The Goldilocks Rule: How to Stay Motivated in Life and Work", pdfFile: "19_The Goldilocks Rule How to Stay Motivated in Life and Work.pdf", xpReward: 12),
                BookChapter(id: "ah-ch20", title: "The Downside of Creating Good Habits", pdfFile: "20_The Downside of Creating Good Habits.pdf", xpReward: 15),
                BookChapter(id: "ah-conclusion", title: "Conclusion: The Secret to Results That Last", pdfFile: "CC_The Secret to Results That Last.pdf", xpReward: 40),
            ]
        ),
    ]

    public static var allChapters: [BookChapter] {
        sections.flatMap(\.chapters)
    }

    public static var totalBookXP: Int {
        allChapters.reduce(0) { $0 + $1.xpReward }
    }
}

public enum ChapterTextRepository {
    private static let cacheLock = NSLock()
    private static var cachedTexts: [String: String]?

    public static func text(for pdfFilename: String) -> String {
        let map = loadTexts()
        guard let raw = map[pdfFilename] else { return "" }
        let tabsNormalized = raw.replacingOccurrences(of: "\t", with: " ")
        let collapsed = tabsNormalized.replacingOccurrences(
            of: " {2,}",
            with: " ",
            options: .regularExpression
        )
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func paragraphs(for pdfFilename: String) -> [ChapterParagraph] {
        let content = text(for: pdfFilename)
        guard !content.isEmpty else { return [] }
        let chunks = content
            .components(separatedBy: "\n\n")
            .flatMap { block -> [String] in
                if block.contains("\n\n") {
                    return block.components(separatedBy: "\n\n")
                }
                return [block]
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return chunks.map { paragraph in
            if paragraph.contains("Chapter Summary") {
                return .summaryHeader
            }
            if paragraph.count < 100 && paragraph == paragraph.uppercased() && !paragraph.hasPrefix("*") && paragraph.rangeOfCharacter(from: .letters) != nil {
                return .sectionHeading(paragraph)
            }
            if paragraph.hasPrefix("\"") || paragraph.hasPrefix("\u{201C}") {
                return .quote(paragraph)
            }
            return .body(paragraph)
        }
    }

    private static func loadTexts() -> [String: String] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cachedTexts {
            return cachedTexts
        }
        guard let url = Bundle.module.url(forResource: "chapterTexts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        cachedTexts = decoded
        return decoded
    }
}
