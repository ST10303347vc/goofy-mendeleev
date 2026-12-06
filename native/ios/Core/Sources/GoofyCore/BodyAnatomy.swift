import Foundation

public enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest, shoulders, biceps, triceps, forearms, back, core, glutes, quads, hamstrings, calves

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .chest: return "Chest"
        case .shoulders: return "Shoulders"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .back: return "Back"
        case .core: return "Core"
        case .glutes: return "Glutes"
        case .quads: return "Quads"
        case .hamstrings: return "Hamstrings"
        case .calves: return "Calves"
        }
    }

    /// Evidence-based baseline recovery windows (hours), matching apps/web-legacy/body-map.js.
    public var baseRecoveryHours: Int {
        switch self {
        case .quads, .hamstrings, .glutes, .back: return 72
        case .chest: return 60
        case .shoulders, .triceps, .biceps: return 48
        case .core, .calves, .forearms: return 36
        }
    }
}

public enum MuscleRecoveryState: String, Equatable, Sendable {
    case fatigued
    case recovering
    case ready
}

public struct MuscleRecovery: Equatable, Sendable {
    public let muscle: MuscleGroup
    public let state: MuscleRecoveryState
    public let stateLabel: String
    public let percent: Int
    public let hoursSince: Int?
    public let hoursRemaining: Int
    public let targetHours: Int
    public let etaLabel: String
    public let trainedToday: Bool

    public init(
        muscle: MuscleGroup,
        state: MuscleRecoveryState,
        stateLabel: String,
        percent: Int,
        hoursSince: Int?,
        hoursRemaining: Int,
        targetHours: Int,
        etaLabel: String,
        trainedToday: Bool
    ) {
        self.muscle = muscle
        self.state = state
        self.stateLabel = stateLabel
        self.percent = percent
        self.hoursSince = hoursSince
        self.hoursRemaining = hoursRemaining
        self.targetHours = targetHours
        self.etaLabel = etaLabel
        self.trainedToday = trainedToday
    }
}

public enum AnatomyViewSide: String, CaseIterable, Sendable {
    case front, back

    public var label: String {
        switch self {
        case .front: return "FRONT"
        case .back: return "BACK"
        }
    }
}

public enum AnatomySegment: Equatable, Sendable {
    case move(Double, Double)
    case line(Double, Double)
    case quad(cx: Double, cy: Double, x: Double, y: Double)
    case cubic(c1x: Double, c1y: Double, c2x: Double, c2y: Double, x: Double, y: Double)
    case close
}

public enum BodyAnatomy {
    public static let viewBoxWidth: Double = 160.0
    public static let viewBoxHeight: Double = 324.0

    public static let halfOutline = """
        M80 34 L72 34 Q73 43 68 47 Q64 50 53 53
        C45 54 40 58 38 66 Q36 73 37 79 Q33 88 32 100
        Q31 108 28 114 Q24 119 22 130 L18 148
        Q16 152 13 155 Q10 159 9 164 Q9 166 11 165 L15 160
        L10 170 Q9 173 11 173 L16 166 L12 175 Q12 178 14 176
        L19 168 L16 175 Q16 178 18 175 L23 167 Q25 163 25 157
        L25 151 Q28 142 33 136 Q38 129 39 121 L41 115
        Q47 104 49 94 L51 85 Q51 98 55 106 Q59 117 57 128
        Q55 136 55 143 Q51 155 52 169 Q51 185 54 199
        Q56 210 55 218 Q53 227 55 237 Q53 248 55 259
        Q57 271 58 281 L59 296 Q58 301 55 305
        Q52 308 49 310 Q46 314 49 315 Q55 318 63 315
        Q67 315 68 311 L67 301 Q67 289 69 276
        Q73 260 72 248 Q71 239 71 231 Q73 220 73 209
        Q75 195 77 183 Q78 176 80 173
        """

