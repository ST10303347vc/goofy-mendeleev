import SwiftUI
import Combine
import LimitBreakCore

struct PowerLevelRingView: View {
    let initial: String
    let progressPercent: Double
    let accentColor: Color
    var size: CGFloat = 150
    var strokeWidth: CGFloat = 6

    private var fraction: CGFloat {
        min(1, max(0, CGFloat(progressPercent / 100.0)))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: strokeWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.5), value: fraction)
            Text(initial)
                .font(.system(size: size * 0.32, weight: .black, design: .rounded))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: accentColor.opacity(0.45), radius: 14)
    }
}

struct RadarChartView: View {
    let pillarXP: PillarXP
    var size: CGFloat = 240
    private let maxValue: Double = 400.0

    var body: some View {
        VStack(spacing: 12) {
            Text("SKILL BALANCE")
                .font(.caption.weight(.heavy))
                .tracking(2)
                .foregroundColor(LBTheme.textSecondary)

            ZStack {
                Canvas { context, canvasSize in
                    let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                    let maxRadius = min(canvasSize.width, canvasSize.height) * 0.34

                    for (index, scale) in [0.25, 0.5, 0.75, 1.0].enumerated() {
                        let r = maxRadius * scale
                        var diamond = Path()
                        diamond.move(to: CGPoint(x: center.x, y: center.y - r))
                        diamond.addLine(to: CGPoint(x: center.x + r, y: center.y))
                        diamond.addLine(to: CGPoint(x: center.x, y: center.y + r))
                        diamond.addLine(to: CGPoint(x: center.x - r, y: center.y))
                        diamond.closeSubpath()
                        if index.isMultiple(of: 2) {
                            context.fill(diamond, with: .color(Color.white.opacity(0.03)))
                        }
                        context.stroke(diamond, with: .color(Color.white.opacity(0.12)), lineWidth: 1)
                    }

                    var axes = Path()
                    axes.move(to: CGPoint(x: center.x, y: center.y - maxRadius))
                    axes.addLine(to: CGPoint(x: center.x, y: center.y + maxRadius))
                    axes.move(to: CGPoint(x: center.x - maxRadius, y: center.y))
                    axes.addLine(to: CGPoint(x: center.x + maxRadius, y: center.y))
                    context.stroke(axes, with: .color(Color.white.opacity(0.12)), lineWidth: 1)

                    let top = point(value: pillarXP.physical, angleDegrees: -90, center: center, maxRadius: maxRadius)
                    let right = point(value: pillarXP.mental, angleDegrees: 0, center: center, maxRadius: maxRadius)
                    let bottom = point(value: pillarXP.wealth, angleDegrees: 90, center: center, maxRadius: maxRadius)
                    let left = point(value: pillarXP.vitality, angleDegrees: 180, center: center, maxRadius: maxRadius)

                    var dataPath = Path()
                    dataPath.move(to: top)
                    dataPath.addLine(to: right)
                    dataPath.addLine(to: bottom)
                    dataPath.addLine(to: left)
                    dataPath.closeSubpath()

                    context.fill(dataPath, with: .color(LBTheme.indigo.opacity(0.28)))
                    context.stroke(
                        dataPath,
                        with: .color(LBTheme.indigo),
                        style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)
                    )

                    let dots: [(CGPoint, Color)] = [
                        (top, Pillar.physical.color),
                        (right, Pillar.mental.color),
                        (bottom, Pillar.wealth.color),
                        (left, Pillar.vitality.color),
                    ]
                    for (pt, color) in dots {
                        let rect = CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)
                        context.fill(Path(ellipseIn: rect), with: .color(color))
                        context.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 1.5)
                    }
                }
                .frame(width: size, height: size)

                VStack {
                    Text("PHYSICAL")
                        .font(.system(size: 9, weight: .black))
                        .tracking(1)
                        .foregroundColor(Pillar.physical.color)
                    Spacer()
                    Text("WEALTH")
                        .font(.system(size: 9, weight: .black))
                        .tracking(1)
                        .foregroundColor(Pillar.wealth.color)
                }
                .frame(height: size - 16)

