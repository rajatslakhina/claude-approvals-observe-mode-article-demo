/// A small path matcher for the subset of glob syntax this library needs:
/// `*` (any characters inside one folder), `?` (one character inside one folder)
/// and `**` (any number of whole folders, including none).
///
/// It does not implement `{a,b}` or `[ab]`, which Claude Approvals' `paths`
/// also accept. Write one pattern per alternative instead.
public struct Glob: Sendable, Hashable, CustomStringConvertible {
    public let pattern: String
    private let segments: [Substring]

    public init(_ pattern: String) {
        self.pattern = pattern
        self.segments = pattern.split(separator: "/", omittingEmptySubsequences: true)
    }

    public var description: String { pattern }

    /// Whether `path` (relative to the repository root, `/`-separated) matches.
    public func matches(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        return Glob.match(segments[...], parts[...])
    }

    private static func match(_ pattern: ArraySlice<Substring>, _ path: ArraySlice<Substring>) -> Bool {
        guard let head = pattern.first else { return path.isEmpty }
        if head == "**" {
            let rest = pattern.dropFirst()
            // `**` swallows zero or more whole segments.
            var remaining = path
            while true {
                if match(rest, remaining) { return true }
                guard !remaining.isEmpty else { return false }
                remaining = remaining.dropFirst()
            }
        }
        guard let segment = path.first else { return false }
        return matchSegment(Array(head), Array(segment)) && match(pattern.dropFirst(), path.dropFirst())
    }

    /// Matches one path segment against one pattern segment with `*` and `?`.
    private static func matchSegment(_ p: [Character], _ s: [Character]) -> Bool {
        var pi = 0, si = 0
        var starPattern = -1, starSubject = 0
        while si < s.count {
            if pi < p.count, p[pi] == "?" || p[pi] == s[si], p[pi] != "*" {
                pi += 1; si += 1
            } else if pi < p.count, p[pi] == "*" {
                starPattern = pi; starSubject = si; pi += 1
            } else if starPattern >= 0 {
                pi = starPattern + 1; starSubject += 1; si = starSubject
            } else {
                return false
            }
        }
        while pi < p.count, p[pi] == "*" { pi += 1 }
        return pi == p.count
    }
}
