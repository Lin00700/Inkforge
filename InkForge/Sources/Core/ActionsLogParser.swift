import Foundation

struct LogIssue: Identifiable, Equatable {
    let id: String
    let message: String
    let file: String?
    let line: Int?
    let column: Int?
    let level: String
    let lineNumber: Int
}

struct LogDigest: Equatable {
    let issues: [LogIssue]
    let failedCommand: String?
    let buildFailed: Bool
    let totalLines: Int

    var isEmpty: Bool { issues.isEmpty && failedCommand == nil && !buildFailed }
}

/// 从 xcodebuild / Swift 编译器 / Fastlane / Flutter 日志里提取关键报错。
enum ActionsLogParser {

    static let errorMarkers = ["error:", "fatal error:", "** BUILD FAILED **", "BUILD FAILED", "Undefined symbols",
                               "The following build commands failed", "xcodebuild: error", "Command CompileSwift failed",
                               "Execution failed for task", "No such module", "Cannot find type", "Segmentation fault",
                               "Swift Compiler Error", "FAILURE:", "CompileSwiftSources normal arm64"]

    static func digest(from log: String, maxIssues: Int = 80) -> LogDigest {
        let lines = log.components(separatedBy: "\n")
        var issues: [LoggedIssueBuilder] = []
        var seen = Set<String>()
        var failedCommand: String?
        var buildFailed = false

        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.replacingOccurrences(of: "\u{1B}", with: "")
            let lower = line.lowercased()

            if lower.contains("** build failed **") || line.contains("BUILD FAILED") {
                buildFailed = true
            }
            if failedCommand == nil && lower.contains("the following build commands failed") {
                let tail = lines.dropFirst(index + 1).prefix(4).joined(separator: " ")
                failedCommand = tail.trimmingCharacters(in: .whitespaces)
            }

            guard let issue = parse(line: line, index: index + 1) else { continue }
            let key = "\(issue.file ?? "")|\(issue.line ?? 0)|\(issue.message)"
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            if issues.count < maxIssues {
                issues.append(issue)
            }
        }

        let mapped = issues.enumerated().map { offset, builder in
            LogIssue(id: "\(offset)-\(builder.lineNumber)", message: builder.message, file: builder.file,
                     line: builder.line, column: builder.column, level: builder.level, lineNumber: builder.lineNumber)
        }
        return LogDigest(issues: mapped, failedCommand: failedCommand, buildFailed: buildFailed || !mapped.isEmpty, totalLines: lines.count)
    }

    struct LoggedIssueBuilder {
        let message: String
        let file: String?
        let line: Int?
        let column: Int?
        let level: String
        let lineNumber: Int
    }

    static func parse(line rawLine: String, index: Int) -> LoggedIssueBuilder? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, line.count < 4000 else { return nil }
        // 跳过 GitHub 自身的注解噪音
        if line.hasPrefix("##[error]") {
            let body = String(line.dropFirst(9)).trimmingCharacters(in: .whitespaces)
            if body.isEmpty { return nil }
            return LoggedIssueBuilder(message: body, file: nil, line: nil, column: nil, level: "error", lineNumber: index)
        }
        // Swift 诊断：/path/File.swift:12:34: error: message
        if let diagnostic = parseSwiftDiagnostic(line, index: index) {
            return diagnostic
        }
        let lower = line.lowercased()
        if lower.contains("fatal error:") {
            return LoggedIssueBuilder(message: line, file: nil, line: nil, column: nil, level: "fatal", lineNumber: index)
        }
        if lower.contains("error:") {
            return LoggedIssueBuilder(message: line, file: nil, line: nil, column: nil, level: "error", lineNumber: index)
        }
        if lower.contains("undefined symbols") || lower.contains("no such module") || lower.contains("cannot find type") {
            return LoggedIssueBuilder(message: line, file: nil, line: nil, column: nil, level: "error", lineNumber: index)
        }
        return nil
    }

    static func parseSwiftDiagnostic(_ line: String, index: Int) -> LoggedIssueBuilder? {
        // 形如：/Users/runner/work/Repo/Repo/Sources/App.swift:12:5: error: cannot find 'foo' in scope
        guard let errorRange = line.range(of: ": error:") ?? line.range(of: ": fatal error:") else { return nil }
        let prefix = String(line[..<errorRange.lowerBound])
        let isFatal = line[errorRange.lowerBound...].hasPrefix(": fatal")
        let level = isFatal ? "fatal" : "error"
        let message = String(line[errorRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        let components = prefix.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count >= 3 else { return nil }
        let lineNumber = Int(components[components.count - 2].trimmingCharacters(in: .whitespaces))
        let column = Int(components[components.count - 1].trimmingCharacters(in: .whitespaces))
        var path = components.dropLast(2).joined(separator: ":")
        if let marker = path.range(of: "/work/") {
            // 去掉 runner 前缀，保留仓库内相对路径
            let after = String(path[marker.upperBound...])
            let parts = after.split(separator: "/")
            if parts.count > 2 {
                path = parts.dropFirst(2).joined(separator: "/")
            }
        }
        if path.hasPrefix("file://") { path = String(path.dropFirst(7)) }
        guard !path.isEmpty else { return nil }
        return LoggedIssueBuilder(message: message, file: path, line: lineNumber, column: column, level: level, lineNumber: index)
    }

    /// 取出每条报错前后几行，拼成给 AI 的上下文。
    static func contextSnippet(from log: String, around issue: LogIssue, radius: Int = 6) -> String {
        let lines = log.components(separatedBy: "\n")
        let center = issue.lineNumber - 1
        let start = max(0, center - radius)
        let end = min(lines.count - 1, center + radius)
        guard start <= end else { return "" }
        return lines[start...end].enumerated().map { offset, line in
            let number = start + offset + 1
            return String(format: "%5d | %@", number, line)
        }.joined(separator: "\n")
    }

    /// 从日志里猜出最相关的仓库文件，供 AI 修错时自动勾选上下文。
    static func referencedPaths(from log: String, repoNames: [String]) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        for issue in digest(from: log, maxIssues: 120).issues {
            guard let file = issue.file else { continue }
            var cleaned = file
            if let range = cleaned.range(of: "/work/") {
                let parts = String(cleaned[range.upperBound...]).split(separator: "/")
                if parts.count > 2 { cleaned = parts.dropFirst(2).joined(separator: "/") }
            }
            if cleaned.hasPrefix("/") {
                cleaned = cleaned.split(separator: "/").last.map(String.init) ?? cleaned
            }
            guard !seen.contains(cleaned) else { continue }
            seen.insert(cleaned)
            found.append(cleaned)
            if found.count >= 8 { break }
        }
        return found
    }

    /// 把高亮用的行号挑出来：报错行 + 失败命令行。
    static func highlightedLineNumbers(in log: String) -> Set<Int> {
        var result = Set<Int>()
        let lines = log.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            if lower.contains("error:") || lower.contains("fatal") || lower.contains("build failed") {
                result.insert(index + 1)
            }
        }
        return result
    }
}
