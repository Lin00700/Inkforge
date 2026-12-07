import Foundation

/// 仓库标识：owner + repo。
struct RepoRef: Hashable, Codable, Identifiable {
    let owner: String
    let name: String

    var id: String { "\(owner)/\(name)" }
    var fullName: String { "\(owner)/\(name)" }
}

/// 从各种写法里认出 owner/repo：
/// - `owner/repo`
/// - `https://github.com/owner/repo`
/// - `https://github.com/owner/repo.git`
/// - `git@github.com:owner/repo.git`
/// - `https://github.com/owner/repo/blob/main/Sources/App.swift`
enum RepoParser {

    static func repo(from input: String) -> RepoRef? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.hasPrefix("git@") {
            // git@github.com:owner/repo.git
            if let colon = text.range(of: ":") {
                text = String(text[colon.upperBound...])
            }
        } else if let range = text.range(of: "github.com/") {
            text = String(text[range.upperBound...])
        } else if text.hasPrefix("http") {
            guard let url = URL(string: text) else { return nil }
            let parts = url.path.split(separator: "/").map(String.init)
            guard parts.count >= 2 else { return nil }
            return cleaned(owner: parts[0], name: parts[1])
        }

        let parts = text.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        return cleaned(owner: parts[0], name: parts[1])
    }

    /// 从 GitHub 网页链接里取 path 与分支。
    static func fileLocation(from urlString: String) -> (repo: RepoRef, branch: String?, path: String?)? {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        guard let repo = cleaned(owner: parts[0], name: parts[1]) else { return nil }
        guard parts.count >= 4 else { return (repo, nil, nil) }
        let marker = parts[2]
        guard marker == "blob" || marker == "tree" || marker == "raw" else { return (repo, nil, nil) }
        let branch = parts[3]
        let path = parts.count > 4 ? parts[4...].joined(separator: "/") : nil
        return (repo, branch, path)
    }

    private static func cleaned(owner: String, name: String) -> RepoRef? {
        var repoName = name
        if repoName.hasSuffix(".git") {
            repoName = String(repoName.dropLast(4))
        }
        guard !owner.isEmpty, !repoName.isEmpty else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard owner.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              repoName.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return RepoRef(owner: owner, name: repoName)
    }
}

/// 路径工具：目录树的父路径、规范化和分支干净化。
enum PathTools {

    static func parent(of path: String) -> String {
        let parts = path.split(separator: "/")
        guard parts.count > 1 else { return "" }
        return parts.dropLast().joined(separator: "/")
    }

    static func fileName(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    static func normalize(_ path: String) -> String {
        var parts: [String] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(String(part))
        }
        return parts.joined(separator: "/")
    }

    static func join(_ base: String, _ name: String) -> String {
        if base.isEmpty { return name }
        return base + "/" + name
    }

    static func safeBranch(_ branch: String) -> String {
        let cleaned = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "main" : cleaned
    }

    /// 从 xxd 风格或普通字符串里判断可编辑的文本文件。
    static func isEditable(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        let editable: Set<String> = [
            "swift", "m", "mm", "h", "c", "cpp", "cc", "plist", "yml", "yaml", "json", "md", "txt",
            "sh", "rb", "py", "js", "ts", "tsx", "jsx", "html", "css", "scss", "xml", "entitlements",
            "gradle", "properties", "toml", "ini", "conf", "cfg", "gitignore", "lock", "pbxproj",
            "storyboard", "xib", "kt", "kts", "java", "rs", "go", "dart", "sql", "env", "mk"
        ]
        if editable.contains(ext) { return true }
        let name = fileName(of: path)
        return name == ".gitignore" || name == "Dockerfile" || name == "Podfile" || name == "LICENSE"
    }
}
