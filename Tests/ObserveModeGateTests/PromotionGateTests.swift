import Foundation
import Testing
@testable import ObserveModeGate

@Suite("Wilson bound")
struct WilsonTests {
    @Test func zeroFailuresIsZSquaredOverNPlusZSquared() throws {
        let b = try #require(PromotionGate.wilsonUpperBound(failures: 0, trials: 30))
        #expect(abs(b - 3.8416 / 33.8416) < 1e-9)
        #expect(abs(b - 0.1135) < 0.0001)
    }

    @Test func knownValueWithFailures() throws {
        // 2 of 34: p = 0.0588; Wilson 95% upper bound ≈ 0.191.
        let b = try #require(PromotionGate.wilsonUpperBound(failures: 2, trials: 34))
        #expect(abs(b - 0.1910) < 0.001)
    }

    @Test func invalidInputsGiveNil() {
        #expect(PromotionGate.wilsonUpperBound(failures: 0, trials: 0) == nil)
        #expect(PromotionGate.wilsonUpperBound(failures: -1, trials: 5) == nil)
        #expect(PromotionGate.wilsonUpperBound(failures: 6, trials: 5) == nil)
        #expect(PromotionGate.wilsonUpperBound(failures: 5, trials: 5) == 1)
    }

    @Test func seventyThreeCleanApprovalsAreNeededForFivePercent() throws {
        #expect(PromotionGate.cleanApprovalsNeeded(maxRate: 0.05) == 73)
        let at72 = try #require(PromotionGate.wilsonUpperBound(failures: 0, trials: 72))
        let at73 = try #require(PromotionGate.wilsonUpperBound(failures: 0, trials: 73))
        #expect(at72 > 0.05)
        #expect(at73 <= 0.05)
        #expect(PromotionGate.cleanApprovalsNeeded(maxRate: 0.10) == 35)
        #expect(PromotionGate.cleanApprovalsNeeded(maxRate: 0) == Int.max)
    }
}

@Suite("Promotion gate on the sample log")
struct SampleGateTests {
    let report = PromotionGate.evaluate(SampleLog.records(), classifier: SampleLog.classifier)

    func row(_ name: String) throws -> ClassReport {
        try #require(report.classes.first { $0.name == name })
    }

    @Test func sampleHas140DistinctPRNumbers() {
        let numbers = Set(SampleLog.records().map(\.number))
        #expect(numbers.count == 140)
        #expect(numbers.min() == 1 && numbers.max() == 140)
    }

    @Test func aggregateLooksGreen() throws {
        #expect(report.totalWouldApprove == 120)
        #expect(report.totalCorrectApprovals == 118)
        let p = try #require(report.aggregateApprovalPrecision)
        #expect(abs(p - 118.0 / 120.0) < 1e-12)
        #expect(report.excludedForModelChange == 0)
    }

    @Test func testsAndDocsPromote() throws {
        let r = try row("Tests & docs")
        #expect(r.observed == 80 && r.wouldApprove == 80 && r.falseApprovals == 0)
        #expect(r.decision == .promote)
        let b = try #require(r.falseApprovalUpperBound)
        #expect(abs(b - 3.8416 / 83.8416) < 1e-9)
    }

    @Test func featuresKeepObservingBecauseOfFalseApprovals() throws {
        let r = try row("Features & UI")
        #expect(r.observed == 40 && r.wouldApprove == 34)
        #expect(r.falseApprovals == 2 && r.falseHolds == 4)
        #expect(r.decision == .keepObserving("2 false approvals. Read each one before anything else."))
    }

    @Test func releaseSurfaceIsAPolicyBugEvenThoughReviewersAgreed() throws {
        let r = try row("Release & trust surface")
        #expect(r.observed == 14 && r.wouldApprove == 2 && r.falseApprovals == 0)
        #expect(r.falseApprovalUpperBound == nil)
        guard case .fixPolicy = r.decision else { Issue.record("expected fixPolicy"); return }
    }

    @Test func unclassifiedNeverPromotes() throws {
        let r = try row(unclassifiedClassName)
        #expect(r.observed == 6)
        #expect(r.decision == .keepObserving("6 PRs touch paths no class covers. Classify them first."))
    }

    @Test func classesComeOutStrictestFirst() {
        #expect(report.classes.map(\.name) == ["Release & trust surface", "Features & UI", "Tests & docs", unclassifiedClassName])
    }
}

