import Foundation

struct IPABundleInfo: Identifiable, Equatable {
    let id: String
    let path: String
    let bundleIdentifier: String?
    let shortVersion: String?
    let buildVersion: String?
    let executable: String?
    let minimumOS: String?
    let displayName: String?
}

struct IPAInfo: Equatable {
    let fileName: String
    let fileSize: Int
    let sha256: String
    let bundleIdentifier: String?
    let shortVersion: String?
    let buildVersion: String?
    let minimumOS: String?
    let displayName: String?
    let executable: String?
    let architectures: [String]
    let appPath: String
    let appSize: Int
    let extensions: [IPABundleInfo]
    let isSigned: Bool
    let hasCodeSignature: Bool
    let hasProvisioningProfile: Bool
    let entryCount: Int
    let iconPresent: Bool

    var versionText: String {
        let short = shortVersion ?? "—"
        let build = buildVersion ?? "—"
        return "\(short) (\(build))"
    }

    var warnings: [String] {
        var list: [String] = []
        if !architectures.contains("arm64") {
            list.append("没有 arm64 架构，真机可能装不上")
        }
        if let os = minimumOS, let value = Double(os), value > 18.0 {
            list.append("最低系统 \(os)，低于此版本的 iPhone 无法安装")
        }
        if !hasProvisioningProfile {
            list.append("包内没有 embedded.mobileprovision（未签名包属正常，全能签会重新签名）")
        }
        if bundleIdentifier == nil {
            list.append("未读到 CFBundleIdentifier，包结构可能不完整")
        }
        if extensions.contains(where: { $0.buildVersion == nil || $0.buildVersion == "" }) {
            list.append("有扩展缺少版本号，全能签可能拒绝安装")
        }
        return list
    }
}

enum IPAInspectError: LocalizedError {
    case notIPA
    case missingPlist
    case plistUnreadable

    var errorDescription: String? {
        switch self {
        case .notIPA: return "压缩包里没有 Payload/*.app，可能不是 IPA"
        case .missingPlist: return "App 包里找不到 Info.plist"
        case .plistUnreadable: return "Info.plist 无法解析"
        }
    }
}

/// 纯 Swift 的 IPA 验包：拆 ZIP 读 Info.plist、主二进制架构、插件与签名痕迹。
enum IPAInspector {

    static func inspect(url: URL) throws -> IPAInfo {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return try inspect(data: data, fileName: url.lastPathComponent)
    }

    static func inspect(data: Data, fileName: String) throws -> IPAInfo {
        let archive = try ZipArchive(data: data)
        let sha = SHA256.hex(data)

        guard let plistEntry = archive.firstEntry(where: {
            $0.name.hasPrefix("Payload/") && $0.name.hasSuffix(".app/Info.plist")
                && $0.name.components(separatedBy: "/").count == 3
        }) else {
            throw IPAInspectError.missingPlist
        }
        let appPath = String(plistEntry.name.dropLast("/Info.plist".count))
        guard archive.firstEntry(where: { $0.name.hasPrefix("Payload/") && $0.name.contains(".app/") }) != nil else {
            throw IPAInspectError.notIPA
        }

        let plistData = try archive.data(for: plistEntry)
        let parsed = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)
        guard let plist = parsed as? [String: Any] else { throw IPAInspectError.plistUnreadable }

        let bundleID = plist["CFBundleIdentifier"] as? String
        let shortVersion = plist["CFBundleShortVersionString"] as? String
        let buildVersion = plist["CFBundleVersion"] as? String
        let minimumOS = (plist["MinimumOSVersion"] as? String) ?? (plist["LSMinimumSystemVersion"] as? String)
        let displayName = (plist["CFBundleDisplayName"] as? String) ?? (plist["CFBundleName"] as? String)
        let executable = plist["CFBundleExecutable"] as? String

        var architectures: [String] = []
        if let executable = executable,
           let binaryEntry = archive.entry(named: appPath + "/" + executable),
           let binary = try? archive.data(for: binaryEntry) {
            architectures = MachOArchitectures.from(binary)
        }

