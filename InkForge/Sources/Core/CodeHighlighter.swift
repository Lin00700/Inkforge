import Foundation

enum CodeLanguage: String {
    case swift
    case yaml
    case json
    case markdown
    case shell
    case xml
    case generic
    case plain

    static func from(path: String) -> CodeLanguage {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return .swift
        case "yml", "yaml": return .yaml
        case "json", "jsonc", "lock": return .json
        case "md", "markdown", "txt": return .markdown
        case "sh", "bash", "zsh", "env": return .shell
        case "xml", "plist", "entitlements", "storyboard", "xib", "svg": return .xml
        case "pbxproj", "m", "mm", "h", "c", "cpp", "kt", "java", "js", "ts", "py", "rb", "go", "rs", "dart": return .generic
        default: return .plain
        }
    }
}

enum TokenKind {
    case keyword
    case type
    case string
    case number
    case comment
    case attribute
    case punctuation
    case key
    case function
}

struct CodeToken: Equatable {
    let range: NSRange
    let kind: TokenKind
}

/// 轻量词法着色器：按 UTF-16 偏移返回词元，交给 UITextView 上色。
/// 不做完整语法分析，只要快、稳、不越界；单文件最长着色 4 万个词元。
enum CodeHighlighter {

    static let swiftKeywords: Set<String> = [
        "import", "func", "let", "var", "if", "else", "guard", "return", "for", "while", "repeat",
        "switch", "case", "default", "break", "continue", "struct", "class", "enum", "protocol",
        "extension", "init", "deinit", "self", "Self", "super", "static", "final", "public", "private",
        "fileprivate", "internal", "open", "mutating", "nonmutating", "override", "required", "convenience",
        "lazy", "weak", "unowned", "inout", "throws", "rethrows", "try", "catch", "do", "defer", "where",
        "as", "is", "nil", "true", "false", "async", "await", "actor", "some", "any", "subscript",
        "associatedtype", "typealias", "operator", "willSet", "didSet", "get", "set", "in", "throw",
        "indirect", "nonisolated", "convenience", "optional", "required"
    ]

    static let yamlKeywords: Set<String> = [
        "true", "false", "null", "yes", "no", "on", "off"
    ]

