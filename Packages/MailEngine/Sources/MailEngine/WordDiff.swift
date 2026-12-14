import Foundation

/// Word-level comparison, to highlight what a proposed rewrite changes.
public enum WordDiff {
    /// Ranges of `revised` whose words are not in the longest common word sequence with `original`.
    public static func changedRanges(from original: String, to revised: String) -> [Range<String.Index>] {
        let old = words(in: original).map { original[$0].lowercased() }
        let newRanges = words(in: revised)
        let new = newRanges.map { revised[$0].lowercased() }
        guard !new.isEmpty else { return [] }
        // ponytail: O(n·m) LCS table; drafts are a few hundred words, switch to Myers if bodies grow.
        var table = Array(repeating: Array(repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in stride(from: old.count - 1, through: 0, by: -1) {
            for j in stride(from: new.count - 1, through: 0, by: -1) {
                table[i][j] = old[i] == new[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var kept = Set<Int>()
        var i = 0, j = 0
        while i < old.count, j < new.count {
            if old[i] == new[j] {
                kept.insert(j); i += 1; j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return newRanges.indices.filter { !kept.contains($0) }.map { newRanges[$0] }
    }

    static func words(in text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { _, range, _, _ in ranges.append(range) }
        return ranges
    }
}
