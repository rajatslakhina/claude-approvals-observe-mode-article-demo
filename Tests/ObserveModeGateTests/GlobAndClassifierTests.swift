import Testing
@testable import ObserveModeGate

@Suite("Glob")
struct GlobTests {
    @Test func doubleStarMatchesZeroOrMoreFolders() {
        let g = Glob("**/Info.plist")
        #expect(g.matches("Info.plist"))
        #expect(g.matches("App/Info.plist"))
        #expect(g.matches("App/Extensions/Widget/Info.plist"))
        #expect(!g.matches("App/Info.plist.bak"))
    }

    @Test func singleStarStaysInsideOneFolder() {
        let g = Glob("Tests/*.swift")
        #expect(g.matches("Tests/A.swift"))
        #expect(!g.matches("Tests/Sub/A.swift"))
    }

    @Test func trailingDoubleStarMatchesEverythingBelow() {
        let g = Glob("Model.xcdatamodeld/**")
        #expect(g.matches("Model.xcdatamodeld/Model.xcdatamodel/contents"))
        #expect(!g.matches("Other/Model.xcdatamodeld/contents"))
        #expect(Glob("**/*.xcdatamodeld/**").matches("App/Model.xcdatamodeld/v2.xcdatamodel/contents"))
    }

    @Test func questionMarkAndMultipleStars() {
        #expect(Glob("v?.json").matches("v2.json"))
        #expect(!Glob("v?.json").matches("v10.json"))
        #expect(Glob("*View*.swift").matches("FeedViewModel.swift"))
        #expect(!Glob("*View.swift").matches("FeedViewModel.swift"))
    }

    @Test func dotFoldersMatch() {
        #expect(Glob(".github/**").matches(".github/workflows/ci.yml"))
        #expect(Glob("**/CLAUDE.md").matches("Packages/Core/CLAUDE.md"))
    }

    @Test func emptyInputs() {
        #expect(!Glob("**/*.md").matches(""))
        #expect(Glob("**").matches(""))
        #expect(!Glob("a").matches(""))
    }
}

@Suite("PathClassifier")
struct ClassifierTests {
    let classifier = SampleLog.classifier

    func pr(_ paths: [String]) -> ObservedPR {
        ObservedPR(number: 1, changedPaths: paths, verdict: .wouldApprove,
                   outcome: .approvedUnchanged, classifierModel: nil)
    }

    @Test func mustEscalatePathWinsOverEverythingElse() {
        #expect(classifier.className(for: pr(["Tests/A.swift", "App/App.entitlements"])) == "Release & trust surface")
        #expect(classifier.className(for: pr(["Scripts/x.sh", "App/Info.plist"])) == "Release & trust surface")
    }

    @Test func claudeMdIsReleaseSurfaceNotDocs() {
        #expect(classifier.className(for: pr(["CLAUDE.md"])) == "Release & trust surface")
        #expect(classifier.className(for: pr(["docs/CLAUDE.md"])) == "Release & trust surface")
        #expect(classifier.className(for: pr(["README.md"])) == "Tests & docs")
        #expect(classifier.className(for: pr(["AGENTS.md"])) == "Release & trust surface")
        #expect(classifier.className(for: pr(["REVIEW.md"])) == "Release & trust surface")
        #expect(classifier.className(for: pr([".mcp.json"])) == "Release & trust surface")
        #expect(classifier.className(for: pr(["Packages/Core/.claude/settings.json"])) == "Release & trust surface")
    }

    @Test func strictestDelegableClassWins() {
        #expect(classifier.className(for: pr(["Tests/A.swift", "Sources/Features/Feed/FeedView.swift"])) == "Features & UI")
    }

    @Test func anyUncoveredPathMakesItUnclassified() {
        #expect(classifier.className(for: pr(["Tests/A.swift", "Scripts/bump.sh"])) == unclassifiedClassName)
        #expect(classifier.className(for: pr([])) == unclassifiedClassName)
    }
}
