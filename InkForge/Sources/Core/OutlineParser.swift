import Foundation

enum OutlineKind: String {
    case type
    case function
    case mark
    case property

    var symbol: String {
        switch self {
        case .type: return "◇"
        case .function: return "ƒ"
        case .mark: return "§"
        case .property: return "·"
        }
    }
}

struct OutlineItem: Identifiable, Equatable {
    let id: String
    let title: String
    let line: Int
    let kind: OutlineKind
    let depth: Int
}

/// 轻量代码大纲：扫描 struct / class / enum / protocol / extension / func / // MARK:。
/// 只做行级匹配，容忍前置修饰词与缩进，够用来做长文件快速跳转。
enum OutlineParser {

    static func items(in text: String, language: CodeLanguage = .swift) -> [OutlineItem] {
        guard language == .swift || language == .generic else { return markItems(in: text) }
        var items: [OutlineItem] = []
        var lineNumber = 0
        var inBlockComment = false

        text.enumerateLines { line, _ in
            lineNumber += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return }

            if inBlockComment {
                if trimmed.contains("*/") { inBlockComment = false }
                return
            }
            if trimmed.hasPrefix("/*") {
                if !trimmed.contains("*/") { inBlockComment = true }
                return
            }
            if trimmed.hasPrefix("//") {
                if let mark = markTitle(trimmed) {
                    items.append(OutlineItem(id: "\(lineNumber)-mark", title: mark, line: lineNumber, kind: .mark, depth: 0))
                }
                return
            }

            let indent = leadingSpaces(line)
            let depth = min(indent / 4, 6)

            if let name = declarationName(in: trimmed), !name.isEmpty {
                items.append(OutlineItem(id: "\(lineNumber)-type", title: name, line: lineNumber, kind: .type, depth: depth))
                return
            }

            if let funcName = functionName(in: trimmed) {
                items.append(OutlineItem(id: "\(lineNumber)-func", title: funcName, line: lineNumber, kind: .function, depth: depth))
            }
        }
        return items
    }

    static func markTitle(_ line: String) -> String? {
        guard let range = line.range(of: "MARK:") else { return nil }
        var title = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        while title.hasPrefix("-") || title.hasPrefix("=") {
            title = String(title.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return title
    }

    private static func declarationName(in line: String) -> String? {
        for keyword in ["struct ", "class ", "enum ", "protocol ", "extension ", "actor "] {
            guard let range = line.range(of: keyword) else { continue }
            // 排除 func 参数或字符串里出现的词
            let prefix = line[..<range.lowerBound]
            if prefix.contains("(") { continue }
            if prefix.contains("\"") { continue }
            let rest = line[range.upperBound...]
            guard let first = rest.first, first.isLetter || first == "_" else { continue }
            return String(rest).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func functionName(in line: String) -> String? {
        guard let range = line.range(of: "func ") else { return nil }
        let prefix = line[..<range.lowerBound]
        if prefix.contains("//") { return nil }
        let rest = line[range.upperBound...]
        guard let paren = rest.firstIndex(of: "(") else { return nil }
        let name = rest[..<paren].trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        return name + "()"
    }

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 }
            else if ch == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    private static func markItems(in text: String) -> [OutlineItem] {
        var items: [OutlineItem] = []
        var lineNumber = 0
        text.enumerateLines { line, _ in
            lineNumber += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let level = trimmed.prefix(while: { $0 == "#" }).count
                let title = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                if !title.isEmpty {
                    items.append(OutlineItem(id: "\(lineNumber)-h", title: title, line: lineNumber, kind: .mark, depth: max(0, level - 1)))
                }
            }
        }
        return items
    }

    /// 把 UTF-16 光标位置换成 1 基行号。
    static func lineNumber(in text: String, utf16Offset: Int) -> Int {
        let ns = text as NSString
        let clamped = max(0, min(utf16Offset, ns.length))
        var line = 1
        var i = 0
        while i < clamped {
            if ns.character(at: i) == 10 { line += 1 }
            i += 1
        }
        return line
    }

    /// 取第 line 行（1 基）在全文里的 UTF-16 起始偏移。
    static func offset(in text: String, line: Int) -> Int {
        guard line > 1 else { return 0 }
        let ns = text as NSString
        var current = 1
        var i = 0
        while i < ns.length {
            if ns.character(at: i) == 10 {
                current += 1
                if current == line { return i + 1 }
            }
            i += 1
        }
        return ns.length
    }
}
