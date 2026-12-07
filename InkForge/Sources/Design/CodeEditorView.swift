import SwiftUI
import UIKit

/// 编辑器桥：SwiftUI 调 UIKit 文本视图的入口（插入片段、跳转大纲、查找、撤销）。
final class CodeEditorController {
    weak var textView: LineTextView?
    var onCursorLineChanged: ((Int) -> Void)?

    func insert(_ text: String) {
        guard let textView = textView else { return }
        let range = textView.selectedRange
        textView.selectedRange = range
        textView.insertText(text)
        textViewDidChange(textView)
    }

    func wrapSelection(with prefix: String, suffix: String) {
        guard let textView = textView else { return }
        let range = textView.selectedRange
        let ns = textView.text as NSString
        let selected = range.length > 0 ? ns.substring(with: range) : ""
        let replacement = prefix + selected + suffix
        textView.selectedRange = range
        textView.insertText(replacement)
        let caret = range.location + (prefix as NSString).length + (selected as NSString).length
        textView.selectedRange = NSRange(location: caret, length: 0)
        textViewDidChange(textView)
    }

    func replaceAll(_ text: String) {
        guard let textView = textView else { return }
        textView.text = text
        textViewDidChange(textView)
    }

    func jump(toLine line: Int) {
        guard let textView = textView else { return }
        let offset = OutlineParser.offset(in: textView.text ?? "", line: line)
        let ns = textView.text as NSString
        let length = min(1, max(0, ns.length - offset))
        textView.selectedRange = NSRange(location: min(offset, ns.length), length: length)
        textView.scrollRangeToVisible(textView.selectedRange)
        textView.becomeFirstResponder()
    }

    func find(_ query: String, forward: Bool = true) -> Bool {
        guard let textView = textView, !query.isEmpty else { return false }
        let text = textView.text as NSString
        let current = textView.selectedRange
        var searchRange = NSRange(location: 0, length: text.length)
        if forward {
            let start = min(text.length, current.location + max(1, current.length))
            searchRange = NSRange(location: start, length: text.length - start)
            if let found = firstMatch(text, query, in: searchRange) {
                select(found, in: textView)
                return true
            }
            searchRange = NSRange(location: 0, length: text.length)
        }
        if let found = firstMatch(text, query, in: searchRange) {
            select(found, in: textView)
            return true
        }
        return false
    }

    func undo() { textView?.undoManager?.undo() }
    func redo() { textView?.undoManager?.redo() }
    func dismissKeyboard() { textView?.resignFirstResponder() }

    func selectedText() -> String {
        guard let textView = textView else { return "" }
        return (textView.text as NSString).substring(with: textView.selectedRange)
    }

    func hasSelection() -> Bool {
        (textView?.selectedRange.length ?? 0) > 0
    }

    private func firstMatch(_ text: NSString, _ query: String, in range: NSRange) -> NSRange? {
        guard range.length >= 0, range.location >= 0, range.location + range.length <= text.length else { return nil }
        let found = text.range(of: query, options: [.caseInsensitive], range: range)
        return found.location == NSNotFound ? nil : found
    }

    private func select(_ range: NSRange, in textView: UITextView) {
        textView.selectedRange = range
        textView.scrollRangeToVisible(range)
        if let line = lineNumber(in: textView.text, offset: range.location) {
            onCursorLineChanged?(line)
        }
    }

    private func lineNumber(in text: String, offset: Int) -> Int? {
        OffsetLineMap.lineNumber(in: text, utf16Offset: offset)
    }

    private func textViewDidChange(_ textView: UITextView) {
        // 程序化修改不会自动触发 delegate，这里手动通知编辑器刷新绑定与高亮
        textView.delegate?.textViewDidChange?(textView)
    }
}

/// 行号映射缓存：每次文本变化重建 lineStarts 数组，绘图时二分查找。
enum OffsetLineMap {
    static func lineStarts(for text: String) -> [Int] {
        let ns = text as NSString
        var starts: [Int] = [0]
        var i = 0
        while i < ns.length {
            if ns.character(at: i) == 10 {
                starts.append(i + 1)
            }
            i += 1
        }
        return starts
    }

