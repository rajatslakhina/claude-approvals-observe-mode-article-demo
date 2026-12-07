import Foundation

/// What the policy would have done on a pull request while it ran in observe mode.
///
/// You record this yourself from the **Claude Approvals** check and Claude's comment
/// on each pull request. The library does not parse check titles.
public enum ObservedVerdict: String, Codable, Sendable, Hashable {
    /// Every rule that applied said `claude: approves`, every changed file was covered by a
    /// rule, and the check would have passed, so Claude would have posted an approval.
    case wouldApprove
    /// Anything else: a rule said `comments` or `blocks`, a changed file had no rule, or the
    /// check wouldn't have passed.
    case wouldHold
}

/// What actually happened to the pull request with people in charge.
public enum HumanOutcome: String, Codable, Sendable, Hashable {
    /// Reviewers approved the diff that observe mode last evaluated, and it was not
    /// reverted inside your look-back window. Only record this once the window has passed.
    case approvedUnchanged
    /// A reviewer requested changes, or the diff had to change before merge.
    case changesRequested
    /// It merged, then was reverted inside your look-back window.
    case reverted

    /// Whether this outcome means the change was not safe to approve as observed.
    public var isBad: Bool { self != .approvedUnchanged }
}

/// One pull request seen while the policy was in observe mode.
public struct ObservedPR: Codable, Sendable, Hashable, Identifiable {
    public let number: Int
    public let changedPaths: [String]
    public let verdict: ObservedVerdict
    public let outcome: HumanOutcome
    /// The model your custom classifier's `def.yml` names: an exact model ID such as
    /// `claude-opus-5-5`, or a family alias such as `opus`. `nil` if the rules that
    /// applied read no custom classifier.
    public let classifierModel: String?

    public var id: Int { number }

    public init(number: Int, changedPaths: [String], verdict: ObservedVerdict,
                outcome: HumanOutcome, classifierModel: String?) {
        self.number = number
        self.changedPaths = changedPaths
        self.verdict = verdict
        self.outcome = outcome
        self.classifierModel = classifierModel
    }

    /// Observe mode would have let Claude approve something people did not accept as-is.
    public var isFalseApproval: Bool { verdict == .wouldApprove && outcome.isBad }
    /// Observe mode would have held something people approved unchanged (a cost, not a risk).
    public var isFalseHold: Bool { verdict == .wouldHold && !outcome.isBad }
}

public enum ObservationLog {
    /// Decodes a JSON array of `ObservedPR` records, the format the README documents.
    public static func decode(_ data: Data) throws -> [ObservedPR] {
        try JSONDecoder().decode([ObservedPR].self, from: data)
    }
}
