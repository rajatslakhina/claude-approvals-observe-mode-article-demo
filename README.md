# ObserveModeGate

A small Swift library that grades a [Claude Approvals](https://code.claude.com/docs/en/approvals) observe-mode period **per path class**, with a confidence bound, before you let Claude approve pull requests. It comes with an iOS demo app that runs on Simulator.

Article: [Claude Can Approve Your Pull Requests Now. A 98% Observe-Mode Score Isn't Permission.](https://medium.com/@er.rajatlakhina/claude-can-approve-your-pull-requests-now-a-98-observe-mode-score-isnt-permission-65c5e2b0c1b3)

<img src="Demo/Screenshots/pinned.png" alt="The demo app on an iOS 27.2 Simulator. The aggregate card reads 118 of 120 approvals right, 98.3%. Release & trust surface shows Fix the policy, Features & UI shows Keep observing with a 19.1% bound, Tests & docs shows Promote with a 4.6% bound, and Unclassified shows Keep observing with a 49.0% bound." width="360">

## Why

Claude Approvals runs a policy file, `.claude/approvals.yml`, and can approve pull requests on its own. The [setup guide](https://code.claude.com/docs/en/approvals-setup) says to start in observe mode and to enforce "once the Claude Approvals check titles that you see in observe mode match what your reviewers decide". It doesn't give a sample size or a per-path breakdown, so teams end up judging observe mode on one overall number.

On the constructed log in this repo, that overall number is 118 of 120 approvals right (98.3%). Split by path class, the answer is: promote one class, keep observing one, fix the policy for one, and classify the 6 PRs no class covers.

## What the gate does

```swift
import ObserveModeGate

let records = try ObservationLog.decode(jsonData)           // your observe-mode log
let classifier = try PathClassifier(classes: myClasses)      // strictest first
let report = PromotionGate.evaluate(records, classifier: classifier)
for row in report.classes {
    print(row.name, row.decision.label, row.decision.reason)
}
```

1. **Each PR goes to the strictest class it touches.** Classes are listed strictest first. Any path in a non-delegable class wins; otherwise any path no class covers makes the PR `Unclassified`, which never promotes; otherwise the earliest matching class wins. `PathClassifier` refuses duplicate class names and the reserved name `Unclassified`.
2. **Non-delegable classes never promote.** If the policy would have let Claude approve even one PR there, the decision is **Fix the policy**, whatever reviewers decided. If it held every time, **Keep a person**.
3. **Delegable classes promote only when** they have approve verdicts, zero false approvals, a pinned classifier model (or no custom classifier at all), and a Wilson upper bound on the false-approval rate at or below 5%. With zero failures that takes **73** approve verdicts.
4. **Model changes:** the current model is the one on the highest-numbered delegable-class or Unclassified PR that records a model. In delegable classes and Unclassified, records from any other model are left out and counted as excluded. Records with no model, and every record in a non-delegable class, always count.

A false approval is a PR where Claude would have approved but reviewers requested changes, the diff changed before merge, or it was reverted inside your look-back window.

| Type | What it is |
|---|---|
| `ObservedPR` | One PR: number, changed paths, observe verdict, human outcome, classifier model |
| `Glob`, `PathClass`, `PathClassifier` | `*`, `?` and `**` matching, classes strictest first |
| `PromotionGate` | `evaluate`, `wilsonUpperBound`, `cleanApprovalsNeeded` |
| `GateReport`, `ClassReport`, `Decision` | The result, per class |
| `SampleLog` | iOS path classes and the constructed 140-PR log |
| `GateReportView` | The SwiftUI screen the demo shows |

## The iOS classes in the sample

| Class | Delegable | Patterns |
|---|---|---|
| Release & trust surface | No | `**/*.entitlements`, `**/Info.plist`, `**/PrivacyInfo.xcprivacy`, `**/*.storekit`, `**/*.xcdatamodeld/**`, `**/*.xcconfig`, `.github/**`, `**/.claude/**`, `**/CLAUDE.md`, `**/AGENTS.md`, `REVIEW.md`, `**/.mcp.json`, `**/CODEOWNERS` |
| Features & UI | Yes | `Sources/Features/**`, `Sources/**/*View.swift` |
| Tests & docs | Yes | `Tests/**`, `docs/**`, `**/*.md` |

The agent-config files (`CLAUDE.md`, `AGENTS.md`, `.mcp.json`, `.claude/`) are there because the [policy reference](https://code.claude.com/docs/en/approvals-policy) names them as files to write your own rule for: "Don't rely on other files being protected."

A rule for the iOS part of that class in `.claude/approvals.yml`, built from the policy reference's keys:

```yaml
# .claude/approvals.yml, under rules: (the iOS files only; add the agent-config files the same way)
  - purpose: "Entitlements, Info.plist, privacy, StoreKit, Core Data models and xcconfig need a person who didn't write the change."
    paths: ["**/*.entitlements", "**/Info.plist", "**/PrivacyInfo.xcprivacy", "**/*.storekit", "**/*.xcdatamodeld/**", "**/*.xcconfig"]
    nested: inherit
    verdict: { claude: comments, seats: [{ count: 1, from: [humans, "!pr/authors"] }] }
```

Approvals takes the strictest verdict that applies, so a looser rule on `**` can't lower what these files need.

## Results on the constructed log

The log is synthetic: 140 PRs whose outcomes I chose to show the failure shapes. It is not data from a real repository. The observed policy is shaped like the setup guide's "Let Claude approve when Code Review passes" starter, with its override also reading a custom classifier, `repo/change_risk`, pinned to `claude-opus-5-5`. Like the starter, it has no special rule for iOS release files.

| Class | PRs | Would approve | False approvals | Bound | Decision |
|---|---|---|---|---|---|
| Release & trust surface | 14 | 2 (`Info.plist`, `.entitlements`) | 0 | n/a | Fix the policy |
| Features & UI | 40 | 34 | 2 (1 changes requested, 1 reverted) | 19.1% | Keep observing |
| Tests & docs | 80 | 80 | 0 | 4.6% | Promote |
| Unclassified (`Scripts/bump-version.sh`, `fastlane/Fastfile`) | 6 | 4 | 0 | 49.0% | Keep observing |

The second screen runs the same log as if the classifier named the `opus` family. Tests & docs drops to **Keep observing** with "Pin a model ID".

<img src="Demo/Screenshots/alias.png" alt="The demo's second screen, Family alias, with classifier model opus. Tests & docs now shows Keep observing: the classifier names a model family, so its answers can change with no PR. Pin a model ID. The other three classes are unchanged." width="360">

## How to run it

Tested with Xcode 27.2 (Swift 6.4.2). It should build with Xcode 16 or later (Swift 6 tools, project format 77). The demo targets iOS 18; the package supports iOS 18 and macOS 15.

```bash
git clone https://github.com/rajatslakhina/claude-approvals-observe-mode-article-demo.git
cd claude-approvals-observe-mode-article-demo
open Demo.xcodeproj
```

Pick an iPhone Simulator and press Build & Run. No other setup. The demo reads the package through a local package reference in the same repo. To run the library tests: `swift test`.

## Use it on your repo

For each PR during your observe period, record:

- **Changed paths.** For a renamed file, list both the old and the new path; Approvals counts a moved file at both.
- **Verdict.** `wouldApprove` if every rule that applied said `approves`, every changed file was covered by a rule, and the check would have passed; otherwise `wouldHold`. Read it from the last evaluation before merge: the Claude Approvals check and Claude's comment, which [give the reasons](https://code.claude.com/docs/en/approvals-pull-requests). This library doesn't parse check titles.
- **Outcome.** `approvedUnchanged`, `changesRequested` or `reverted`. Record `approvedUnchanged` only after your look-back window (say 14 days) has passed, so late reverts count.
- **Classifier model.** The `model` your classifier's `def.yml` named at the PR's last evaluation (PR numbers follow opening order, so a long-lived PR should carry the model it was last judged by). Leave it out if the rules read no custom classifier.

```json
[
  {"number": 412, "changedPaths": ["App/App.entitlements"], "verdict": "wouldApprove",
   "outcome": "approvedUnchanged", "classifierModel": "claude-opus-5-5"},
  {"number": 413, "changedPaths": ["Tests/FeedTests.swift"], "verdict": "wouldHold",
   "outcome": "changesRequested"}
]
```

Then pass your own classes to `PathClassifier(classes:)`.

## Questions you might have

**Isn't observe mode already the eval?** It's the data. The docs' bar is that check titles "match what your reviewers decide", with no count and no per-path view. This gate adds both.

**Why 73?** It's the smallest number of clean approvals whose Wilson upper bound (the upper end of the two-sided 95% interval, z = 1.96) is 5% or less: 3.8416 / (n + 3.8416) ≤ 0.05. Zero misses in 30 PRs still leaves a bound of 11.4%. Change `GateConfig.maxFalseApprovalRate` if your bar is different; at 10% you need 35.

**Does a nitpick "changes requested" count as a false approval?** In this gate, yes. That errs on the safe side. If your reviewers request changes for style, either record those as `approvedUnchanged` by a written rule, or accept that classes take longer to promote.

**A class had a false approval. How does it ever promote?** It doesn't, on that log. Read the PR, change the policy or the classifier prompt, and start a new observe period with a new log. A changed policy is a different thing to grade.

**What does "Promote" mean in practice?** That the evidence supports enforcing Claude's approval for that class. What a promoted PR then needs (for example `seats: 1`, which the author alone can fill under the starter policy) is still your policy's decision.

**Doesn't Approvals already protect sensitive files?** Its built-in protected files are policy and classifier files, `REVIEW.md`, git files and `CODEOWNERS`. Entitlements, `Info.plist`, privacy manifests and agent config need your own rule.

**Why not let a classifier judge entitlements if it's accurate?** The [classifiers reference](https://code.claude.com/docs/en/approvals-classifiers) warns: "A run reads text that the pull request's author wrote, and that text can try to steer the classifier's answer." On paths that matter, it says to "ask for a person in a rule that reads no classifier."

**Isn't "what reviewers decided" just as fallible?** Yes, it's a baseline, not ground truth. Counting reverts inside a look-back window catches some of what both missed.

**What does it cost?** Observe mode is billed: the Code Reviews and classifier runs a policy starts count against your usage credits. Each custom classifier run stops at a default $10 of estimated spend, and the docs note the bill can be higher. At 73 clean approvals per class, a quieter class can take months to promote.

**Why isn't `project.pbxproj` in the release surface?** Signing settings live there, but in a project that still lists file references nearly every PR touches it, so the class would swallow everything. Move signing settings into an `.xcconfig` (which the class covers), or decide it for your own project.

**What about fastlane and release scripts?** If they can ship a build or change signing, put them in the release surface. The sample leaves `fastlane/Fastfile` and `Scripts/bump-version.sh` uncovered on purpose, to show the Unclassified bucket.

**A PR touches tests and an entitlements file. Which class?** The release surface. The strictest class a PR touches decides.

## Limits

- It grades **paths**. Risk that isn't in a path (a `@MainActor` change inside an ordinary feature file) needs a classifier or a person.
- It grades the policy **you observed**. If you change the policy, start a new observe period.
- If your rules read only `claude/code_review`, there's no model for you to record, so the gate can't detect changes to the model behind Code Review.
- Observe mode doesn't see everything an enforced policy will. Per the [pull request docs](https://code.claude.com/docs/en/approvals-pull-requests), in observe mode no check appears on PRs into branches other than the default (unless they change a policy or classifier file), and a maintainer can vouch for a fork's commit only outside observe mode. Per the classifiers reference, observe mode keeps only a classifier's `findings` and `code` tools.
- The suggested `"!pr/authors"` rule can't be met on a fork's pull request: the policy reference says "On a fork's pull request, no approval counts toward a set that excludes `pr/authors`." Open-source repos need a named maintainer set or a bypass.
- `humans` counts machine users (accounts an agent or script drives) as people, per the policy reference, so take those logins out of the release-surface set too, e.g. `[humans, "!pr/authors", "!your-ci-bot"]`.
- `Glob` supports `*`, `?` and `**`, not `{a,b}` or `[ab]`.
- The decision is per class, not per PR. Enforcing is still your call.

## Verification status

- `rm -rf .build && swift build -Xswiftc -warnings-as-errors`: succeeded, Swift 6.4.2, Xcode 27.2, macOS.
- `swift test`: 35 tests in 6 suites passed.
- Demo built with `xcodebuild` and launched on a new iPhone 18 Pro Simulator (iOS 27.2), both screens, process alive after each launch; screenshots in `Demo/Screenshots`. Script: `Scripts/simulator-run.sh`.
- CI: [run 47876788042](https://github.com/rajatslakhina/claude-approvals-observe-mode-article-demo/actions/runs/47876788042): the `library` job (clean build with warnings as errors + `swift test`) passed; the `demo-on-simulator` job was waiting for a GitHub macOS runner at release time.

## Sources

- Anthropic, [Claude Approvals](https://code.claude.com/docs/en/approvals), [Set up Claude Approvals](https://code.claude.com/docs/en/approvals-setup), [policy file reference](https://code.claude.com/docs/en/approvals-policy), [classifiers](https://code.claude.com/docs/en/approvals-classifiers), [Work with Claude Approvals on a pull request](https://code.claude.com/docs/en/approvals-pull-requests)
- Help Net Security, [Claude Ship coverage, 24 Nov 2026](https://www.helpnetsecurity.com/2026/11/24/anthropic-claude-ship-beta/)

MIT License.
