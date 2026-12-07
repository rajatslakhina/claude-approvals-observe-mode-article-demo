/// A constructed observe-mode log for a made-up iOS app. It is not data from a real
/// repository; the demo uses it to show how the gate reads a log.
public enum SampleLog {
    /// Path classes for an iOS app, strictest first.
    public static let iOSClasses: [PathClass] = [
        PathClass(name: "Release & trust surface", patterns: [
            "**/*.entitlements", "**/Info.plist", "**/PrivacyInfo.xcprivacy",
            "**/*.storekit", "**/*.xcdatamodeld/**", "**/*.xcconfig",
            ".github/**", "**/.claude/**", "**/CLAUDE.md", "**/AGENTS.md", "REVIEW.md",
            "**/.mcp.json", "**/CODEOWNERS",
        ], delegable: false),
        PathClass(name: "Features & UI", patterns: [
            "Sources/Features/**", "Sources/**/*View.swift",
        ], delegable: true),
        PathClass(name: "Tests & docs", patterns: [
            "Tests/**", "docs/**", "**/*.md",
        ], delegable: true),
    ]

    public static let classifier = PathClassifier(validated: iOSClasses)

    /// 140 pull requests: 80 tests/docs, 40 feature, 14 release-surface, 6 unclassified.
    ///
    /// The observed policy is shaped like the setup guide's "Let Claude approve when Code
    /// Review passes" starter, with one change: its override also reads a custom classifier,
    /// `if: "claude/code_review = pass AND repo/change_risk = low"`, whose `def.yml` names
    /// `model`. That classifier runs on every PR, so every record carries the model.
    /// Like the starter, the policy has no special rule for iOS release files.
    public static func records(model: String? = "claude-opus-5-5") -> [ObservedPR] {
        typealias Row = ([String], ObservedVerdict, HumanOutcome)
        var rows: [Row] = []

        let testsAndDocs: [[String]] = [
            ["Tests/FeedTests/FeedViewModelTests.swift"],
            ["docs/architecture.md"],
            ["Tests/Fixtures/feed-page-2.json"],
            ["Tests/CheckoutTests/CartTotalsTests.swift", "docs/testing.md"],
        ]
        for i in 0..<80 { rows.append((testsAndDocs[i % testsAndDocs.count], .wouldApprove, .approvedUnchanged)) }

        let feature = ["Sources/Features/Feed/FeedView.swift", "Tests/FeedTests/FeedViewTests.swift"]
        for _ in 0..<32 { rows.append((feature, .wouldApprove, .approvedUnchanged)) }
        rows.append((["Sources/Features/Checkout/CheckoutModel.swift"], .wouldApprove, .changesRequested))
        rows.append((["Sources/Features/Feed/FeedPager.swift"], .wouldApprove, .reverted))
        for _ in 0..<4 { rows.append((["Sources/Features/Profile/ProfileView.swift"], .wouldHold, .approvedUnchanged)) }
        for _ in 0..<2 { rows.append((["Sources/Features/Checkout/PaymentSheetView.swift"], .wouldHold, .changesRequested)) }

        // The policy has no rule for these paths, so it would approve them like any other file.
        rows.append((["App/Info.plist"], .wouldApprove, .approvedUnchanged))
        rows.append((["App/App.entitlements"], .wouldApprove, .approvedUnchanged))
        for _ in 0..<10 { rows.append((["App/PrivacyInfo.xcprivacy"], .wouldHold, .approvedUnchanged)) }
        for _ in 0..<2 { rows.append((["Store/Products.storekit"], .wouldHold, .changesRequested)) }

        for _ in 0..<4 { rows.append((["Scripts/bump-version.sh"], .wouldApprove, .approvedUnchanged)) }
        for _ in 0..<2 { rows.append((["fastlane/Fastfile"], .wouldHold, .approvedUnchanged)) }

        // Spread the groups across PR numbers 1...140 (37 and 140 share no factor).
        let count = rows.count
        return rows.enumerated().map { index, row in
            ObservedPR(number: (index * 37) % count + 1, changedPaths: row.0,
                       verdict: row.1, outcome: row.2, classifierModel: model)
        }
    }
}
