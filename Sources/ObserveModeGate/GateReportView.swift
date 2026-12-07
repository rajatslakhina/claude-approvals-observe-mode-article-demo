#if canImport(SwiftUI)
import SwiftUI

/// Shows a `GateReport`: the aggregate number first, then the per-class decisions.
public struct GateReportView: View {
    let report: GateReport
    let title: String
    let tagline: String?

    /// `tagline` is shown after the aggregate percentage, for example a comment on it.
    public init(report: GateReport, title: String, tagline: String? = nil) {
        self.report = report
        self.title = title
        self.tagline = tagline
    }

    public var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Aggregate").font(.caption).foregroundStyle(.secondary)
                    Text("\(report.totalCorrectApprovals) of \(report.totalWouldApprove) approvals right")
                        .font(.title2.bold())
                    if let p = report.aggregateApprovalPrecision {
                        Text(String(format: "%.1f%%", p * 100) + (tagline.map { " — " + $0 } ?? ""))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if report.excludedForModelChange > 0 {
                        Text("\(report.excludedForModelChange) records left out (different classifier model)")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if let model = report.evaluatedModel {
                        Text("Classifier model: \(model)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Per path class") {
                ForEach(report.classes) { row in
                    ClassRow(report: row)
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct ClassRow: View {
    let report: ClassReport

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(report.name).font(.headline)
                Spacer()
                Text(report.decision.label)
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.18), in: Capsule())
                    .foregroundStyle(color)
            }
            Text(stats).font(.caption.monospaced()).foregroundStyle(.secondary)
            Text(report.decision.reason).font(.footnote)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var stats: String {
        guard report.delegable else {
            return "\(report.observed) PRs · \(report.wouldApprove) would approve · must escalate"
        }
        var s = "\(report.observed) PRs · \(report.wouldApprove) would approve · \(report.falseApprovals) false approvals · \(report.falseHolds) false holds"
        if let b = report.falseApprovalUpperBound {
            s += String(format: " · bound %.1f%%", b * 100)
        }
        return s
    }

    private var color: Color {
        switch report.decision {
        case .promote: .green
        case .keepObserving: .orange
        case .keepHuman: .blue
        case .fixPolicy: .red
        }
    }
}
#endif