        var extensions: [IPABundleInfo] = []
        for entry in archive.entries where entry.name.hasPrefix(appPath + "/PlugIns/") && entry.name.hasSuffix(".appex/Info.plist") {
            guard let data = try? archive.data(for: entry),
                  let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let dict = value as? [String: Any] else { continue }
            let path = String(entry.name.dropLast("/Info.plist".count))
            extensions.append(IPABundleInfo(
                id: path,
                path: path,
                bundleIdentifier: dict["CFBundleIdentifier"] as? String,
                shortVersion: dict["CFBundleShortVersionString"] as? String,
                buildVersion: dict["CFBundleVersion"] as? String,
                executable: dict["CFBundleExecutable"] as? String,
                minimumOS: dict["MinimumOSVersion"] as? String,
                displayName: (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String)
            ))
        }

        var appSize = 0
        for entry in archive.entries where entry.name.hasPrefix(appPath + "/") {
            appSize += entry.uncompressedSize
        }
        let hasProvision = archive.entry(named: appPath + "/embedded.mobileprovision") != nil
        let hasSignature = archive.entries.contains { $0.name.hasPrefix(appPath + "/_CodeSignature/") }
        let iconPresent = archive.entries.contains {
            $0.name.hasPrefix(appPath + "/") && ($0.name.contains("AppIcon") || $0.name.contains("Assets.car"))
        }

        return IPAInfo(
            fileName: fileName,
            fileSize: data.count,
            sha256: sha,
            bundleIdentifier: bundleID,
            shortVersion: shortVersion,
            buildVersion: buildVersion,
            minimumOS: minimumOS,
            displayName: displayName,
            executable: executable,
            architectures: architectures,
            appPath: appPath,
            appSize: appSize,
            extensions: extensions,
            isSigned: hasSignature || hasProvision,
            hasCodeSignature: hasSignature,
            hasProvisioningProfile: hasProvision,
            entryCount: archive.entries.count,
            iconPresent: iconPresent
        )
    }

    /// 只挑出压缩包里的 IPA 文件（下载的 Artifact 是 zip，里面套着 ipa）。
    static func extractIPA(from data: Data, workDirectory: URL) throws -> URL? {
        let archive = try ZipArchive(data: data)
        guard let entry = archive.firstEntry(where: { $0.name.lowercased().hasSuffix(".ipa") }) else {
            return nil
        }
        let name = PathTools.fileName(of: entry.name)
        let target = workDirectory.appendingPathComponent(name)
        let content = try archive.data(for: entry)
        try content.write(to: target, options: .atomic)
        return target
    }

    static func entriesSummary(_ data: Data, limit: Int = 40) -> [String] {
        guard let archive = try? ZipArchive(data: data) else { return [] }
        return archive.entries.prefix(limit).map { "\($0.name)  (\(ByteFormatter.text($0.uncompressedSize)))" }
    }
}

enum MachOArchitectures {

    static func from(_ data: Data) -> [String] {
        guard data.count > 8, let magic = data.first else { return [] }
        let bytes = [UInt8](data.prefix(4096))
        func u32(_ offset: Int, little: Bool) -> UInt32 {
            guard offset + 4 <= bytes.count else { return 0 }
            if little {
                return UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
                    | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
            } else {
                return (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16)
                    | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
            }
        }

        var result: [String] = []
        let magicBE = u32(0, little: false)
        if magicBE == 0xCAFEBABE || magicBE == 0xCAFEBABF {
            let count = Int(u32(4, little: false))
            let is64 = magicBE == 0xCAFEBABF
            let entrySize = is64 ? 32 : 20
            for index in 0..<min(count, 12) {
                let base = 8 + index * entrySize
                let cpu = u32(base, little: false)
                if let name = name(for: cpu) { result.append(name) }
            }
            return result
        }

        let magicLE = u32(0, little: true)
        if magicLE == 0xFEEDFACF || magicLE == 0xFEEDFACE {
            let cpu = u32(4, little: true)
            if let name = name(for: cpu) { result.append(name) }
        }
        _ = magic
        return result
    }

    static func name(for cpu: UInt32) -> String? {
        switch cpu {
        case 0x0100000C: return "arm64"
        case 0x01000007: return "x86_64"
        case 0x0000000C: return "arm"
        case 0x00000007: return "i386"
        default: return String(format: "cpu-%08x", cpu)
        }
    }
}
