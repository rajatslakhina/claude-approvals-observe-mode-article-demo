import Foundation

/// What to do with one path class at the end of an observe-mode period.
public enum Decision: Sendable, Hashable {
    /// Enough clean "would approve" verdicts to trust Claude's approval on this class.
    case promote
    /// Not enough evidence yet, or evidence against. Stay in observe mode for this class.
    case keepObserving(String)
    /// A must-escalate class where the policy held every time. Keep a person, in a rule
    /// that reads no classifier.
    case keepHuman(String)
    /// A must-escalate class where the policy would have let Claude approve. That is a
    /// bug in the policy file, whatever reviewers decided.
    case fixPolicy(String)

    public var label: String {
        switch self {
        case .promote: "Promote"
        case .keepObserving: "Keep observing"
        case .keepHuman: "Keep a person"
        case .fixPolicy: "Fix the policy"
        }
    }

    public var reason: String {
        switch self {
        case .promote: "Clean approvals pass the bound."
        case .keepObserving(let r), .keepHuman(let r), .fixPolicy(let r): r
        }
    }
}

public struct GateConfig: Sendable, Hashable {
    /// The most false approvals per 100 you will accept, as the 95% Wilson upper bound.
    public var maxFalseApprovalRate: Double
    /// Family aliases whose newest model can change with no pull request.
    public var floatingModelAliases: Set<String>

    public init(maxFalseApprovalRate: Double = 0.05,
                floatingModelAliases: Set<String> = ["opus", "sonnet", "haiku"]) {
        self.maxFalseApprovalRate = maxFalseApprovalRate
        self.floatingModelAliases = floatingModelAliases
    }
}

public struct ClassReport: Sendable, Hashable, Identifiable {
    public let name: String
    public let delegable: Bool
    public let observed: Int
    public let wouldApprove: Int
    public let falseApprovals: Int
    public let falseHolds: Int
    /// 95% Wilson upper bound on the false-approval rate. `nil` with no approve verdicts,
    /// and for a non-delegable class.
    public let falseApprovalUpperBound: Double?
    public let decision: Decision

    public var id: String { name }
}

public struct GateReport: Sendable, Hashable {
    public let classes: [ClassReport]
    /// Approve verdicts across every class, and how many of them people accepted as-is.
    public let totalWouldApprove: Int
    public let totalCorrectApprovals: Int
    /// Delegable-class and Unclassified records left out because a different classifier model produced them.
    public let excludedForModelChange: Int
    /// The classifier model of the highest-numbered delegable-class or Unclassified PR that
    /// recorded one; `nil` if none did.
    public let evaluatedModel: String?

    /// The single number that looks like a green light and is not one.
    public var aggregateApprovalPrecision: Double? {
        totalWouldApprove == 0 ? nil : Double(totalCorrectApprovals) / Double(totalWouldApprove)
    }
}

public enum PromotionGate {
    /// z for a two-sided 95% interval.
    public static let z = 1.96

    /// Wilson score upper bound for `failures` out of `trials`. `nil` when `trials` is 0
    /// or `failures` is outside `0...trials`.
    public static func wilsonUpperBound(failures: Int, trials: Int) -> Double? {
        guard trials > 0, failures >= 0, failures <= trials else { return nil }
        let n = Double(trials)
        let p = Double(failures) / n
        let z2 = z * z
        let centre = p + z2 / (2 * n)
        let margin = z * ((p * (1 - p) / n + z2 / (4 * n * n))).squareRoot()
        return min(1, (centre + margin) / (1 + z2 / n))
    }

    /// The fewest approve verdicts, all clean, that bring the bound to `maxRate` or below.
    /// With zero failures the bound is z²/(n+z²), so n ≥ z²(1−r)/r.
    public static func cleanApprovalsNeeded(maxRate: Double) -> Int {
        guard maxRate > 0, maxRate < 1 else { return Int.max }
        let estimate = (z * z * (1 - maxRate) / maxRate).rounded(.up)
        // Very small rates would overflow Int; no team will collect that many PRs anyway.
        guard estimate < 1e12 else { return Int.max }
        var n = max(1, Int(estimate))
        // Guard against floating-point edges: step until the bound really passes.
        while let bound = wilsonUpperBound(failures: 0, trials: n), bound > maxRate { n += 1 }
        while n > 1, let bound = wilsonUpperBound(failures: 0, trials: n - 1), bound <= maxRate { n -= 1 }
        return n
    }