    static func lineNumber(in text: String, utf16Offset: Int, starts: [Int]? = nil) -> Int? {
        let map = starts ?? lineStarts(for: text)
        guard !map.isEmpty else { return 1 }
        var low = 0
        var high = map.count - 1
        var answer = 0
        while low <= high {
            let mid = (low + high) / 2
            if map[mid] <= utf16Offset {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer + 1
    }

    static func lineCount(for text: String) -> Int {
        lineStarts(for: text).count
    }
}

// MARK: - 带行号的 UITextView

final class LineTextView: UITextView {

    var gutterWidth: CGFloat = 34
    var gutterBackground: UIColor = .clear
    var gutterText: UIColor = .gray
    var separatorColor: UIColor = .clear
    var showsLineNumbers: Bool = true
    var lineStarts: [Int] = [0]
    var currentLine: Int = 1

    override func draw(_ rect: CGRect) {
        guard showsLineNumbers, let context = UIGraphicsGetCurrentContext() else {
            super.draw(rect)
            return
        }
        let gutterRect = CGRect(x: contentOffset.x, y: contentOffset.y,
                                width: gutterWidth, height: bounds.height)
        context.setFillColor(gutterBackground.cgColor)
        context.fill(gutterRect)
        context.setFillColor(separatorColor.cgColor)
        context.fill(CGRect(x: contentOffset.x + gutterWidth - 0.5, y: contentOffset.y,
                            width: 0.5, height: bounds.height))

        let visibleRect = CGRect(x: contentOffset.x, y: contentOffset.y,
                                 width: bounds.width, height: bounds.height)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: gutterText
        ]
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        var line = OffsetLineMap.lineNumber(in: text, utf16Offset: layoutManager.characterIndexForGlyph(at: glyphRange.location), starts: lineStarts) ?? 1

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { [weak self] fragmentRect, _, _, glyphs, _ in
            guard let self = self else { return }
            let charIndex = self.layoutManager.characterIndexForGlyph(at: glyphs.location)
            let number = OffsetLineMap.lineNumber(in: self.text, utf16Offset: charIndex, starts: self.lineStarts) ?? line
            line = number
            let y = fragmentRect.minY + self.textContainerInset.top
            let drawRect = CGRect(x: self.contentOffset.x + 2, y: y,
                                  width: self.gutterWidth - 8, height: fragmentRect.height)
            let text = "\(number)"
            var attrs = attributes
            if number == self.currentLine {
                attrs[.foregroundColor] = self.gutterText
                attrs[.font] = UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
            }
            (text as NSString).draw(in: drawRect, withAttributes: attrs)
        }
        super.draw(rect)
    }

    func updateGutterWidth() {
        let digits = max(2, String(max(1, lineStarts.count)).count)
        gutterWidth = CGFloat(digits) * 7 + 16
    }
}

// MARK: - SwiftUI 包装

struct CodeEditorView: UIViewRepresentable {

    @Binding var text: String
    @Binding var isLoading: Bool
    let path: String
    let fontSize: CGFloat
    let colorScheme: ColorScheme
    let language: CodeLanguage
    let controller: CodeEditorController
    let showLineNumbers: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> LineTextView {
        let textView = LineTextView(frame: .zero, textContainer: nil)
        textView.delegate = context.coordinator
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.backgroundColor = .clear
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainerInset = UIEdgeInsets(top: 14, left: 46, bottom: 24, right: 14)
        textView.inputAccessoryView = context.coordinator.makeAccessory()
        textView.showsHorizontalScrollIndicator = false
        textView.contentInsetAdjustmentBehavior = .never
        controller.textView = textView
        context.coordinator.applyTheme(textView)
        context.coordinator.updateText(text, in: textView)
        context.coordinator.scheduleHighlight()
        return textView
    }