    public static let frontHead = """
        M80 6 C72 6 67.4 10.3 67.4 18.8 L68 24
        Q65.8 22.8 66.7 27.1 Q67.1 30.7 69.1 30.7
        Q70 35.3 73.3 37.8 L77.2 41 Q80 42.6 82.8 41 L86.7 37.8
        Q90 35.3 90.9 30.7 Q92.9 30.7 93.3 27.1 Q94.2 22.8 92 24
        L92.6 18.8 C92.6 10.3 88 6 80 6Z
        """

    public static let backHead = """
        M80 6 C71.7 6 67.3 10.4 67.3 19.3 L67.9 23.2
        Q65.9 22.3 66.8 27.4 Q67.2 30.4 69 30.4 Q69.8 34.4 73.8 36.3
        Q80 39.3 86.2 36.3 Q90.2 34.4 91 30.4 Q92.8 30.4 93.2 27.4
        Q94.1 22.3 92.1 23.2 L92.7 19.3 C92.7 10.4 88.3 6 80 6Z
        """

    public static let frontMuscles: [(MuscleGroup, String)] = [
        (.back, "M71.5 43.8 Q68.2 48.2 54.2 53.6 Q60.8 55.4 68.5 53.8 Q71.8 51.5 72.4 45.8Z"),
        (.shoulders, """
            M51.9 54.7 C44.6 55.6 40.3 60.6 38.9 67.9
            Q37.8 73.5 38.7 78.3 Q43.8 76.2 47.9 71.4 Q51.7 66.4 56.2 63.8 Q57.1 58.8 51.9 54.7Z
            """),
        (.chest, """
            M55.8 58.5 Q65.6 53.8 77.8 59.8 Q79.1 66.8 78.5 75.2
            Q77.9 81.9 73.6 83.4 Q62.3 85.5 52.2 77.7 Q49.5 76.2 49.6 72.7 Q53.9 68.4 56.9 64.3Z
            """),
        (.biceps, """
            M47.6 76.3 Q48.8 85.9 45.5 96.2 Q42.7 104.7 35.8 110.5
            Q34.6 106.5 35.4 101.8 Q34.3 94.2 37.8 85.9 Q41.2 80.3 47.6 76.3Z
            """),
        (.forearms, """
            M32.5 112.5 Q36.1 114.6 36.3 119.7 Q35 128 29.5 135.9
            L23.2 147 Q23.8 138.7 26.6 130.3 Q26.2 121.7 32.5 112.5Z
            M28.7 114.8 Q29.2 119.4 25 128.1 L20 147.8 Q20.9 126.2 26 118.2Z
            """),
        (.core, """
            M71.1 85.9 Q75.4 84.5 78.8 84.2 L78.8 92.5 Q73.4 93.1 68.8 91.6Z
            M68.9 94 Q73.4 95.2 78.8 94.9 L78.8 103.1 Q73.2 104.4 68.3 101.5Z
            M68.4 104.4 Q72.6 106.4 78.8 105.7 L78.8 114 Q73 115 69.4 112.4Z
            M69.5 115.1 Q74.2 117.4 78.8 116.9 L79 135.7 Q72.5 130.7 70.6 122.1Z
            M53.8 84.1 L66.6 88.4 L64.5 95.6 L56.9 91.8Z
            M55.7 95 L65.4 99.2 Q66.6 110.6 67.4 116.5 L72.9 130.3
            Q64.9 124.2 59.1 116.9 Q59.2 106.6 55.7 95Z
            """),
        (.quads, """
            M57 143.9 Q58.3 152.2 61.1 162.2 Q66.3 177.5 65.2 193.6
            Q64.7 206.3 60.3 216.5 Q55.8 207.3 54.6 195.7 Q52 172.6 54.7 155.6Z
            M58.9 146.4 Q69.2 156.7 72.2 169.5 Q74.2 180.7 68.3 198.3
            Q68.6 179.8 63.4 163.8Z
            M73.2 187.7 Q73.7 200.4 71.1 212.9 Q70.3 217.6 65.3 220.9
            Q62.8 218.2 64.4 213.2 Q66.9 204.3 73.2 187.7Z
            """),
        (.calves, """
            M56.2 237.5 Q59.2 248 60.4 264 L60.8 285 Q57.8 276 55.8 261 Q54.2 249 56.2 237.5Z
            M69.6 237.2 Q71.4 248.5 70.6 260.5 Q69.2 271.5 66.2 281 L65.8 266 Q67.6 251 67.8 238Z
            """),
    ]

