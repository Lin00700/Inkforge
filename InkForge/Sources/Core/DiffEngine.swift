import Foundation

enum DiffKind {
    case equal
    case insert
    case delete

    var marker: String {
        switch self {
        case .equal: return " "
        case .insert: return "+"
        case .delete: return "-"
        }
    }
}

struct DiffLine: Identifiable, Equatable {
    let id: Int
    let kind: DiffKind
    let text: String
    let oldNumber: Int?
    let newNumber: Int?
}

struct DiffResult: Equatable {
    let lines: [DiffLine]
    let additions: Int
    let deletions: Int

    var hasChanges: Bool { additions > 0 || deletions > 0 }

    var summary: String {
        additions == 0 && deletions == 0 ? "无改动" : "+\(additions)  −\(deletions)"
    }
}

/// 行级差异：先裁掉公共前后缀，再用 LCS 求最小编辑序列。
/// 手机上的单文件通常几百到几千行，O(n·m) 在裁剪后足够快；
/// 超过安全阈值时退化为「整体替换」，保证不卡死。
enum DiffEngine {

    static let maxCells = 2_500_000

    static func diff(old: String, new: String, ignoreWhitespace: Bool = false) -> DiffResult {
        if old == new {
            return DiffResult(lines: [], additions: 0, deletions: 0)
        }
        var oldLines = old.components(separatedBy: "\n").map { normalize($0, ignoreWhitespace) }
        var newLines = new.components(separatedBy: "\n").map { normalize($0, ignoreWhitespace) }

        var prefix = 0
        while prefix < oldLines.count && prefix < newLines.count && oldLines[prefix] == newLines[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < (oldLines.count - prefix) && suffix < (newLines.count - prefix)
            && oldLines[oldLines.count - 1 - suffix] == newLines[newLines.count - 1 - suffix] {
            suffix += 1
        }

        let oldMiddle = Array(oldLines[prefix..<(oldLines.count - suffix)])
        let newMiddle = Array(newLines[prefix..<(newLines.count - suffix)])

        var result: [DiffLine] = []
        var idCounter = 0
        var additions = 0
        var deletions = 0

        func append(_ kind: DiffKind, _ text: String, _ oldNumber: Int?, _ newNumber: Int?) {
            result.append(DiffLine(id: idCounter, kind: kind, text: text, oldNumber: oldNumber, newNumber: newNumber))
            idCounter += 1
            if kind == .insert { additions += 1 }
            if kind == .delete { deletions += 1 }
        }

        for index in 0..<prefix {
            append(.equal, oldLines[index], index + 1, index + 1)
        }

        let startOld = prefix + 1
        let startNew = prefix + 1

        if oldMiddle.count * newMiddle.count > maxCells {
            for (i, line) in oldMiddle.enumerated() {
                append(.delete, line, startOld + i, nil)
            }
            for (i, line) in newMiddle.enumerated() {
                append(.insert, line, nil, startNew + i)
            }
        } else {
            let script = lcsScript(old: oldMiddle, new: newMiddle)
            var oldIndex = 0
            var newIndex = 0
            for step in script {
                switch step {
                case .equal:
                    append(.equal, oldMiddle[oldIndex], startOld + oldIndex, startNew + newIndex)
                    oldIndex += 1
                    newIndex += 1
                case .delete:
                    append(.delete, oldMiddle[oldIndex], startOld + oldIndex, nil)
                    oldIndex += 1
                case .insert:
                    append(.insert, newMiddle[newIndex], nil, startNew + newIndex)
                    newIndex += 1
                }
            }
        }

        let suffixStartOld = oldLines.count - suffix + 1
        let suffixStartNew = newLines.count - suffix + 1
        for index in 0..<suffix {
            append(.equal, oldLines[oldLines.count - suffix + index], suffixStartOld + index, suffixStartNew + index)
        }

        oldLines.removeAll()
        newLines.removeAll()
        return DiffResult(lines: result, additions: additions, deletions: deletions)
    }

    private enum Step {
        case equal
        case delete
        case insert
    }

    private static func lcsScript(old: [String], new: [String]) -> [Step] {
        let n = old.count
        let m = new.count
        if n == 0 { return Array(repeating: .insert, count: m) }
        if m == 0 { return Array(repeating: .delete, count: n) }

        var table = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if old[i] == new[j] {
                    table[i][j] = table[i + 1][j + 1] + 1
                } else {
                    table[i][j] = max(table[i + 1][j], table[i][j + 1])
                }
            }
        }

        var script: [Step] = []
        var i = 0
        var j = 0
        while i < n && j < m {
            if old[i] == new[j] {
                script.append(.equal)
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                script.append(.delete)
                i += 1
            } else {
                script.append(.insert)
                j += 1
            }
        }
        while i < n { script.append(.delete); i += 1 }
        while j < m { script.append(.insert); j += 1 }
        return script
    }

    /// 生成标准 unified diff 文本，方便贴给 AI 或存进提交说明。
    static func unified(_ diff: DiffResult, path: String, context: Int = 3) -> String {
        guard diff.hasChanges else { return "" }
        var output: [String] = ["--- a/\(path)", "+++ b/\(path)"]
        let lines = diff.lines
        var index = 0
        while index < lines.count {
            while index < lines.count && lines[index].kind == .equal { index += 1 }
            guard index < lines.count else { break }

            let start = max(0, index - context)
            var lastChange = index
            var probe = index
            while probe < lines.count {
                if lines[probe].kind != .equal {
                    lastChange = probe
                } else if probe - lastChange > context * 2 {
                    break
                }
                probe += 1
            }
            let end = min(lines.count, lastChange + context + 1)
            guard end > start else { break }
            let slice = Array(lines[start..<end])
            let oldStart = slice.first(where: { $0.oldNumber != nil })?.oldNumber ?? 0
            let newStart = slice.first(where: { $0.newNumber != nil })?.newNumber ?? 0
            let oldCount = slice.filter { $0.kind != .insert }.count
            let newCount = slice.filter { $0.kind != .delete }.count
            output.append("@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@")
            for line in slice {
                output.append(line.kind.marker + line.text)
            }
            index = end
        }
        return output.joined(separator: "\n")
    }

    /// 差异预览只展示改动附近的行，长文件不刷屏。
    static func compact(_ diff: DiffResult, context: Int = 2, limit: Int = 400) -> [DiffLine] {
        guard diff.hasChanges else { return [] }
        let lines = diff.lines
        var keep = Set<Int>()
        for (index, line) in lines.enumerated() where line.kind != .equal {
            for offset in -context...context {
                let target = index + offset
                if target >= 0 && target < lines.count {
                    keep.insert(target)
                }
            }
        }
        var output: [DiffLine] = []
        var lastKept = -10
        for index in 0..<lines.count where keep.contains(index) {
            if index != lastKept + 1 && !output.isEmpty {
                output.append(DiffLine(id: -index, kind: .equal, text: "⋯", oldNumber: nil, newNumber: nil))
            }
            output.append(lines[index])
            lastKept = index
            if output.count >= limit { break }
        }
        return output
    }

    private static func normalize(_ line: String, _ ignoreWhitespace: Bool) -> String {
        guard ignoreWhitespace else { return line }
        return line.replacingOccurrences(of: "\t", with: " ").trimmingCharacters(in: .whitespaces)
    }
}
