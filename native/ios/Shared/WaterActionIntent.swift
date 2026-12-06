import AppIntents
import Foundation

@available(iOS 17.0, *)
enum WidgetWaterAction: String, AppEnum {
    case add, undo
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Water action"
    static var caseDisplayRepresentations: [WidgetWaterAction: DisplayRepresentation] = [
        .add: "Add 150 ml", .undo: "Undo 150 ml"
    ]
}
@available(iOS 17.0, *)
struct WaterActionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Update Goofy water"
    static var description = IntentDescription("Records or undoes 150 ml in Goofy's canonical on-device tracker.")
    static var openAppWhenRun: Bool { false }
    #if compiler(>=6.2)
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .background }
    #endif
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @Parameter(title: "Action") var action: WidgetWaterAction
    init() { action = .add }
    init(action: WidgetWaterAction) { self.action = action }
    @MainActor func perform() async throws -> some IntentResult {
        #if GOOFY_WIDGET_EXTENSION
        // LiveActivityIntent is dispatched to the containing app. The extension is never a writer.
        try rejectExtensionWaterWrite()
        #else
        try GoofyModel.shared.performWidgetWaterAction(action)
        #endif
        return .result()
    }
}
enum WidgetWaterIntentError: LocalizedError {
    case openApp, unavailable
    var errorDescription: String? {
        switch self {
        case .openApp: return "Unlock and open Goofy to update water."
        case .unavailable: return "Goofy could not update water. Open the app to check your tracker."
        }
    }
}

#if GOOFY_WIDGET_EXTENSION
private func rejectExtensionWaterWrite() throws { throw WidgetWaterIntentError.openApp }
#endif
