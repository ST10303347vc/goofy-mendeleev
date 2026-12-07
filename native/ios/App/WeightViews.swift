import SwiftUI
import Charts
import GoofyCore

private func weightText(_ kg: Double, unit: WeightUnit) -> String {
    "\(unit.display(kg).formatted(.number.precision(.fractionLength(1)))) \(unit.rawValue)"
}
private func weightEntries(_ state: TrackerState) -> [WeightEntry] {
    state.weightEntries.enumerated().sorted { $0.element.day == $1.element.day ? $0.offset < $1.offset : $0.element.day < $1.element.day }.map(\.element)
}

struct WeightSummaryRow: View {
    let state: TrackerState
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Weight").font(.headline)
                if let latest = weightEntries(state).last {
                    Text(weightText(latest.kilograms, unit: state.weightUnit)).monospacedDigit()
                    Text(latest.day).font(.caption).foregroundStyle(GoofyTheme.muted)
                } else { Text("Log your first measurement").font(.subheadline) }
            }
            Spacer(minLength: 0)
            Chart(weightEntries(state).suffix(14)) { entry in
                LineMark(x: .value("Date", entry.day), y: .value("Weight", entry.kilograms)).foregroundStyle(GoofyTheme.ink)
                PointMark(x: .value("Date", entry.day), y: .value("Weight", entry.kilograms)).foregroundStyle(GoofyTheme.ink)
            }.chartYScale(domain: .automatic(includesZero: false)).chartXAxis(.hidden).chartYAxis(.hidden).frame(width: 76, height: 36).accessibilityHidden(true)
            Image(systemName: "chevron.right").accessibilityHidden(true)
        }.foregroundStyle(GoofyTheme.ink).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
    }
}

/// A local modal: stationary when it fits, scrolling only when keyboard or larger text requires it.
struct WeightPopup<Content: View>: View {
    let title: String
    let close: () -> Void
    var closeTitle = "Cancel"
    var closeIdentifier = "weightCancel"
    var focusRevision = 0
    @ViewBuilder let content: () -> Content
    @AccessibilityFocusState private var focused: Bool
    @State private var contentHeight: CGFloat = 80
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.28).ignoresSafeArea().accessibilityHidden(true)
                panel {
                    ScrollView {
                        content().padding(16).fixedSize(horizontal: false, vertical: true)
                            .background {
                                GeometryReader { proxy in
                                    Color.clear
                                        .onAppear { contentHeight = proxy.size.height }
                                        .onChange(of: proxy.size.height) { contentHeight = $0 }
                                }
                            }
                    }.modifier(WeightOverflowBounce())
                        .frame(height: min(contentHeight, max(60, geometry.size.height - 100)))
                }.frame(maxWidth: 420).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)

            }.frame(width: geometry.size.width, height: geometry.size.height)
        }.accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close).onAppear { focused = true }
            .onChange(of: focusRevision) { _ in focused = true }
    }
    private func panel<Inner: View>(@ViewBuilder inner: () -> Inner) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
                Spacer(minLength: 0)
                Button(action: close) { Text(closeTitle).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier(closeIdentifier)
            }.padding(.horizontal, 16)
            Rectangle().fill(GoofyTheme.line).frame(height: 1)
            inner()
        }.foregroundStyle(GoofyTheme.ink).background(GoofyTheme.paper).overlay(Rectangle().stroke(GoofyTheme.ink))
    }
}