    public static let backMuscles: [(MuscleGroup, String)] = [
        (.shoulders, """
            M52.6 55.2 Q55.1 58.4 57.5 61.3 Q53.5 70.6 47.4 74
            L38.8 78.3 Q37.2 63.3 46.8 57.5Z
            """),
        (.back, """
            M71.2 44.9 Q74.7 48 78.8 47.4 L78.8 87.7 Q73.9 80.4 70.7 71.5
            Q66.9 63.3 54.9 54 Q65 52.9 71.2 44.9Z
            M57.5 63.6 Q65.4 66.6 69.6 73.2 L75.6 84.6 Q68.7 82 61.4 78.7
            L50.7 78.3 Q56 72.5 57.5 63.6Z
            M51.9 81.2 Q61.7 79.8 69 85.5 Q74.4 89.1 77.5 92.1
            Q74.1 103.7 68.1 110.9 Q62.4 115.9 60.5 118.7 Q58.1 104.8 55.3 98.5Z
            M77.8 99.5 Q78.4 112.4 78 128 L74.6 144.5 Q72.1 139.7 71.3 131.3
            Q71.3 119.8 74.6 110.3Z
            """),
        (.triceps, """
            M47.7 76.4 Q49.8 81.9 47.2 92.2 Q44.6 101.3 37.6 110.8
            Q36.1 107.5 37 103.9 Q39.7 95.8 39.7 90.8 Q37.2 96.1 34 102.9
            Q32.9 93.1 37.3 83.7 Q40.7 79.5 47.7 76.4Z
            """),
        (.forearms, """
            M29.7 114.6 Q29.4 120.5 31.2 122.5 L21.1 147.6
            Q21.5 135.6 23.8 127.4 Q25 119.4 29.7 114.6Z
            M37 117.9 Q38.3 125.4 31.8 134.6 L24.5 147 Q26.5 136.9 31.9 125Z
            """),
        (.glutes, """
            M56.6 144 Q63.6 137.4 71.4 140.4 Q75.8 146.1 78.4 151.3
            L78.4 165.9 Q75.8 170.9 70.1 170.4 Q58 169.1 53.8 162.2
            Q53.8 151.2 56.6 144Z
            """),
        (.hamstrings, """
            M54.4 166.8 Q58 170.2 63.1 172.2 Q65.3 183.8 63.9 193.7
            Q61.6 205.4 57.9 217.7 Q57.9 210.9 55.7 199.3 Q53 185.1 54.4 166.8Z
            M65.2 172.6 Q71.3 174.4 76.6 171.6 Q77.6 182.4 72.8 198.7
            Q70.2 207.1 69.4 217.9 Q67.6 205.2 64.2 200.9 Q68.4 184.6 65.2 172.6Z
            """),
        (.calves, """
            M58.1 232.8 Q61.1 233.2 62 238 Q63.7 246.7 61.8 259
            Q60.4 265 58.1 269 Q53.6 257.6 55.2 243.9 Q55.8 237.1 58.1 232.8Z
            M66.2 232.2 Q70.6 233.9 70.6 246.7 Q70.1 260.5 65.7 268.3
            L62.3 273.4 Q60.8 269.1 62.5 264.3 Q65.4 251.9 63.8 242.6 Q63.3 235.1 66.2 232.2Z
            """),
    ]

    public static let frontFibers = """
        M58.6 61.3 Q63.6 64.8 73.7 65.7 M54.4 71.1 Q63.5 75.5 74.8 74.4
        M43.2 72.3 Q44.8 65.8 49.5 61.6 M44.4 83 Q43.2 94.2 37.8 102.4
        M57.8 160 Q56.3 177.2 60.6 194.3 M70.7 203.5 L66.1 215.8
        """

