import AppKit
import SwiftUI

// MARK: - 폰트 크기 설정

enum MemoFont {
    static let sizeKey = "memoFontSize"
    static let defaultSize: Double = 13
    static let minSize: Double = 10
    static let maxSize: Double = 28

    static func clamp(_ v: Double) -> Double { min(max(v, minSize), maxSize) }
}

// MARK: - MemoTextView
//
// SwiftUI TextEditor 대체. TextEditor는 바인딩이 갱신될 때마다(=매 키 입력마다 부모가 다시 그려질 때)
// NSTextView에 문자열을 다시 밀어넣어 한글 조합(marked text)이 끊기며 자모가 깨지고,
// 높이가 바뀌는 중 레이아웃이 어긋나 글자가 겹쳐 보이는 문제가 있었다.
// 여기서는 조합 중엔 절대 문자열을 덮어쓰지 않고, 높이는 별도 측정용 TextKit 스택으로 계산한다.

struct MemoTextView: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat
    /// true면 고정 높이(카드 높이 수동 지정) + 내부 스크롤. false면 내용에 맞춰 늘어남.
    var isScrollable: Bool
    /// true가 되면 한 번 포커스를 가져간다(새 메모 생성 시).
    var focusRequested: Bool
    var onFocusHandled: () -> Void

    static let inset = NSSize(width: 2, height: 4)
    static let minHeight: CGFloat = 40

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> MemoScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let tv = MemoNSTextView(frame: .zero, textContainer: container)
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.textColor = .labelColor
        tv.textContainerInset = Self.inset
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.font = .systemFont(ofSize: fontSize)
        tv.string = text

        let scroll = MemoScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.documentView = tv
        apply(scrollable: isScrollable, to: scroll)

        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ scroll: MemoScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }

        // 조합 중(한글 입력 중)엔 절대 덮어쓰지 않는다 → 자모 분리 방지.
        if !tv.hasMarkedText(), tv.string != text {
            let selected = tv.selectedRanges
            tv.string = text
            tv.selectedRanges = selected
        }

        if tv.font?.pointSize != fontSize {
            tv.font = .systemFont(ofSize: fontSize)
        }

        if scroll.isScrollEnabled != isScrollable {
            apply(scrollable: isScrollable, to: scroll)
        }

        if focusRequested {
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                onFocusHandled()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MemoScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        if isScrollable {
            return CGSize(width: width, height: max(proposal.height ?? Self.minHeight, Self.minHeight))
        }
        let h = context.coordinator.measureHeight(text: text, fontSize: fontSize, width: width)
        return CGSize(width: width, height: max(h, Self.minHeight))
    }

    private func apply(scrollable: Bool, to scroll: MemoScrollView) {
        scroll.isScrollEnabled = scrollable
        scroll.hasVerticalScroller = scrollable
        if !scrollable {
            scroll.contentView.scroll(to: .zero)
        }
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MemoTextView
        weak var textView: NSTextView?

        // 높이 측정 전용 TextKit 스택 (실제 텍스트뷰 레이아웃을 건드리지 않음)
        private let measureStorage = NSTextStorage()
        private let measureLayout = NSLayoutManager()
        private let measureContainer = NSTextContainer()
        private var cacheKey: (String, CGFloat, CGFloat)?
        private var cachedHeight: CGFloat = 0

        init(_ parent: MemoTextView) {
            self.parent = parent
            super.init()
            measureContainer.lineFragmentPadding = NSTextContainer().lineFragmentPadding
            measureLayout.addTextContainer(measureContainer)
            measureStorage.addLayoutManager(measureLayout)
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }

        func measureHeight(text: String, fontSize: CGFloat, width: CGFloat) -> CGFloat {
            if let k = cacheKey, k.0 == text, k.1 == fontSize, k.2 == width { return cachedHeight }

            let inset = MemoTextView.inset
            measureContainer.size = NSSize(width: max(width - inset.width * 2, 1),
                                           height: CGFloat.greatestFiniteMagnitude)
            measureStorage.setAttributedString(NSAttributedString(
                string: text,
                attributes: [.font: NSFont.systemFont(ofSize: fontSize)]
            ))
            measureLayout.ensureLayout(for: measureContainer)
            var used = measureLayout.usedRect(for: measureContainer).height
            if text.isEmpty {
                used = measureLayout.defaultLineHeight(for: .systemFont(ofSize: fontSize))
            }
            let h = ceil(used + inset.height * 2)
            cacheKey = (text, fontSize, width)
            cachedHeight = h
            return h
        }
    }
}

// MARK: - NSView 서브클래스

extension Notification.Name {
    /// 메모 텍스트를 글꼴부터 다시 그리라는 신호 (패널 표시 시 AppDelegate가 보냄).
    static let hymoRefreshText = Notification.Name("hymoRefreshText")
}

final class MemoNSTextView: NSTextView {
    // 패널이 isMovableByWindowBackground 라서, 텍스트 드래그 선택이 창 이동으로 새지 않게.
    override var mouseDownCanMoveWindow: Bool { false }

    private var observers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard window != nil else { return }
        // 앱을 오래 켜 두는 동안 시스템 글꼴이 갱신되면(글꼴 설치/제거, macOS 글꼴 에셋 업데이트 등)
        // 프로세스에 남은 글꼴 캐시가 어긋나 영문·기호가 엉뚱한 글리프(ч, ɷ …)로 그려지는 일이 있었다.
        // 글꼴 변경 알림이나 패널 표시 때 글꼴을 새로 만들고 글리프를 다시 생성해 복구한다.
        let names: [Notification.Name] = [
            .hymoRefreshText,
            NSFont.fontSetChangedNotification,
            Notification.Name(kCTFontManagerRegisteredFontsChangedNotification as String),
        ]
        for name in names {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] _ in self?.refreshGlyphs() })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func refreshGlyphs() {
        guard let storage = textStorage, let layout = layoutManager else { return }
        let size = font?.pointSize ?? NSFont.systemFontSize
        // 캐시된 NSFont 인스턴스를 재사용하지 않도록 디스크립터에서 새로 만든다.
        let fresh = NSFont(descriptor: NSFont.systemFont(ofSize: size).fontDescriptor, size: size)
            ?? .systemFont(ofSize: size)
        let full = NSRange(location: 0, length: storage.length)
        if !hasMarkedText() {
            storage.beginEditing()
            storage.removeAttribute(.font, range: full)
            storage.addAttribute(.font, value: fresh, range: full)
            storage.fixAttributes(in: full)   // 한글 등 대체 글꼴(fallback)도 다시 지정
            storage.endEditing()
        }
        font = fresh
        typingAttributes[.font] = fresh
        layout.invalidateGlyphs(forCharacterRange: full, changeInLength: 0, actualCharacterRange: nil)
        layout.invalidateLayout(forCharacterRange: full, actualCharacterRange: nil)
        needsDisplay = true
    }
}

final class MemoScrollView: NSScrollView {
    var isScrollEnabled = true

    // 자동 높이 모드에선 휠 이벤트를 바깥(메모 리스트) 스크롤로 넘긴다.
    override func scrollWheel(with event: NSEvent) {
        if isScrollEnabled {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }
}