struct WeightEditor: View {
    @ObservedObject var model: GoofyModel
    var entry: WeightEntry? = nil
    var isTarget = false
    let close: () -> Void
    @State private var amount = ""
    @State private var unit = WeightUnit.kg
    @State private var date = Date()
    @State private var choosingDate = false
    @State private var dateBeforeSelection = Date()
    @FocusState private var keyboard: Bool
    private var kilograms: Double? { Double(amount.replacingOccurrences(of: ",", with: ".")).map(unit.kilograms) }
    private var valid: Bool { kilograms.map { $0.isFinite && (1...1_000).contains($0) } ?? false }
    var body: some View {
        WeightPopup(title: choosingDate ? "Measurement date" : isTarget ? "Weight goal" : entry == nil ? "Log weight" : "Edit weight", close: {
            if choosingDate { date = dateBeforeSelection; choosingDate = false } else { close() }
        }) {
            VStack(alignment: .leading, spacing: 12) {
                if choosingDate {
                    dateSelector
                    DatePicker("Measurement date", selection: $date, in: ...model.now, displayedComponents: .date)
                        .datePickerStyle(.wheel).labelsHidden().frame(height: 216).clipped().environment(\.calendar, model.calendar).environment(\.timeZone, model.calendar.timeZone).accessibilityIdentifier("weightDatePicker")
                    Button { choosingDate = false } label: { WeightActionLabel(title: "Done choosing date") }.buttonStyle(.plain).accessibilityIdentifier("weightDateDone")
                } else {
                HStack(spacing: 0) {
                    ForEach(WeightUnit.allCases, id: \.self) { choice in
                        Button {
                            if let kg = kilograms, kg.isFinite { amount = unitValue(kg, choice) }
                            unit = choice
                        } label: { WeightSelectionLabel(title: choice.rawValue, selected: unit == choice) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(unit == choice ? .isSelected : [])
                            .accessibilityIdentifier("weightUnit-\(choice.rawValue)")
                    }
                }
                TextField(isTarget ? "Goal weight" : "Weight", text: $amount)
                    .keyboardType(.decimalPad).focused($keyboard).padding(10).frame(minHeight: 44)
                    .overlay(Rectangle().stroke(GoofyTheme.line)).accessibilityIdentifier("weightAmount")
                if !isTarget { dateSelector }
                Text(isTarget ? "Choose a target above, below or equal to your latest weight for gain, loss or maintenance. No points or ratings." : "Enter 1–1,000 kg (or the equivalent in lb). Stored privately on this iPhone.")
                    .font(.caption).foregroundStyle(GoofyTheme.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if isTarget, model.state.weightTargetKG != nil {
                        Button { keyboard = false; if model.perform({ try $0.setWeightTarget(nil, unit: unit) }) { close() } } label: { WeightActionLabel(title: "Remove goal") }.buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    Button {
                        guard let value = Double(amount.replacingOccurrences(of: ",", with: ".")), valid else { return }
                        keyboard = false
                        let success = model.perform { store in
                            if isTarget { try store.setWeightTarget(value, unit: unit) }
                            else { try store.saveWeight(id: entry?.id, day: store.dayKey(date), value: value, unit: unit) }
                        }
                        if success { close() }
                    } label: { WeightActionLabel(title: "Save", primary: true, enabled: valid) }
                        .buttonStyle(.plain).disabled(!valid).accessibilityIdentifier("weightSave")
                }
                }
            }
        }.onAppear {
            unit = model.state.weightUnit
            let kg = isTarget ? model.state.weightTargetKG : entry?.kilograms
            if let kg { amount = unitValue(kg, unit) }
            date = entry.flatMap { model.store?.date(forDayKey: $0.day) } ?? model.now
        }.toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { keyboard = false } } }
    }
    private var dateSelector: some View {
        Button {
            keyboard = false
            if choosingDate { choosingDate = false }
            else { dateBeforeSelection = date; choosingDate = true }
        } label: {
            HStack {
                Text("Date"); Spacer()
                Text(date, format: Date.FormatStyle(date: .abbreviated, time: .omitted, calendar: model.calendar, timeZone: model.calendar.timeZone))
                Image(systemName: choosingDate ? "chevron.up" : "chevron.down")
            }.padding(10).frame(minHeight: 44).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("weightDate")
    }
    private func unitValue(_ kg: Double, _ unit: WeightUnit) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), unit.display(kg)) }
}