    public static func evaluate(_ records: [ObservedPR], classifier: PathClassifier,
                                config: GateConfig = GateConfig()) -> GateReport {
        // Classifier answers can change when the model changes. The current model is the
        // one recorded on the delegable-class or Unclassified PR with the highest number that
        // names a model.
        // PR numbers follow opening order, so record on each PR the model of its last
        // evaluation, not of its first. In delegable
        // classes and Unclassified, records from any other model are left out. Records with no model (no
        // custom classifier read) always count, and so does every record in a non-delegable
        // class: a "would approve" there is a policy bug whichever model produced it.
        let delegableNames = Set(classifier.classes.filter(\.delegable).map(\.name)).union([unclassifiedClassName])
        let classified = records.map { (pr: $0, name: classifier.className(for: $0)) }
        let latestModel = classified
            .filter { delegableNames.contains($0.name) && $0.pr.classifierModel != nil }
            .max { $0.pr.number < $1.pr.number }?.pr.classifierModel
        let floating = latestModel.map { config.floatingModelAliases.contains($0.lowercased()) } ?? false

        var grouped: [String: [ObservedPR]] = [:]
        var current: [ObservedPR] = []
        for (pr, name) in classified {
            if delegableNames.contains(name), let model = pr.classifierModel, model != latestModel { continue }
            grouped[name, default: []].append(pr)
            current.append(pr)
        }

        var names = classifier.classes.map(\.name)
        names.append(unclassifiedClassName)
        let needed = cleanApprovalsNeeded(maxRate: config.maxFalseApprovalRate)

        let reports: [ClassReport] = names.compactMap { name in
            guard let prs = grouped[name], !prs.isEmpty else { return nil }
            let delegable = classifier.classes.first { $0.name == name }?.delegable ?? true
            let approve = prs.filter { $0.verdict == .wouldApprove }
            let falseApprovals = prs.filter(\.isFalseApproval).count
            let falseHolds = prs.filter(\.isFalseHold).count
            // A bound means nothing for a class you never delegate.
            let bound = delegable ? wilsonUpperBound(failures: falseApprovals, trials: approve.count) : nil

            let decision: Decision
            if !delegable {
                decision = approve.isEmpty
                    ? .keepHuman("Held all \(prs.count). Keep this in a rule that reads no classifier.")
                    : .fixPolicy("Claude could have approved \(approve.count) of \(prs.count). Reviewers accepting them doesn't help: a person must approve here.")
            } else if name == unclassifiedClassName {
                decision = .keepObserving("\(prs.count) PRs touch paths no class covers. Classify them first.")
            } else if falseApprovals > 0 {
                decision = .keepObserving("\(falseApprovals) false approval\(falseApprovals == 1 ? "" : "s"). Read each one before anything else.")
            } else if approve.isEmpty {
                decision = .keepObserving("No approve verdicts yet.")
            } else if floating && prs.contains(where: { $0.classifierModel != nil }) {
                decision = .keepObserving("The classifier names a model family, so its answers can change with no PR. Pin a model ID.")
            } else if let b = bound, b <= config.maxFalseApprovalRate {
                decision = .promote
            } else {
                decision = .keepObserving("\(approve.count) clean approvals; the bound needs \(needed).")
            }

            return ClassReport(name: name, delegable: delegable, observed: prs.count,
                               wouldApprove: approve.count, falseApprovals: falseApprovals,
                               falseHolds: falseHolds, falseApprovalUpperBound: bound,
                               decision: decision)
        }

        let allApprove = current.filter { $0.verdict == .wouldApprove }
        return GateReport(classes: reports,
                          totalWouldApprove: allApprove.count,
                          totalCorrectApprovals: allApprove.filter { !$0.outcome.isBad }.count,
                          excludedForModelChange: records.count - current.count,
                          evaluatedModel: latestModel)
    }
}