                HStack {
                    Text("VITALITY")
                        .font(.system(size: 9, weight: .black))
                        .tracking(1)
                        .foregroundColor(Pillar.vitality.color)
                    Spacer()
                    Text("MENTAL")
                        .font(.system(size: 9, weight: .black))
                        .tracking(1)
                        .foregroundColor(Pillar.mental.color)
                }
                .frame(width: size - 4)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .lbCard()
    }

    private func point(value: Int, angleDegrees: Double, center: CGPoint, maxRadius: CGFloat) -> CGPoint {
        let ratio = min(1.0, max(0.03, Double(value) / maxValue))
        let radians = angleDegrees * (.pi / 180.0)
        let r = CGFloat(ratio) * maxRadius
        return CGPoint(
            x: center.x + r * CGFloat(cos(radians)),
            y: center.y + r * CGFloat(sin(radians))
        )
    }
}

struct LevelUpOverlay: View {
    let level: Int
    let onDismiss: () -> Void

    private var color: Color {
        LBTheme.levelColor(for: level)
    }

    private var assetName: String {
        let idx = min(ProgressionEngine.totalAvatarLevels, max(1, level))
        return ProgressionEngine.avatarLevels[idx - 1].assetName
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()

            VStack(spacing: 20) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundColor(color)
                    Text("LEVEL UP!")
                        .font(.title.weight(.black))
                        .tracking(4)
                        .foregroundColor(color)
                    Image(systemName: "sparkles").foregroundColor(color)
                }

                Image(assetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 210, height: 210)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(color, lineWidth: 4))
                    .shadow(color: color.opacity(0.6), radius: 18)

                Text("LEVEL \(level)")
                    .font(.title2.weight(.black))
                    .tracking(2)
                    .foregroundColor(.white)

                Text(ProgressionEngine.avatarMessage(for: level))
                    .font(.subheadline.italic())
                    .foregroundColor(LBTheme.textSecondary)
                    .multilineTextAlignment(.center)

                Button(action: onDismiss) {
                    Text("AWESOME!")
                        .font(.headline.weight(.black))
                        .tracking(2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(color)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
            }
            .padding(28)
            .lbCard(border: color.opacity(0.7), background: LBTheme.surface, cornerRadius: 24)
            .padding(24)
        }
    }
}

struct TaskTimerSheet: View {
    let task: QuestTask
    let chapter: TaskChapter?
    let onComplete: (String?) -> Void

    @Environment(\.dismiss) private var dismiss

    private enum TimerMode: String, CaseIterable {
        case standard = "STANDARD"
        case pomodoro = "POMODORO"
    }

    private enum Phase {
        case setup, running, paused, done
    }

    @State private var phase: Phase = .setup
    @State private var timerMode: TimerMode = .standard
    @State private var durationSeconds: Int
    @State private var workMinutes: Int = 50
    @State private var timeLeft: Int
    @State private var isBreak = false
    @State private var eurekaNote = ""
    @State private var quote: String = LimitBreakCatalog.sageQuotes.first ?? "Focus deeply."

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(task: QuestTask, chapter: TaskChapter? = nil, onComplete: @escaping (String?) -> Void) {
        self.task = task
        self.chapter = chapter
        self.onComplete = onComplete
        let initial = task.timerDurationSeconds ?? 15 * 60
        _durationSeconds = State(initialValue: initial)
        _timeLeft = State(initialValue: initial)
    }

    private var isMental: Bool { task.scope == .mental }

    private var ringColor: Color {
        if isBreak || timerMode == .pomodoro { return LBTheme.emerald }
        return LBTheme.cyan
    }