struct WeightTrendScreen: View {
    @ObservedObject var model: GoofyModel
    let close: () -> Void
    @State private var period = 30
    @State private var editor = false
    @State private var target = false
    @State private var history = false
    @State private var editing: WeightEntry?
    @AccessibilityFocusState private var actionFocused: Bool
    @AccessibilityFocusState private var goalFocused: Bool
    @AccessibilityFocusState private var historyFocused: Bool
    @State private var historyFocusRevision = 0
    @State private var deleting: WeightEntry?
    private var entries: [WeightEntry] { weightEntries(model.state) }
    private var visible: [WeightEntry] {
        let start = model.calendar.date(byAdding: .day, value: -(period - 1), to: model.now)!
        let key = model.store?.dayKey(start) ?? ""
        return entries.filter { $0.day >= key && $0.day <= model.today }
    }
    var body: some View {
        ZStack {
            WeightPopup(title: "Weight", close: close, closeTitle: "Close", closeIdentifier: "weightClose") {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 0) {
                        periodButton("Week", days: 7)
                        periodButton("Month", days: 30)
                        periodButton("Year", days: 365)
                    }
                    if let latest = entries.last {
                        Text(weightText(latest.kilograms, unit: model.state.weightUnit)).font(.title2).monospacedDigit()
                        Text("Latest · \(latest.day)").font(.caption).foregroundStyle(GoofyTheme.muted)
                    }
                    WeightTrendChart(entries: visible, target: model.state.weightTargetKG, unit: model.state.weightUnit, calendar: model.calendar, start: model.calendar.date(byAdding: .day, value: -(period - 1), to: model.now)!, end: model.now)
                    if visible.isEmpty { Text("No measurements in this period.").foregroundStyle(GoofyTheme.muted) }
                    HStack(alignment: .center, spacing: 12) {
                        Button { target = true; editor = true } label: {
                            if let kg = model.state.weightTargetKG {
                                Label("Goal · \(weightText(kg, unit: model.state.weightUnit))", systemImage: "flag.fill")
                                    .font(.subheadline).monospacedDigit().foregroundStyle(GoofyTheme.ink)
                                    .padding(8).frame(minHeight: 44)
                                    .overlay(Rectangle().stroke(GoofyTheme.gold, lineWidth: 2)).contentShape(Rectangle())
                            } else { WeightActionLabel(title: "Set goal") }
                        }.buttonStyle(.plain).accessibilityIdentifier("weightTarget").accessibilityFocused($goalFocused)
                            .accessibilityHint("Opens weight goal")
                        Spacer(minLength: 0)
                        Button { editing = nil; target = false; editor = true } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                                .overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Log weight")
                            .accessibilityIdentifier("trendLogWeight").accessibilityFocused($actionFocused)
                    }
                    Button { history = true } label: {
                        HStack { Text("History"); Spacer(); Image(systemName: "chevron.right") }
                            .padding(12).frame(minHeight: 44).overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("weightShowHistory").accessibilityFocused($historyFocused)
                }
            }.opacity(editor || history ? 0 : 1).accessibilityHidden(editor || history).allowsHitTesting(!editor && !history)
            if history {
                WeightPopup(title: "Weight history", close: { history = false }, closeTitle: "Close", closeIdentifier: "weightHistoryClose", focusRevision: historyFocusRevision) {
                    VStack(alignment: .leading, spacing: 12) {
                        if entries.isEmpty { Text("No measurements yet.") }
                        ForEach(entries.reversed()) { entry in
                            WeightHistoryRow(entry: entry, unit: model.state.weightUnit, edit: { editing = entry; target = false; editor = true }, delete: { deleting = entry })
                        }
                        Text("Manual measurements. Private exports include weight and goals.").font(.caption).foregroundStyle(GoofyTheme.muted)
                    }
                }.opacity(editor ? 0 : 1).accessibilityHidden(editor).allowsHitTesting(!editor)
            }
            if editor { WeightEditor(model: model, entry: editing, isTarget: target) { editor = false } }
        }.onChange(of: editor) { if !$0 { if history { historyFocusRevision += 1 } else if target { goalFocused = true } else { actionFocused = true } } }
            .onChange(of: history) { if !$0 { historyFocused = true } }
            .alert("Delete weight?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Cancel", role: .cancel) { deleting = nil }
                Button("Delete weight", role: .destructive) { if let entry = deleting { model.perform { try $0.deleteWeight(id: entry.id) } }; deleting = nil }
            } message: { Text("Removes this measurement from the current tracker. Earlier recovery copies and external exports may retain it.") }
    }
    private func periodButton(_ title: String, days: Int) -> some View {
        Button { period = days } label: { WeightSelectionLabel(title: title, selected: period == days) }.buttonStyle(.plain)
            .accessibilityAddTraits(period == days ? .isSelected : [])
    }
}

