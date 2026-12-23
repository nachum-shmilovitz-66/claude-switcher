import Foundation

/// What to ask GitHub about this app's releases, and how to read the answer. The request itself is made by
/// `UpdateChecker` in the app, the only network code there is.
public enum ReleaseCheck {
    public enum Answer: Equatable {
        case upToDate
        case newer(String)
    }

    /// The list and not only the latest one: a release can be for one system only, and then an earlier one counts.
    public static let releases = URL(string: "https://api.github.com/repos/nachum-shmilovitz-66/claude-switcher/releases?per_page=30")!

    /// Built from the version alone, so an answer can never choose which page opens.
    public static func page(of version: String) -> URL? {
        guard let parts = parts(of: version) else { return nil }
        let clean = parts.map(String.init).joined(separator: ".")
        return URL(string: "https://github.com/nachum-shmilovitz-66/claude-switcher/releases/tag/v\(clean)")
    }

    /// nil when this isn't a usable answer, which is not the same as being up to date. Only releases with a file for this
    /// system count.
    public static func read(status: Int, body: Data, current: String, fileEnding: String) -> Answer? {
        struct Release: Decodable {
            struct File: Decodable { let name: String }
            let tag_name: String
            let draft: Bool
            let prerelease: Bool
            let assets: [File]
        }
        guard status == 200, let mine = parts(of: current),
              let all = try? JSONDecoder().decode([Release].self, from: body) else { return nil }
        let released = all.filter { !$0.draft && !$0.prerelease && parts(of: $0.tag_name) != nil }
        guard !released.isEmpty else { return nil }
        let newest = released.filter { $0.assets.contains { $0.name.hasSuffix(fileEnding) } }
            .compactMap { parts(of: $0.tag_name) }.max { $0.lexicographicallyPrecedes($1) }
        guard let newest, mine.lexicographicallyPrecedes(newest) else { return .upToDate }
        return .newer(newest.map(String.init).joined(separator: "."))
    }

    /// Once a day, counted from the last real answer: a failed check doesn't count.
    public static func isDue(lastAnswer: Date?, now: Date) -> Bool {
        guard let lastAnswer else { return true }
        let passed = now.timeIntervalSince(lastAnswer)
        return passed >= 24 * 60 * 60 || passed < 0   // below 0: the clock was set back
    }

    /// "v1.2.3" or "1.2.3" as numbers; nil for anything else.
    private static func parts(of version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? version.dropFirst() : Substring(version)
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ (1...6).contains($0.utf8.count) && $0.utf8.allSatisfy { (48...57).contains($0) } })
        else { return nil }
        return parts.compactMap { Int($0) }
    }
}
