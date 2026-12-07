/// A group of paths that you decide to delegate, or never delegate, as one unit.
public struct PathClass: Sendable, Hashable, Identifiable {
    public let name: String
    public let patterns: [Glob]
    /// `false` for paths where a person must always approve, whatever any classifier says.
    public let delegable: Bool

    public var id: String { name }

    public init(name: String, patterns: [String], delegable: Bool) {
        self.name = name
        self.patterns = patterns.map(Glob.init)
        self.delegable = delegable
    }

    public func matches(_ path: String) -> Bool {
        patterns.contains { $0.matches(path) }
    }
}

/// The name of the bucket for pull requests that touch a path no class covers.
public let unclassifiedClassName = "Unclassified"

public enum PathClassifierError: Error, Equatable {
    case duplicateName(String)
    case reservedName(String)
}

public struct PathClassifier: Sendable {
    /// Classes in order, strictest first. A path belongs to the first class that matches it.
    public let classes: [PathClass]

    /// Fails if two classes share a name, or a class uses the reserved `Unclassified` name,
    /// since either would merge buckets in the report.
    public init(classes: [PathClass]) throws(PathClassifierError) {
        var seen = Set<String>()
        for c in classes {
            if c.name == unclassifiedClassName { throw .reservedName(c.name) }
            if !seen.insert(c.name).inserted { throw .duplicateName(c.name) }
        }
        self.classes = classes
    }

    /// For class lists already known to be valid, such as `SampleLog.iOSClasses`
    /// (a test checks it with the throwing initializer).
    init(validated classes: [PathClass]) {
        self.classes = classes
    }

    /// The class a whole pull request is judged under.
    ///
    /// 1. If any changed path is in a non-delegable class, the earliest such class wins.
    /// 2. Otherwise, if any changed path matches no class, the PR is unclassified.
    /// 3. Otherwise, the earliest class among its paths wins (the strictest delegable one).
    public func className(for pr: ObservedPR) -> String {
        let indices = pr.changedPaths.map { path in classes.firstIndex { $0.matches(path) } }
        let matched = indices.compactMap { $0 }
        if let strictest = matched.filter({ !classes[$0].delegable }).min() {
            return classes[strictest].name
        }
        guard matched.count == indices.count, let strictest = matched.min() else {
            return unclassifiedClassName
        }
        return classes[strictest].name
    }
}