private struct WeightHistoryRow: View {
    let entry: WeightEntry
    let unit: WeightUnit
    let edit: () -> Void
    let delete: () -> Void
    var body: some View {
        HStack(alignment: .top) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(weightText(entry.kilograms, unit: unit)).monospacedDigit()
                    Text(entry.day).font(.caption)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.accessibilityLabel("Edit \(weightText(entry.kilograms, unit: unit)), \(entry.day)").accessibilityIdentifier("weightHistory-\(entry.day)")
            Button(action: delete) { Image(systemName: "trash").frame(width: 44, height: 44) }
                .accessibilityLabel("Delete weight, \(entry.day)").accessibilityIdentifier("weightDelete-\(entry.day)")
        }.foregroundStyle(GoofyTheme.ink).overlay(alignment: .bottom) { Rectangle().fill(GoofyTheme.line).frame(height: 1) }
    }
}

private struct WeightTrendChart: View {
    let entries: [WeightEntry]
    let target: Double?
    let unit: WeightUnit
    let calendar: Calendar
    let start: Date
    let end: Date
    private func date(_ day: String) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
    }
    var body: some View {
        Chart {
            ForEach(entries) { entry in
                LineMark(x: .value("Date", date(entry.day)), y: .value(unit.rawValue, unit.display(entry.kilograms))).foregroundStyle(GoofyTheme.ink)
                PointMark(x: .value("Date", date(entry.day)), y: .value(unit.rawValue, unit.display(entry.kilograms))).foregroundStyle(GoofyTheme.ink)
                    .accessibilityLabel(entry.day).accessibilityValue(weightText(entry.kilograms, unit: unit))
            }
            if let target {
                RuleMark(y: .value("Goal", unit.display(target))).foregroundStyle(GoofyTheme.gold).lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 3]))
                    .accessibilityLabel("Goal").accessibilityValue(weightText(target, unit: unit))
            }
        }.chartXScale(domain: calendar.startOfDay(for: start)...calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end))!).chartYScale(domain: .automatic(includesZero: false)).chartYAxisLabel(unit.rawValue).frame(height: 210)
            .accessibilityIdentifier("weightTrendChart")
    }
}

private struct WeightOverflowBounce: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *) { content.scrollBounceBehavior(.basedOnSize) }
        else { content }
    }
}

struct WeightActionLabel: View {
    let title: String
    var primary = false
    var enabled = true
    var body: some View {
        Text(title).padding(.horizontal, 12).frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(primary ? GoofyTheme.paper : GoofyTheme.ink)
            .background(primary ? GoofyTheme.accent.opacity(enabled ? 1 : 0.3) : GoofyTheme.paper)
            .overlay(Rectangle().stroke(primary ? GoofyTheme.accent.opacity(enabled ? 1 : 0.3) : GoofyTheme.line))
            .contentShape(Rectangle())
    }
}
private struct WeightSelectionLabel: View {
    let title: String
    let selected: Bool
    var body: some View {
        Text(title).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? GoofyTheme.paper : GoofyTheme.ink)
            .background(selected ? GoofyTheme.ink : GoofyTheme.paper)
            .overlay(Rectangle().stroke(GoofyTheme.line)).contentShape(Rectangle())
    }
}
