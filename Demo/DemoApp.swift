import ObserveModeGate
import SwiftUI

/// Launch with `-screen alias` to evaluate the same log as if the classifier named the
/// `opus` family instead of a pinned model ID; anything else opens the pinned run.
@main
struct DemoApp: App {
    var body: some Scene {
        WindowGroup {
            RootView(screen: UserDefaults.standard.string(forKey: "screen") == "alias" ? .alias : .pinned)
        }
    }
}

enum Screen: String, CaseIterable, Identifiable {
    case pinned = "Pinned model"
    case alias = "Family alias"
    var id: Self { self }
}

struct RootView: View {
    @State var screen: Screen

    var body: some View {
        NavigationStack {
            GateReportView(report: report, title: "Observe-mode gate",
                           tagline: "looks like a green light. It isn't one.")
                .safeAreaInset(edge: .top) {
                    Picker("Classifier model", selection: $screen) {
                        ForEach(Screen.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                }
        }
    }

    private var report: GateReport {
        let records = screen == .alias ? SampleLog.records(model: "opus") : SampleLog.records()
        return PromotionGate.evaluate(records, classifier: SampleLog.classifier)
    }
}