@Suite("Model changes")
struct ModelTests {
    @Test func familyAliasBlocksPromotion() throws {
        let report = PromotionGate.evaluate(SampleLog.records(model: "opus"), classifier: SampleLog.classifier)
        let r = try #require(report.classes.first { $0.name == "Tests & docs" })
        guard case .keepObserving(let reason) = r.decision else { Issue.record("expected keepObserving"); return }
        #expect(reason.contains("Pin a model ID"))
        #expect(report.evaluatedModel == "opus")
    }

    @Test func aliasCheckIsCaseInsensitive() throws {
        let report = PromotionGate.evaluate(SampleLog.records(model: "Sonnet"), classifier: SampleLog.classifier)
        let r = try #require(report.classes.first { $0.name == "Tests & docs" })
        #expect(r.decision != .promote)
    }

    @Test func recordsFromAnEarlierModelAreLeftOut() throws {
        // 80 clean tests/docs approvals, but the first 40 came from an older model.
        let records = (1...80).map { n in
            ObservedPR(number: n, changedPaths: ["Tests/T\(n).swift"], verdict: .wouldApprove,
                       outcome: .approvedUnchanged,
                       classifierModel: n <= 40 ? "claude-opus-5" : "claude-opus-5-5")
        }
        let report = PromotionGate.evaluate(records, classifier: SampleLog.classifier)
        #expect(report.excludedForModelChange == 40)
        #expect(report.evaluatedModel == "claude-opus-5-5")
        let r = try #require(report.classes.first)
        #expect(r.wouldApprove == 40)
        #expect(r.decision == .keepObserving("40 clean approvals; the bound needs 73."))
    }

    @Test func nilModelRecordsAndMustEscalateRecordsAreNeverDropped() throws {
        // Latest PR has no model; delegable records from two models; a release-surface
        // "would approve" from the older model must still surface as a policy bug.
        var records: [ObservedPR] = (1...80).map { n in
            ObservedPR(number: n, changedPaths: ["Tests/T\(n).swift"], verdict: .wouldApprove,
                       outcome: .approvedUnchanged,
                       classifierModel: n <= 20 ? "claude-opus-5" : "claude-opus-5-5")
        }
        records.append(ObservedPR(number: 81, changedPaths: ["App/App.entitlements"], verdict: .wouldApprove,
                                  outcome: .approvedUnchanged, classifierModel: "claude-opus-5"))
        records.append(ObservedPR(number: 82, changedPaths: ["docs/a.md"], verdict: .wouldApprove,
                                  outcome: .approvedUnchanged, classifierModel: nil))
        let report = PromotionGate.evaluate(records, classifier: SampleLog.classifier)
        #expect(report.evaluatedModel == "claude-opus-5-5")
        #expect(report.excludedForModelChange == 20)
        let release = try #require(report.classes.first { $0.name == "Release & trust surface" })
        guard case .fixPolicy = release.decision else { Issue.record("expected fixPolicy"); return }
        let docs = try #require(report.classes.first { $0.name == "Tests & docs" })
        #expect(docs.wouldApprove == 61)   // 60 from the current model + 1 with no model
        #expect(docs.decision == .keepObserving("61 clean approvals; the bound needs 73."))
    }

    @Test func aliasElsewhereDoesNotBlockAClassWithNoClassifierRecords() throws {
        // Features PRs read a classifier named by alias; Tests & docs PRs read none.
        var records: [ObservedPR] = (1...80).map { n in
            ObservedPR(number: n, changedPaths: ["Tests/T\(n).swift"], verdict: .wouldApprove,
                       outcome: .approvedUnchanged, classifierModel: nil)
        }
        records.append(ObservedPR(number: 81, changedPaths: ["Sources/Features/A/AView.swift"],
                                  verdict: .wouldApprove, outcome: .approvedUnchanged, classifierModel: "opus"))
        let report = PromotionGate.evaluate(records, classifier: SampleLog.classifier)
        #expect(report.evaluatedModel == "opus")
        let docs = try #require(report.classes.first { $0.name == "Tests & docs" })
        #expect(docs.decision == .promote)
        let features = try #require(report.classes.first { $0.name == "Features & UI" })
        #expect(features.decision != .promote)
    }