    public static let frontLines = """
        M69.6 23.4 Q72.2 21.9 75.8 23 M70.3 27.1 Q70.8 30.2 73.8 31.9
        M72.4 41.7 Q72 48.1 78.1 54.9 M72 47.1 Q65 51.8 54.8 53.8
        M78.3 57.5 Q72.1 54.3 68.6 54.8 M52.6 80 Q57.5 84.3 62.8 85.8
        M56.9 133.1 Q65.5 136 75.8 150.6 M59.2 138.6 Q69 147.7 73.4 161.8
        M33.9 113.1 L29.4 118.1 M23.2 149 L20.1 160
        M58.8 221.1 Q62.4 219.4 66.4 223.4 Q68.4 228.6 64.2 232.5 Q60 232.9 58.9 229.2
        M58.3 236.6 Q57 249.5 60.2 265.4 L62.3 290.6
        M67.6 234.6 Q68.8 249.7 65.4 271.6 L63.9 294.6 M59.7 299.3 Q62.3 300.3 65.2 299.2
        M55.7 309.5 L52.1 313.5 M59 310.8 L56.1 314.4
        """

    public static let backFibers = """
        M57.9 54.5 Q67.4 57.2 74.2 53.1 M70.1 63 Q74 65.5 76.7 74.8
        M54.5 85.1 Q61.7 87.4 67.4 95.4 M56.2 92 Q61.9 94.4 64 99
        M44.1 82.4 Q44.3 88.5 40.2 98.8 M56.6 155.8 Q59.9 149 66.5 147.6
        M58.2 175.7 Q61.1 191.5 58.8 201 M68.6 178.4 Q71.5 183.4 68.6 194.2
        M67.1 239 Q69.6 247.3 65.7 257.7
        """

    public static let backLines = """
        M70.4 33.1 Q73.8 35.6 77.4 34.7 M76.3 41.1 L78.3 46
        M51.2 79.1 Q56.7 78.1 61.8 80.4 M72 111.5 Q68.6 119.6 68.9 131.6
        M58.2 129.5 Q65.3 132 71.2 136.5 M54 164 Q60.8 170.9 70.1 171.3
        M33.2 111.2 Q30.3 116.5 32.3 119.6 M23.4 149.6 L19.3 161.9
        M59.3 221.5 Q63.8 225.1 68.9 221.9 M57.4 230.3 Q61.5 227.5 66.2 230.1
        M59.2 271.2 Q61.6 284.2 61 298.4 M65.9 271.4 Q62.8 289.2 64.1 298.3
        M58 303 Q61.8 305.4 66 303.1
        """

    // Pre-parsed static caches
    public static let halfOutlineSegments: [AnatomySegment] = parseSVGPath(halfOutline)
    public static let halfOutlineClosedSegments: [AnatomySegment] = parseSVGPath(halfOutline + "Z")
    public static let frontHeadSegments: [AnatomySegment] = parseSVGPath(frontHead)
    public static let backHeadSegments: [AnatomySegment] = parseSVGPath(backHead)
    public static let frontFiberSegments: [AnatomySegment] = parseSVGPath(frontFibers)
    public static let frontLineSegments: [AnatomySegment] = parseSVGPath(frontLines)
    public static let backFiberSegments: [AnatomySegment] = parseSVGPath(backFibers)
    public static let backLineSegments: [AnatomySegment] = parseSVGPath(backLines)

    public static let frontMuscleSegments: [(MuscleGroup, [AnatomySegment])] =
        frontMuscles.map { ($0.0, parseSVGPath($0.1)) }
    public static let backMuscleSegments: [(MuscleGroup, [AnatomySegment])] =
        backMuscles.map { ($0.0, parseSVGPath($0.1)) }

