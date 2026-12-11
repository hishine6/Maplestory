import SwiftUI
import AppKit

// ============================================================
//  MarkdownNoteEditor — Notion 느낌의 '기본' md 메모 편집기.
//  지원(딱 기본만):
//   - Tab: 2칸 들여쓰기 / Shift-Tab: 내어쓰기
//   - Enter: '- ' '* ' 글머리 / '1. ' 번호를 다음 줄에 이어짓기
//   - 빈 글머리에서 Enter: 목록 빠져나오기(마커 제거)
//   - 마커 없이 들여쓴 줄: Enter 시 들여쓰기 유지
//  (SwiftUI TextEditor는 Tab/Enter 키를 못 가로채서 NSTextView로 구현)
// ============================================================
struct MarkdownNoteEditor: NSViewRepresentable {
    @Binding var text: String

    // 로드/삽입 텍스트에 항상 적용할 글자 속성 (다크모드에서 안 보이는 문제 방지: labelColor)
    static var attributes: [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = NSTextView()
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.font = .systemFont(ofSize: 13)
        tv.textColor = .labelColor
        tv.insertionPointColor = .labelColor
        tv.drawsBackground = false
        tv.isEditable = true
        tv.isSelectable = true
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = NSSize(width: 4, height: 6)

        // 세로 스크롤 + 가로 줄바꿈 설정
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        tv.typingAttributes = Self.attributes
        tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes))

        let scroll = NSScrollView()
        scroll.documentView = tv
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        // 항상 현재 렌더의 바인딩으로 갱신 — 날짜(anchor)가 바뀌었을 때 '옛 날짜'에 쓰는 것 방지.
        context.coordinator.parent = self
        guard let tv = nsView.documentView as? NSTextView else { return }
        // 외부(다른 날짜/주 선택 등)로 값이 바뀐 경우에만 반영 → 편집 중 루프/커서 튐 방지.
        if tv.string != text {
            let sel = tv.selectedRange()
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes))
            tv.undoManager?.removeAllActions()   // 옛 텍스트 기준 undo가 이 텍스트에 적용돼 크래시하는 것 방지
            let loc = min(sel.location, (text as NSString).length)
            tv.setSelectedRange(NSRange(location: loc, length: 0))
        }
    }

    // ── Coordinator: 델리게이트 + 키 처리 ──────────────────────
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownNoteEditor
        init(_ p: MarkdownNoteEditor) { parent = p }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
        }

        func textView(_ textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            switch sel {
            case #selector(NSResponder.insertTab(_:)):      return indent(textView, by: "  ")
            case #selector(NSResponder.insertBacktab(_:)):  return dedent(textView)
            case #selector(NSResponder.insertNewline(_:)):  return continueList(textView)
            default:                                        return false
            }
        }

        // 줄 맨 앞에 pad 삽입(들여쓰기)
        private func indent(_ tv: NSTextView, by pad: String) -> Bool {
            let sel = tv.selectedRange()
            let ns = tv.string as NSString
            let lineStart = ns.lineRange(for: NSRange(location: sel.location, length: 0)).location
            let range = NSRange(location: lineStart, length: 0)
            if tv.shouldChangeText(in: range, replacementString: pad) {
                tv.textStorage?.replaceCharacters(in: range, with: pad)
                tv.didChangeText()
                tv.setSelectedRange(NSRange(location: sel.location + (pad as NSString).length, length: 0))
            }
            return true
        }

        // 줄 맨 앞 공백 최대 2칸 제거(내어쓰기)
        private func dedent(_ tv: NSTextView) -> Bool {
            let sel = tv.selectedRange()
            let ns = tv.string as NSString
            let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
            let lineStr = ns.substring(with: lineRange)
            var remove = 0
            for ch in lineStr {
                if ch == " " && remove < 2 { remove += 1 }
                else if ch == "\t" && remove == 0 { remove = 1; break }   // 탭 들여쓰기도 내어쓰기
                else { break }
            }
            if remove == 0 { return true }
            let range = NSRange(location: lineRange.location, length: remove)
            if tv.shouldChangeText(in: range, replacementString: "") {
                tv.textStorage?.replaceCharacters(in: range, with: "")
                tv.didChangeText()
                tv.setSelectedRange(NSRange(location: max(lineRange.location, sel.location - remove), length: 0))
            }
            return true
        }

        // Enter: 글머리/번호 이어짓기, 빈 글머리면 목록 종료
        private func continueList(_ tv: NSTextView) -> Bool {
            let sel = tv.selectedRange()
            let ns = tv.string as NSString
            let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
            let lineStart = lineRange.location
            let before = ns.substring(with: NSRange(location: lineStart, length: max(0, sel.location - lineStart)))

            if let m = Coordinator.parse(before) {
                // 커서 뒤에 남은 줄 내용(있으면 마커 삭제가 아니라 '분리/이어짓기' 해야 함)
                let after = ns.substring(with: NSRange(location: sel.location, length: NSMaxRange(lineRange) - sel.location))
                let itemEmpty = m.content.trimmingCharacters(in: .whitespaces).isEmpty
                    && after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if itemEmpty {
                    // 빈 글머리 → 이 줄의 '마커까지'를 지워 목록에서 빠져나와요(개행 없음).
                    let range = NSRange(location: lineStart, length: sel.location - lineStart)
                    if tv.shouldChangeText(in: range, replacementString: "") {
                        tv.textStorage?.replaceCharacters(in: range, with: "")
                        tv.didChangeText()
                        tv.setSelectedRange(NSRange(location: lineStart, length: 0))
                    }
                    return true
                }
                let next = (m.number != nil) ? "\(m.number! + 1). " : (m.bullet + " ")
                insertAtCursor(tv, "\n" + m.indent + next)
                return true
            }
            // 마커 없음: 들여쓰기만 있으면 유지, 아니면 기본 개행.
            let lead = String(before.prefix { $0 == " " || $0 == "\t" })
            if lead.isEmpty { return false }
            insertAtCursor(tv, "\n" + lead)
            return true
        }

        private func insertAtCursor(_ tv: NSTextView, _ s: String) {
            let range = tv.selectedRange()
            if tv.shouldChangeText(in: range, replacementString: s) {
                tv.textStorage?.replaceCharacters(in: range, with: s)
                tv.didChangeText()
                tv.setSelectedRange(NSRange(location: range.location + (s as NSString).length, length: 0))
            }
        }

        // ── 줄 파싱: 들여쓰기 + 마커(-,*,N.) + 내용 ──
        private struct Parsed { let indent: String; let bullet: String; let number: Int?; let content: String }
        // \d{1,6} 로 자릿수 제한 → 번호 이어짓기(+1) 오버플로 크래시 방지
        private static let listRE = try! NSRegularExpression(pattern: "^([ \\t]*)([-*]|\\d{1,6}\\.)[ \\t](.*)$")
        private static func parse(_ s: String) -> Parsed? {
            let ns = s as NSString
            guard let mt = listRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let marker = ns.substring(with: mt.range(at: 2))
            return Parsed(indent: ns.substring(with: mt.range(at: 1)),
                          bullet: marker,
                          number: marker.hasSuffix(".") ? Int(marker.dropLast()) : nil,
                          content: ns.substring(with: mt.range(at: 3)))
        }
    }
}