    @Test func noClassifierMeansNoModelCheck() throws {
        let report = PromotionGate.evaluate(SampleLog.records(model: nil), classifier: SampleLog.classifier)
        #expect(report.evaluatedModel == nil)
        #expect(try #require(report.classes.first { $0.name == "Tests & docs" }).decision == .promote)
    }
}

@Suite("Edge cases")
struct EdgeTests {
    let classifier = SampleLog.classifier

    @Test func unclassifiedNeverPromotesEvenWith80CleanApprovals() throws {
        let records = (1...80).map { n in
            ObservedPR(number: n, changedPaths: ["Scripts/x.sh"], verdict: .wouldApprove,
                       outcome: .approvedUnchanged, classifierModel: nil)
        }
        let r = try #require(PromotionGate.evaluate(records, classifier: classifier).classes.first)
        #expect(r.name == unclassifiedClassName)
        #expect(r.decision == .keepObserving("80 PRs touch paths no class covers. Classify them first."))
    }

    @Test func tinyRatesDoNotOverflow() {
        #expect(PromotionGate.cleanApprovalsNeeded(maxRate: 1e-20) == Int.max)
        #expect(PromotionGate.cleanApprovalsNeeded(maxRate: 0.999) == 1)
    }

    @Test func classifierRejectsDuplicateAndReservedNames() throws {
        let a = PathClass(name: "A", patterns: ["a/**"], delegable: true)
        #expect(throws: PathClassifierError.duplicateName("A")) { try PathClassifier(classes: [a, a]) }
        let u = PathClass(name: unclassifiedClassName, patterns: ["x"], delegable: true)
        #expect(throws: PathClassifierError.reservedName(unclassifiedClassName)) { try PathClassifier(classes: [u]) }
        #expect(throws: Never.self) { try PathClassifier(classes: SampleLog.iOSClasses) }
    }

    @Test func emptyLog() {
        let report = PromotionGate.evaluate([], classifier: classifier)
        #expect(report.classes.isEmpty)
        #expect(report.aggregateApprovalPrecision == nil)
    }

    @Test func mustEscalateClassThatAlwaysHeldKeepsAPerson() throws {
        let records = [ObservedPR(number: 1, changedPaths: ["App/App.entitlements"], verdict: .wouldHold,
                                  outcome: .approvedUnchanged, classifierModel: nil)]
        let r = try #require(PromotionGate.evaluate(records, classifier: classifier).classes.first)
        guard case .keepHuman = r.decision else { Issue.record("expected keepHuman"); return }
    }

    @Test func delegableClassWithOnlyHoldsKeepsObserving() throws {
        let records = [ObservedPR(number: 1, changedPaths: ["Tests/A.swift"], verdict: .wouldHold,
                                  outcome: .approvedUnchanged, classifierModel: nil)]
        let r = try #require(PromotionGate.evaluate(records, classifier: classifier).classes.first)
        #expect(r.decision == .keepObserving("No approve verdicts yet."))
        #expect(r.falseApprovalUpperBound == nil)
        #expect(r.falseHolds == 1)
    }

    @Test func oneRevertAmong200StillBlocks() throws {
        var records = (1...199).map { n in
            ObservedPR(number: n, changedPaths: ["Tests/T.swift"], verdict: .wouldApprove,
                       outcome: .approvedUnchanged, classifierModel: nil)
        }
        records.append(ObservedPR(number: 200, changedPaths: ["Tests/T.swift"], verdict: .wouldApprove,
                                  outcome: .reverted, classifierModel: nil))
        let r = try #require(PromotionGate.evaluate(records, classifier: classifier).classes.first)
        #expect(r.falseApprovals == 1)
        guard case .keepObserving = r.decision else { Issue.record("expected keepObserving"); return }
    }

    @Test func decodesTheReadmeJSONFormat() throws {
        let json = """
        [{"number": 412, "changedPaths": ["App/App.entitlements"], "verdict": "wouldApprove",
          "outcome": "approvedUnchanged", "classifierModel": "claude-opus-5-5"},
         {"number": 413, "changedPaths": ["Tests/A.swift"], "verdict": "wouldHold",
          "outcome": "changesRequested"}]
        """
        let records = try ObservationLog.decode(Data(json.utf8))
        #expect(records.count == 2)
        #expect(records[0].isFalseApproval == false)
        #expect(records[1].classifierModel == nil)
        #expect(throws: DecodingError.self) {
            try ObservationLog.decode(Data(#"[{"number": 1}]"#.utf8))
        }
    }
}
