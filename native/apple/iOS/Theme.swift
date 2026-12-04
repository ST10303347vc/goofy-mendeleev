import SwiftUI
import UIKit
import LimitBreakCore

enum LBTheme {
    static let background = Color(hex: "#0a0a14")
    static let deepBackground = Color(hex: "#05050a")
    static let surface = Color(hex: "#1a1a2e")
    static let surfaceElevated = Color(hex: "#111126")
    static let inputBackground = Color(hex: "#0f0f1e")
    static let border = Color(hex: "#2a2a3e")
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: "#9ca3af")
    static let textMuted = Color(hex: "#6b7280")

    static let crimson = Color(hex: "#ff0055")
    static let cyan = Color(hex: "#00f0ff")
    static let gold = Color(hex: "#ffaa00")
    static let emerald = Color(hex: "#10b981")
    static let purple = Color(hex: "#a855f7")
    static let indigo = Color(hex: "#6366f1")

    static func levelColor(for level: Int) -> Color {
        if level <= 4 { return Color(hex: "#10b981") }
        if level <= 8 { return Color(hex: "#3b82f6") }
        if level <= 12 { return Color(hex: "#f59e0b") }
        if level <= 15 { return Color(hex: "#ef4444") }
        return Color(hex: "#9333ea")
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = ((int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff, 255)
        case 8:
            (r, g, b, a) = ((int >> 24) & 0xff, (int >> 16) & 0xff, (int >> 8) & 0xff, int & 0xff)
        default:
            (r, g, b, a) = (255, 255, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }
}

extension Pillar {
    var color: Color {
        Color(hex: accentHex)
    }
}

extension TaskScope {
    var color: Color {
        pillar?.color ?? LBTheme.textSecondary
    }

    var displayName: String {
        pillar?.displayName ?? "General"
    }
}

@MainActor
enum LBHaptics {
    static func selection(enabled: Bool) {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium, enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType, enabled: Bool) {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

struct LBCardModifier: ViewModifier {
    var borderColor: Color = LBTheme.border
    var backgroundColor: Color = LBTheme.surface
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
    }
}

extension View {
    func lbCard(border: Color = LBTheme.border, background: Color = LBTheme.surface, cornerRadius: CGFloat = 16) -> some View {
        modifier(LBCardModifier(borderColor: border, backgroundColor: background, cornerRadius: cornerRadius))
    }
}