    public static func headSegments(for side: AnatomyViewSide) -> [AnatomySegment] {
        side == .front ? frontHeadSegments : backHeadSegments
    }

    public static func muscleSegments(for side: AnatomyViewSide) -> [(MuscleGroup, [AnatomySegment])] {
        side == .front ? frontMuscleSegments : backMuscleSegments
    }

    public static func fiberSegments(for side: AnatomyViewSide) -> [AnatomySegment] {
        side == .front ? frontFiberSegments : backFiberSegments
    }

    public static func lineSegments(for side: AnatomyViewSide) -> [AnatomySegment] {
        side == .front ? frontLineSegments : backLineSegments
    }

    public static func parseSVGPath(_ d: String) -> [AnatomySegment] {
        var result: [AnatomySegment] = []
        let scalars = Array(d.unicodeScalars)
        let count = scalars.count
        var i = 0

        func skipSeparators() {
            while i < count {
                let v = scalars[i].value
                if v == 0x20 || v == 0x09 || v == 0x0A || v == 0x0D || v == 0x2C { // space, tab, LF, CR, comma
                    i += 1
                } else {
                    break
                }
            }
        }

        func readNumber() -> Double? {
            skipSeparators()
            let start = i
            if i < count && (scalars[i] == "-" || scalars[i] == "+") {
                i += 1
            }
            var hasDigit = false
            while i < count && scalars[i].value >= 0x30 && scalars[i].value <= 0x39 {
                hasDigit = true
                i += 1
            }
            if i < count && scalars[i] == "." {
                i += 1
                while i < count && scalars[i].value >= 0x30 && scalars[i].value <= 0x39 {
                    hasDigit = true
                    i += 1
                }
            }
            guard hasDigit else {
                i = start
                return nil
            }
            let str = String(String.UnicodeScalarView(scalars[start..<i]))
            return Double(str)
        }

        var currentCmd: UnicodeScalar?
        while i < count {
            skipSeparators()
            guard i < count else { break }
            let ch = scalars[i]
            if (ch.value >= 0x41 && ch.value <= 0x5A) || (ch.value >= 0x61 && ch.value <= 0x7A) {
                currentCmd = ch
                i += 1
                if ch == "Z" || ch == "z" {
                    result.append(.close)
                    currentCmd = nil
                    continue
                }
            }
            guard let cmd = currentCmd else { break }
            switch cmd {
            case "M":
                guard let x = readNumber(), let y = readNumber() else { return result }
                result.append(.move(x, y))
                currentCmd = "L"
            case "L":
                guard let x = readNumber(), let y = readNumber() else { return result }
                result.append(.line(x, y))
            case "Q":
                guard let cx = readNumber(), let cy = readNumber(),
                      let x = readNumber(), let y = readNumber() else { return result }
                result.append(.quad(cx: cx, cy: cy, x: x, y: y))
            case "C":
                guard let c1x = readNumber(), let c1y = readNumber(),
                      let c2x = readNumber(), let c2y = readNumber(),
                      let x = readNumber(), let y = readNumber() else { return result }
                result.append(.cubic(c1x: c1x, c1y: c1y, c2x: c2x, c2y: c2y, x: x, y: y))
            default:
                return result
            }
        }
        return result
    }

    public static func mirrored(_ segments: [AnatomySegment], axisX: Double = 80.0) -> [AnatomySegment] {
        let twoAxis = 2.0 * axisX
        return segments.map { seg in
            switch seg {
            case let .move(x, y):
                return .move(twoAxis - x, y)
            case let .line(x, y):
                return .line(twoAxis - x, y)
            case let .quad(cx, cy, x, y):
                return .quad(cx: twoAxis - cx, cy: cy, x: twoAxis - x, y: y)
            case let .cubic(c1x, c1y, c2x, c2y, x, y):
                return .cubic(c1x: twoAxis - c1x, c1y: c1y, c2x: twoAxis - c2x, c2y: c2y, x: twoAxis - x, y: y)
            case .close:
                return .close
            }
        }
    }
}
