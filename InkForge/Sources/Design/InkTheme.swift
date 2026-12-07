import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 水墨调色板：宣纸、宿墨、朱砂、青瓷、竹青。
enum Ink {

    static func dynamic(_ light: UInt, _ dark: UInt) -> Color {
        Color(UIColor { trait in
            UIColor(hex: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }

    static let paper = dynamic(0xF6F1E4, 0x14120F)
    static let paperDeep = dynamic(0xEDE4D2, 0x1C1915)
    static let card = dynamic(0xFFFDF7, 0x211D18)
    static let eventCard = dynamic(0xFAF6EC, 0x26211B)
    static let ink = dynamic(0x1A1815, 0xEDE6D6)
    static let inkSoft = dynamic(0x4A443B, 0xB9AE9B)
    static let inkFaint = dynamic(0x8C8473, 0x7D7466)
    static let line = dynamic(0xD8CDB6, 0x3A342B)
    static let seal = dynamic(0xB03A2E, 0xD0604F)
    static let sealSoft = dynamic(0xC96A5C, 0xB5503F)
    static let jade = dynamic(0x3E6B5A, 0x6FA88F)
    static let bamboo = dynamic(0x5C6B3E, 0x9DAE6E)
    static let gold = dynamic(0xA07B2C, 0xD3AE5C)
    static let fog = dynamic(0xE4DAC6, 0x2C261E)

    // 代码配色
    static let codeKeyword = dynamic(0xA33B2B, 0xE08A70)
    static let codeType = dynamic(0x2F5D62, 0x77B7BC)
    static let codeString = dynamic(0x5C6B2E, 0xA9C46A)
    static let codeNumber = dynamic(0x8A5A1C, 0xD9A35B)
    static let codeComment = dynamic(0x8C8473, 0x7A7465)
    static let codeAttribute = dynamic(0x6B4A86, 0xB79AD6)
    static let codeKey = dynamic(0x3D5A80, 0x8FB4DE)

    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

extension UIColor {
    convenience init(hex: UInt) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - 背景

struct PaperBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Ink.paper
            LinearGradient(
                colors: [Ink.paperDeep.opacity(0.55), Ink.paper.opacity(0.1), Ink.paperDeep.opacity(0.4)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Ink.ink.opacity(scheme == .dark ? 0.05 : 0.035))
                .frame(width: 340, height: 340)
                .blur(radius: 70)
                .offset(x: -120, y: -220)
            Circle()
                .fill(Ink.seal.opacity(scheme == .dark ? 0.055 : 0.04))
                .frame(width: 300, height: 300)
                .blur(radius: 80)
                .offset(x: 150, y: 280)
        }
        .ignoresSafeArea()
    }
}

/// 宣纸卡片：细边框 + 极轻投影。
struct InkCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 18
    var content: () -> Content

    init(padding: CGFloat = 16, cornerRadius: CGFloat = 18, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Ink.card.opacity(0.92))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Ink.line.opacity(0.75), lineWidth: 0.8)
                    )
                    .shadow(color: Ink.ink.opacity(0.05), radius: 10, x: 0, y: 4)
            )
    }
}

struct InkDivider: View {
    var body: some View {
        Rectangle()
            .fill(Ink.line.opacity(0.6))
            .frame(height: 0.6)
    }
}

// MARK: - 按钮

struct SealButtonStyle: ButtonStyle {
    var filled: Bool = true
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Ink.sans(compact ? 13 : 15, .medium))
            .foregroundColor(filled ? Color.white : Ink.seal)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 7 : 11)
            .background(
                Capsule()
                    .fill(filled ? Ink.seal.opacity(configuration.isPressed ? 0.75 : 1) : Ink.seal.opacity(0.06))
            )
            .overlay(
                Capsule().stroke(filled ? Color.clear : Ink.seal.opacity(0.45), lineWidth: 1)
            )
    }
}

struct InkButtonStyle: ButtonStyle {
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Ink.sans(compact ? 13 : 15, .medium))
            .foregroundColor(Ink.ink)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 7 : 10)
            .background(
                Capsule()
                    .fill(Ink.fog.opacity(configuration.isPressed ? 0.9 : 0.6))
            )
            .overlay(Capsule().stroke(Ink.line.opacity(0.8), lineWidth: 0.8))
    }
}

struct InkPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

// MARK: - 小部件

struct StatusPill: View {
    let text: String
    let color: Color
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(Ink.sans(11, .medium))
            .foregroundColor(filled ? .white : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(filled ? color : color.opacity(0.12))
            )
            .overlay(Capsule().stroke(color.opacity(filled ? 0 : 0.35), lineWidth: 0.8))
    }
}

struct InkSectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(Ink.seal)
                    .frame(width: 3, height: 14)
                    .cornerRadius(1.5)
                Text(title)
                    .font(Ink.serif(16, .semibold))
                    .foregroundColor(Ink.ink)
            }
            if let subtitle = subtitle {
                Text(subtitle)
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkFaint)
                    .padding(.leading, 9)
            }
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Ink.inkFaint.opacity(0.8))
            Text(title)
                .font(Ink.serif(16, .medium))
                .foregroundColor(Ink.inkSoft)
            if let message = message {
                Text(message)
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkFaint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
                    .buttonStyle(SealButtonStyle(compact: true))
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

struct BusyBanner: View {
    let text: String
    var progress: Double? = nil

    var body: some View {
        InkCard(padding: 12, cornerRadius: 14) {
            HStack(spacing: 10) {
                ProgressView()
                    .scaleEffect(0.8)
                Text(text)
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkSoft)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let progress = progress {
                    Text("\(Int(progress * 100))%")
                        .font(Ink.mono(11))
                        .foregroundColor(Ink.inkFaint)
                }
            }
        }
    }
}

/// 简易提示条：自动消失。
struct ToastView: View {
    let text: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                .font(.system(size: 13))
                .foregroundColor(isError ? Ink.seal : Ink.jade)
            Text(text)
                .font(Ink.sans(13))
                .foregroundColor(Ink.ink)
                .lineLimit(4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Ink.card)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isError ? Ink.seal.opacity(0.4) : Ink.line, lineWidth: 0.8)
                )
        )
        .shadow(color: Ink.ink.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 16)
    }
}

// MARK: - 系统桥接

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct DocumentPicker: UIViewControllerRepresentable {
    var allowsMultiple: Bool = false
    var asCopy: Bool = true
    var contentTypes: [UTType] = [.plainText, .sourceCode, .zip, .item]
    var onPick: ([URL]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
        picker.allowsMultipleSelection = allowsMultiple
        picker.delegate = context.coordinator
        picker.shouldShowFileExtensions = true
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}

extension InkAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .paper: return .light
        case .night: return .dark
        }
    }
}