    private var xpPreview: Int {
        if let chapter {
            return chapter.xpReward ?? Int(ceil(Double(task.xpReward) / Double(max(1, task.chapters.count))))
        }
        return task.xpReward
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LBTheme.background.ignoresSafeArea()
                if phase == .done {
                    doneView
                } else if phase == .setup {
                    setupView
                } else {
                    runningView
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if phase != .done {
                        Button("Close") { dismiss() }
                    }
                }
            }
        }
        .onAppear {
            quote = LimitBreakCatalog.sageQuotes.randomElement() ?? quote
        }
        .onReceive(ticker) { _ in
            guard phase == .running else { return }
            if timeLeft > 1 {
                timeLeft -= 1
            } else if timerMode == .pomodoro {
                if isBreak {
                    isBreak = false
                    durationSeconds = workMinutes * 60
                    timeLeft = workMinutes * 60
                } else {
                    isBreak = true
                    let breakSeconds = workMinutes == 35 ? 5 * 60 : 10 * 60
                    durationSeconds = breakSeconds
                    timeLeft = breakSeconds
                }
            } else {
                timeLeft = 0
                phase = .done
            }
        }
    }

    private var setupView: some View {
        VStack(spacing: 24) {
            Text(chapter?.title ?? task.title)
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundColor(LBTheme.textSecondary)
                .multilineTextAlignment(.center)

            Text("SET TIMER")
                .font(.title2.weight(.black))
                .tracking(4)
                .foregroundColor(.white)

            if isMental {
                Picker("Mode", selection: $timerMode) {
                    ForEach(TimerMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: timerMode) { mode in
                    if mode == .standard {
                        durationSeconds = 15 * 60
                    } else {
                        durationSeconds = workMinutes * 60
                    }
                    timeLeft = durationSeconds
                }
            }

            Text(formatSeconds(durationSeconds))
                .font(.system(size: 58, weight: .black, design: .monospaced))
                .foregroundColor(ringColor)

            HStack(spacing: 10) {
                ForEach(timerMode == .standard ? [5, 10, 15, 20, 30] : [35, 45, 50], id: \.self) { mins in
                    let selected = (timerMode == .standard ? durationSeconds : workMinutes * 60) == mins * 60
                    Button {
                        durationSeconds = mins * 60
                        timeLeft = mins * 60
                        if timerMode == .pomodoro { workMinutes = mins }
                    } label: {
                        Text("\(mins)m")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(selected ? ringColor.opacity(0.25) : LBTheme.surface)
                            .foregroundColor(selected ? ringColor : .white)
                            .cornerRadius(8)
                    }
                }
            }

            Button {
                timeLeft = durationSeconds
                phase = .running
            } label: {
                Label(timerMode == .pomodoro ? "START SESSION" : "START TIMER", systemImage: "play.fill")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(ringColor)
                    .foregroundColor(timerMode == .pomodoro ? .white : .black)
                    .cornerRadius(12)
            }
            Spacer()
        }
        .padding(24)
    }

    private var runningView: some View {
        let progress = durationSeconds > 0 ? Double(durationSeconds - timeLeft) / Double(durationSeconds) : 0
        return VStack(spacing: 32) {
            Text(chapter?.title ?? task.title)
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundColor(LBTheme.textSecondary)

            ZStack {
                Circle()
                    .stroke(LBTheme.surface, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, max(0, progress))))
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.4), value: progress)
                VStack(spacing: 6) {
                    Text(formatSeconds(timeLeft))
                        .font(.system(size: 48, weight: .black, design: .monospaced))
                        .foregroundColor(ringColor)
                    Text(phase == .paused ? "PAUSED" : (isBreak ? "BREAK" : "FOCUS"))
                        .font(.caption.weight(.black))
                        .tracking(3)
                        .foregroundColor(ringColor)
                }
            }
            .frame(width: 240, height: 240)

            HStack(spacing: 12) {
                Button {
                    phase = (phase == .running) ? .paused : .running
                } label: {
                    Label(phase == .paused ? "RESUME" : "PAUSE", systemImage: phase == .paused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .lbCard()
                        .foregroundColor(.white)
                }

                Button {
                    phase = .done
                } label: {
                    Text("FINISH EARLY")
                        .font(.subheadline.weight(.black))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(LBTheme.emerald)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                }
            }
        }
        .padding(24)
    }

    private var doneView: some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundColor(LBTheme.gold)

            Text(chapter != nil ? "CHAPTER COMPLETE!" : (isMental ? "ENLIGHTENMENT ACHIEVED!" : "TASK CLEAR!"))
                .font(.title2.weight(.black))
                .tracking(2)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            if isMental && chapter == nil {
                Text("\"\(quote)\"")
                    .font(.footnote.italic())
                    .foregroundColor(LBTheme.cyan)
                    .multilineTextAlignment(.center)
                    .padding(14)
                    .lbCard(border: LBTheme.cyan.opacity(0.35), background: LBTheme.cyan.opacity(0.08))
            }

            Text("+\(xpPreview) XP")
                .font(.system(size: 38, weight: .black))
                .foregroundColor(LBTheme.gold)

            if isMental {
                TextField("Add reflection notes (optional)", text: $eurekaNote, axis: .vertical)
                    .lineLimit(3...5)
                    .padding(14)
                    .background(LBTheme.inputBackground)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(LBTheme.border, lineWidth: 1))
            }

            Button {
                onComplete(eurekaNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : eurekaNote)
                dismiss()
            } label: {
                Text("COLLECT REWARDS")
                    .font(.headline.weight(.black))
                    .tracking(2)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Color.white)
                    .foregroundColor(.black)
                    .cornerRadius(12)
            }
        }
        .padding(24)
    }

    private func formatSeconds(_ total: Int) -> String {
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

private struct ScrollMetricsPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ChapterReaderSheet: View {
    let chapterTitle: String
    let pdfFile: String
    let xpReward: Int
    let isAlreadyCompleted: Bool
    let onComplete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scrollProgress: CGFloat = 0
    @State private var contentHeight: CGFloat = 1

    private var paragraphs: [ChapterParagraph] {
        ChapterTextRepository.paragraphs(for: pdfFile)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.white.ignoresSafeArea()

            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color(hex: "#e8e8e8"))
                        Rectangle()
                            .fill(Color(hex: "#333333"))
                            .frame(width: max(2, geo.size.width * scrollProgress))
                    }
                }
                .frame(height: 3)

                if paragraphs.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "exclamationmark.circle")
                            .font(.largeTitle)
                            .foregroundColor(.gray)
                        Text("Content not available for this chapter.")
                            .foregroundColor(.gray)
                        Spacer()
                    }
                } else {
                    GeometryReader { viewport in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                Text(chapterTitle)
                                    .font(.system(size: 26, weight: .black))
                                    .foregroundColor(Color(hex: "#1a1a1a"))
                                Rectangle()
                                    .fill(Color(hex: "#1a1a1a"))
                                    .frame(width: 60, height: 3)
                                    .padding(.bottom, 10)

                                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, item in
                                    switch item {
                                    case .summaryHeader:
                                        VStack(alignment: .leading, spacing: 14) {
                                            Divider()
                                            Text("CHAPTER SUMMARY")
                                                .font(.headline.weight(.black))
                                                .tracking(2)
                                                .foregroundColor(Color(hex: "#1a1a1a"))
                                        }
                                        .padding(.top, 16)
                                    case .sectionHeading(let heading):
                                        Text(heading)
                                            .font(.title3.weight(.heavy))
                                            .tracking(1)
                                            .foregroundColor(Color(hex: "#111111"))
                                            .padding(.top, 14)
                                    case .quote(let quote):
                                        HStack(alignment: .top, spacing: 12) {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(Color(hex: "#c8a96e"))
                                                .frame(width: 3)
                                            Text(quote)
                                                .font(.body.italic())
                                                .foregroundColor(Color(hex: "#555555"))
                                                .lineSpacing(6)
                                        }
                                    case .body(let text):
                                        Text(text)
                                            .font(.system(size: 18))
                                            .foregroundColor(Color(hex: "#2a2a2a"))
                                            .lineSpacing(8)
                                    }
                                }

                                Divider().padding(.top, 24)

                                Button {
                                    if !isAlreadyCompleted {
                                        onComplete()
                                    }
                                    dismiss()
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "checkmark.circle.fill")
                                        Text(isAlreadyCompleted ? "COMPLETED" : "MARK AS READ")
                                            .font(.subheadline.weight(.heavy))
                                            .tracking(1.5)
                                        if !isAlreadyCompleted {
                                            Text("+\(xpReward) XP")
                                                .font(.caption.weight(.bold))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 3)
                                                .background(Color.white.opacity(0.18))
                                                .cornerRadius(8)
                                        }
                                    }
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 26)
                                    .padding(.vertical, 14)
                                    .background(Color(hex: isAlreadyCompleted ? "#10b981" : "#1a1a1a"))
                                    .clipShape(Capsule())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 28)
                            .padding(.bottom, 60)
                            .background(
                                GeometryReader { contentGeo in
                                    Color.clear.preference(
                                        key: ScrollMetricsPreferenceKey.self,
                                        value: -contentGeo.frame(in: .named("readerScroll")).minY
                                    )
                                    .onAppear {
                                        contentHeight = max(1, contentGeo.size.height - viewport.size.height)
                                    }
                                    .onChange(of: contentGeo.size.height) { newHeight in
                                        contentHeight = max(1, newHeight - viewport.size.height)
                                    }
                                }
                            )
                        }
                        .coordinateSpace(name: "readerScroll")
                        .onPreferenceChange(ScrollMetricsPreferenceKey.self) { offset in
                            let ratio = contentHeight > 0 ? offset / contentHeight : 1
                            scrollProgress = min(1, max(0, ratio))
                        }
                    }
                }
            }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(Color(hex: "#555555"))
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.1))
                    .clipShape(Circle())
            }
            .padding(24)
            .accessibilityLabel("Close reader")
        }
        .preferredColorScheme(.light)
    }
}