    func updateUIView(_ textView: LineTextView, context: Context) {
        context.coordinator.parent = self
        controller.textView = textView
        textView.keyboardAppearance = colorScheme == .dark ? .dark : .light
        if textView.text != text {
            context.coordinator.updateText(text, in: textView)
            context.coordinator.scheduleHighlight()
        }
        context.coordinator.applyTheme(textView)
        if context.coordinator.lastLanguage != language || context.coordinator.lastScheme != colorScheme
            || context.coordinator.lastFontSize != fontSize {
            context.coordinator.lastLanguage = language
            context.coordinator.lastScheme = colorScheme
            context.coordinator.lastFontSize = fontSize
            context.coordinator.scheduleHighlight()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditorView
        var lastLanguage: CodeLanguage?
        var lastScheme: ColorScheme?
        var lastFontSize: CGFloat?
        private var highlightWork: DispatchWorkItem?
        private var cursorWork: DispatchWorkItem?

        init(_ parent: CodeEditorView) {
            self.parent = parent
        }

        func applyTheme(_ textView: LineTextView) {
            let dark = parent.colorScheme == .dark
            textView.gutterBackground = dark ? UIColor(Ink.paperDeep) : UIColor(Ink.paperDeep)
            textView.gutterText = dark ? UIColor(Ink.inkFaint) : UIColor(Ink.inkFaint)
            textView.separatorColor = UIColor(Ink.line).withAlphaComponent(0.7)
            textView.showsLineNumbers = parent.showLineNumbers
            textView.textContainerInset = UIEdgeInsets(top: 14, left: textView.gutterWidth + 12, bottom: 24, right: 14)
            textView.typingAttributes = baseAttributes()
        }

        func baseAttributes() -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 2
            return [
                .font: UIFont.monospacedSystemFont(ofSize: parent.fontSize, weight: .regular),
                .foregroundColor: UIColor(Ink.ink),
                .paragraphStyle: paragraph
            ]
        }

        func updateText(_ text: String, in textView: LineTextView) {
            textView.text = text
            textView.lineStarts = OffsetLineMap.lineStarts(for: text)
            textView.updateGutterWidth()
            textView.textContainerInset = UIEdgeInsets(top: 14, left: textView.gutterWidth + 12, bottom: 24, right: 14)
        }

        func scheduleHighlight() {
            highlightWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.applyHighlight() }
            highlightWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        func applyHighlight() {
            guard let textView = parent.controller.textView else { return }
            let text = textView.text ?? ""
            let selected = textView.selectedRange
            let storage = textView.textStorage
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
            storage.beginEditing()
            storage.setAttributes(baseAttributes(), range: fullRange)
            if fullRange.length > 0 {
                let tokens = CodeHighlighter.tokens(in: text, language: parent.language)
                let dark = parent.colorScheme == .dark
                for token in tokens {
                    guard token.range.location + token.range.length <= fullRange.length else { continue }
                    storage.addAttribute(.foregroundColor, value: color(for: token.kind, dark: dark), range: token.range)
                }
            }
            storage.endEditing()
            textView.selectedRange = selected
            textView.typingAttributes = baseAttributes()
            textView.lineStarts = OffsetLineMap.lineStarts(for: text)
            textView.currentLine = OffsetLineMap.lineNumber(in: text, utf16Offset: selected.location, starts: textView.lineStarts) ?? 1
            textView.updateGutterWidth()
            textView.setNeedsDisplay()
        }

        private func color(for kind: TokenKind, dark: Bool) -> UIColor {
            switch kind {
            case .keyword: return UIColor(Ink.codeKeyword)
            case .type: return UIColor(Ink.codeType)
            case .string: return UIColor(Ink.codeString)
            case .number: return UIColor(Ink.codeNumber)
            case .comment: return UIColor(Ink.codeComment)
            case .attribute: return UIColor(Ink.codeAttribute)
            case .key: return UIColor(Ink.codeKey)
            case .function: return UIColor(Ink.jade)
            case .punctuation: return UIColor(Ink.ink)
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            if let lineView = textView as? LineTextView {
                lineView.lineStarts = OffsetLineMap.lineStarts(for: textView.text)
                lineView.currentLine = OffsetLineMap.lineNumber(in: textView.text, utf16Offset: textView.selectedRange.location, starts: lineView.lineStarts) ?? 1
                lineView.updateGutterWidth()
                lineView.setNeedsDisplay()
            }
            scheduleHighlight()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let lineView = textView as? LineTextView else { return }
            let line = OffsetLineMap.lineNumber(in: textView.text, utf16Offset: textView.selectedRange.location, starts: lineView.lineStarts) ?? 1
            if lineView.currentLine != line {
                lineView.currentLine = line
                lineView.setNeedsDisplay()
            }
            cursorWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.parent.controller.onCursorLineChanged?(line)
            }
            cursorWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\t" {
                parent.controller.insert("    ")
                return false
            }
            if text == "\n" {
                // 自动缩进：沿用当前行前导空白
                let ns = textView.text as NSString
                let lineRange = ns.lineRange(for: NSRange(location: max(0, range.location - 1), length: 0))
                let line = ns.substring(with: lineRange)
                let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                guard !indent.isEmpty else { return true }
                let inserted = "\n" + indent
                textView.textStorage.replaceCharacters(in: range, with: inserted)
                textView.selectedRange = NSRange(location: range.location + (inserted as NSString).length, length: 0)
                textView.delegate?.textViewDidChange?(textView)
                return false
            }
            return true
        }

