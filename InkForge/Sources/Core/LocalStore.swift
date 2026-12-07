import Foundation

struct DraftProject: Identifiable, Equatable {
    let id: String
    let name: String
    let url: URL
    let updatedAt: Date
    let fileCount: Int

    var displayDate: String { DateText.relative(updatedAt) }
}

enum LocalStore {

    static let sampleFolderName = "示例工程 · 墨板"

    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func folder(_ name: String) throws -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    static var ipaFolder: URL {
        (try? folder("IPAs")) ?? documents.appendingPathComponent("IPAs", isDirectory: true)
    }

    static var draftsFolder: URL {
        (try? folder("Drafts")) ?? documents.appendingPathComponent("Drafts", isDirectory: true)
    }

    // MARK: - IPA 本地库

    static func listIPAs() -> [LocalIPA] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: ipaFolder,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.compactMap { url -> LocalIPA? in
            guard url.pathExtension.lowercased() == "ipa" else { return nil }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? 0
            let date = values?.contentModificationDate ?? Date()
            return LocalIPA(id: url.lastPathComponent, url: url, name: url.lastPathComponent,
                            size: size, createdAt: date)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    static func deleteIPA(_ ipa: LocalIPA) throws {
        try FileManager.default.removeItem(at: ipa.url)
    }

    static func clearIPAs() throws {
        for ipa in listIPAs() {
            try? FileManager.default.removeItem(at: ipa.url)
        }
    }

    static func ipaSize() -> Int {
        listIPAs().reduce(0) { $0 + $1.size }
    }

    // MARK: - 本地草稿

    static func listDrafts() -> [DraftProject] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: draftsFolder,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.compactMap { url -> DraftProject? in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let files = (try? FileManager.default.subpathsOfDirectory(atPath: url.path)) ?? []
            return DraftProject(id: url.lastPathComponent, name: url.lastPathComponent, url: url,
                                updatedAt: values?.contentModificationDate ?? Date(),
                                fileCount: files.filter { !$0.hasSuffix("/") }.count)
        }
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    @discardableResult
    static func createDraft(name: String, files: [TemplateFile]) throws -> URL {
        let clean = sanitize(name)
        var target = draftsFolder.appendingPathComponent(clean, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = draftsFolder.appendingPathComponent("\(clean)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for file in files {
            try write(file, in: target)
        }
        return target
    }

    static func write(_ file: TemplateFile, in draft: URL) throws {
        let target = draft.appendingPathComponent(file.path)
        let parent = target.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try file.content.write(to: target, atomically: true, encoding: .utf8)
    }

    static func readFiles(in draft: URL) -> [TemplateFile] {
        guard let enumerator = FileManager.default.enumerator(
            at: draft,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var files: [TemplateFile] = []
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
                  values.isRegularFile == true else { continue }
            let relative = url.path.replacingOccurrences(of: draft.path + "/", with: "")
            if relative.hasPrefix(".git/") { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size < 800_000 else { continue }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            files.append(TemplateFile(path: relative, content: text))
        }
        return files.sorted { $0.path < $1.path }
    }

    static func deleteDraft(_ draft: DraftProject) throws {
        try FileManager.default.removeItem(at: draft.url)
    }

    static func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    /// 导入 .zip 或单个文本文件到本地草稿箱。
    static func importArchive(data: Data, name: String) throws -> [TemplateFile] {
        let baseName = (name as NSString).deletingPathExtension
        if name.lowercased().hasSuffix(".zip") {
            let archive = try ZipArchive(data: data)
            var files: [TemplateFile] = []
            for entry in archive.entries where !entry.isDirectory {
                if entry.name.hasPrefix("__MACOSX/") { continue }
                if entry.uncompressedSize > 900_000 { continue }
                guard let raw = try? archive.data(for: entry),
                      let text = String(data: raw, encoding: .utf8) else { continue }
                let path = commonPrefixStripped(entry.name)
                guard !path.isEmpty, PathTools.isEditable(path) else { continue }
                files.append(TemplateFile(path: path, content: text))
                if files.count >= 200 { break }
            }
            guard !files.isEmpty else { throw ZipError.damaged("压缩包里没有可编辑的文本文件") }
            return files
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ZipError.damaged("不是 UTF-8 文本")
        }
        return [TemplateFile(path: baseName.isEmpty ? "Imported.swift" : name, content: text)]
    }

    private static func commonPrefixStripped(_ path: String) -> String {
        let parts = path.split(separator: "/")
        guard parts.count > 1 else { return path }
        return parts.dropFirst().joined(separator: "/")
    }

    /// 首次启动装入示例工程，未登录也能体验编辑器 / 大纲 / 差异 / 验包。
    static func installSampleIfNeeded() {
        let marker = documents.appendingPathComponent(".inkforge-sample-v1")
        guard !FileManager.default.fileExists(atPath: marker.path) else { return }
        do {
            try createDraft(name: sampleFolderName, files: ProjectTemplate.sampleFiles())
            try "1".write(to: marker, atomically: true, encoding: .utf8)
        } catch {
            // 示例装不进去不影响主流程
        }
    }

    static func sanitize(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ .·"))
        let filtered = String(trimmed.unicodeScalars.filter { allowed.contains($0) })
        let final = filtered.trimmingCharacters(in: .whitespaces)
        return final.isEmpty ? "新的工程" : final
    }
}