    static func tokens(in text: String, language: CodeLanguage) -> [CodeToken] {
        guard !text.isEmpty else { return [] }
        if language == .plain { return [] }
        let ns = text as NSString
        let length = ns.length
        guard length < 400_000 else { return [] }

        var result: [CodeToken] = []
        result.reserveCapacity(min(length / 6, 8000))
        var i = 0
        var lineStart = 0
        var previousSignificant: Character = " "
        var blockCommentDepth = 0

        func add(_ start: Int, _ end: Int, _ kind: TokenKind) {
            guard end > start, result.count < 40_000 else { return }
            result.append(CodeToken(range: NSRange(location: start, length: end - start), kind: kind))
        }

        func isIdentifierStart(_ scalar: unichar) -> Bool {
            (scalar >= 65 && scalar <= 90) || (scalar >= 97 && scalar <= 122) || scalar == 95 || scalar > 127
        }
        func isIdentifierBody(_ scalar: unichar) -> Bool {
            isIdentifierStart(scalar) || (scalar >= 48 && scalar <= 57)
        }
        func isDigit(_ scalar: unichar) -> Bool {
            scalar >= 48 && scalar <= 57
        }

        while i < length {
            let scalar = ns.character(at: i)
            let char = Character(UnicodeScalar(scalar) ?? " ")

            if blockCommentDepth > 0 {
                let end = findBlockCommentEnd(ns, from: i)
                add(i, end, .comment)
                if end >= length {
                    i = length
                } else {
                    i = end
                    blockCommentDepth = 0
                }
                continue
            }

            if char == "\n" {
                i += 1
                lineStart = i
                previousSignificant = " "
                continue
            }

            // 注释
            if language == .swift || language == .generic {
                if scalar == 47, i + 1 < length, ns.character(at: i + 1) == 47 {
                    var end = i
                    while end < length && ns.character(at: end) != 10 { end += 1 }
                    add(i, end, .comment)
                    i = end
                    continue
                }
                if scalar == 47, i + 1 < length, ns.character(at: i + 1) == 42 {
                    let end = findBlockCommentEnd(ns, from: i + 2)
                    add(i, end, .comment)
                    i = end
                    continue
                }
            }
            if language == .yaml || language == .shell {
                if scalar == 35 {
                    var end = i
                    let onlySpacesBefore = onlyWhitespace(ns, from: lineStart, to: i)
                    if onlySpacesBefore || previousSignificant == " " {
                        while end < length && ns.character(at: end) != 10 { end += 1 }
                        add(i, end, .comment)
                        i = end
                        continue
                    }
                }
            }
            if language == .xml, scalar == 60, i + 3 < length {
                // <!-- -->
                if ns.character(at: i + 1) == 33, ns.character(at: i + 2) == 45, ns.character(at: i + 3) == 45 {
                    var end = i + 4
                    while end + 2 < length {
                        if ns.character(at: end) == 45, ns.character(at: end + 1) == 45, ns.character(at: end + 2) == 62 {
                            end += 3
                            break
                        }
                        end += 1
                    }
                    add(i, min(end, length), .comment)
                    i = min(end, length)
                    continue
                }
            }

            // 字符串
            if scalar == 34 || scalar == 39 {
                let isTriple = scalar == 34 && i + 2 < length && ns.character(at: i + 1) == 34 && ns.character(at: i + 2) == 34
                var end = i + (isTriple ? 3 : 1)
                if isTriple {
                    while end + 2 < length {
                        if ns.character(at: end) == 34, ns.character(at: end + 1) == 34, ns.character(at: end + 2) == 34 {
                            end += 3
                            break
                        }
                        if ns.character(at: end) == 92 { end += 2 } else { end += 1 }
                    }
                } else {
                    while end < length {
                        let c = ns.character(at: end)
                        if c == 10 { break }
                        if c == 92 { end += 2; continue }
                        if c == scalar { end += 1; break }
                        end += 1
                    }
                }
                end = min(end, length)
                // YAML / JSON 的键：字符串后面紧跟冒号
                var lookahead = end
                while lookahead < length && (ns.character(at: lookahead) == 32 || ns.character(at: lookahead) == 9) { lookahead += 1 }
                let isKey = (language == .json || language == .yaml) && lookahead < length && ns.character(at: lookahead) == 58
                add(i, end, isKey ? .key : .string)
                i = end
                previousSignificant = "s"
                continue
            }

            if char == "@" && language == .swift {
                var end = i + 1
                while end < length && isIdentifierBody(ns.character(at: end)) { end += 1 }
                add(i, end, .attribute)
                i = end
                previousSignificant = "a"
                continue
            }

            if isDigit(scalar) {
                var end = i
                while end < length {
                    let c = ns.character(at: end)
                    if isDigit(c) || c == 46 || c == 120 || c == 88 || c == 95 ||
                        (c >= 65 && c <= 70) || (c >= 97 && c <= 102) {
                        end += 1
                    } else {
                        break
                    }
                }
                add(i, end, .number)
                i = end
                previousSignificant = "0"
                continue
            }

            if isIdentifierStart(scalar) {
                var end = i
                while end < length && isIdentifierBody(ns.character(at: end)) { end += 1 }
                let word = ns.substring(with: NSRange(location: i, length: end - i))
                var kind: TokenKind = .type
                var lookahead = end
                while lookahead < length && (ns.character(at: lookahead) == 32 || ns.character(at: lookahead) == 9) { lookahead += 1 }
                let nextIsParen = lookahead < length && ns.character(at: lookahead) == 40

                switch language {
                case .swift:
                    if swiftKeywords.contains(word) {
                        kind = .keyword
                    } else if nextIsParen {
                        kind = .function
                    } else if let first = word.unicodeScalars.first, first.value >= 65, first.value <= 90 {
                        kind = .type
                    } else {
                        kind = .punctuation
                    }
                case .yaml:
                    if yamlKeywords.contains(word.lowercased()) {
                        kind = .keyword
                    } else if end < length && ns.character(at: end) == 58 {
                        kind = .key
                    } else {
                        kind = .string
                    }
                case .json:
                    if ["true", "false", "null"].contains(word) {
                        kind = .keyword
                    } else {
                        kind = .punctuation
                    }
                case .markdown:
                    kind = .punctuation
                case .shell:
                    if ["if", "then", "else", "fi", "for", "do", "done", "while", "case", "esac", "function", "echo", "exit", "set", "export", "local", "return"].contains(word) {
                        kind = .keyword
                    } else {
                        kind = .punctuation
                    }
                case .xml:
                    kind = .punctuation
                case .generic, .plain:
                    if swiftKeywords.contains(word) {
                        kind = .keyword
                    } else if nextIsParen {
                        kind = .function
                    } else if let first = word.unicodeScalars.first, first.value >= 65, first.value <= 90 {
                        kind = .type
                    } else {
                        kind = .punctuation
                    }
                }
                if kind != .punctuation {
                    add(i, end, kind)
                }
                i = end
                previousSignificant = "w"
                continue
            }

            if char == "#" && language == .swift {
                // #available / #selector / #Preview 等
                var end = i + 1
                while end < length && isIdentifierBody(ns.character(at: end)) { end += 1 }
                if end > i + 1 {
                    add(i, end, .attribute)
                    i = end
                    continue
                }
            }

            previousSignificant = char
            i += 1
        }

        _ = blockCommentDepth
        return result
    }

    private static func findBlockCommentEnd(_ ns: NSString, from start: Int) -> Int {
        var i = start
        let length = ns.length
        while i + 1 < length {
            if ns.character(at: i) == 42, ns.character(at: i + 1) == 47 {
                return i + 2
            }
            i += 1
        }
        return length
    }

    private static func onlyWhitespace(_ ns: NSString, from start: Int, to end: Int) -> Bool {
        guard start <= end && end <= ns.length else { return false }
        var i = start
        while i < end {
            let c = ns.character(at: i)
            if c != 32 && c != 9 { return false }
            i += 1
        }
        return true
    }
}