        // MARK: 键盘快捷符号栏

        func makeAccessory() -> UIView {
            let height: CGFloat = 46
            let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: height))
            container.backgroundColor = UIColor(Ink.paperDeep)
            container.autoresizingMask = [.flexibleWidth]

            let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 320, height: height))
            scroll.showsHorizontalScrollIndicator = false
            scroll.alwaysBounceHorizontal = true
            scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(scroll)

            let stack = UIStackView()
            stack.axis = .horizontal
            stack.spacing = 6
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 8),
                stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -8),
                stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 6),
                stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -6),
                stack.heightAnchor.constraint(equalTo: scroll.heightAnchor, constant: -12)
            ])

            let items: [(String, String)] = [
                ("⇥", "    "),
                ("{", "{"), ("}", "}"),
                ("(", "("), (")", ")"),
                ("[", "["), ("]", "]"),
                ("<", "<"), (">", ">"),
                (":", ": "), ("→", " -> "),
                (".", "."), ("\"", "\""),
                ("//", "// "),
                ("#", "#")
            ]
            for (title, value) in items {
                let button = makeButton(title: title)
                button.addAction(UIAction { [weak self] _ in
                    self?.parent.controller.insert(value)
                }, for: .touchUpInside)
                stack.addArrangedSubview(button)
            }
            let undo = makeButton(title: "↶")
            undo.addAction(UIAction { [weak self] _ in self?.parent.controller.undo() }, for: .touchUpInside)
            stack.addArrangedSubview(undo)
            let redo = makeButton(title: "↷")
            redo.addAction(UIAction { [weak self] _ in self?.parent.controller.redo() }, for: .touchUpInside)
            stack.addArrangedSubview(redo)
            let close = makeButton(title: "⌄")
            close.addAction(UIAction { [weak self] _ in self?.parent.controller.dismissKeyboard() }, for: .touchUpInside)
            stack.addArrangedSubview(close)
            return container
        }

        private func makeButton(title: String) -> UIButton {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .medium)
            button.setTitleColor(UIColor(Ink.ink), for: .normal)
            button.backgroundColor = UIColor(Ink.card)
            button.layer.cornerRadius = 8
            button.layer.borderWidth = 0.7
            button.layer.borderColor = UIColor(Ink.line).cgColor
            button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 9, bottom: 6, right: 9)
            button.heightAnchor.constraint(equalToConstant: 32).isActive = true
            return button
        }
    }
}
