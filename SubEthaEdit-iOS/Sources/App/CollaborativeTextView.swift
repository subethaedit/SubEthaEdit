//  CollaborativeTextView.swift
//  SubEthaEdit-iOS

import SwiftUI
import UIKit

/// Where another participant's selection is.
struct RemoteSelection {
    let userID: String
    let name: String
    let color: UIColor
    let range: NSRange
}

/// A TextKit 1 text view editing the document's text storage directly, with
/// the other participants' selections and carets drawn over it.
final class CollaborativeTextView: UITextView {
    var remoteSelections: [RemoteSelection] = [] {
        didSet { setNeedsRemoteSelectionUpdate() }
    }

    private let selectionsView = UIView()
    private let caretsView = UIView()
    private var isRemoteSelectionUpdateScheduled = false
    private var lastLayoutWidth: CGFloat = 0
    /// When each participant's selection last moved, to show their name briefly.
    private var lastRanges: [String: NSRange] = [:]
    private var lastMoves: [String: Date] = [:]
    private static let nameTagDuration: TimeInterval = 2

    init(textStorage: NSTextStorage) {
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        super.init(frame: .zero, textContainer: textContainer)

        for overlay in [selectionsView, caretsView] {
            overlay.isUserInteractionEnabled = false
            overlay.backgroundColor = .clear
        }
        insertSubview(selectionsView, at: 0)
        addSubview(caretsView)

        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        keyboardDismissMode = .interactive
        alwaysBounceVertical = true
        textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        backgroundColor = .systemBackground
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Detaches from the shared text storage so the document can be shown again later.
    func detach() {
        textStorage.removeLayoutManager(layoutManager)
    }

    // Undo positions are not transformed against remote edits yet, so undo
    // could change the wrong text. Disable it until that is implemented.
    override var undoManager: UndoManager? { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = CGSize(width: max(contentSize.width, bounds.width), height: max(contentSize.height, bounds.height))
        for overlay in [selectionsView, caretsView] where overlay.frame.size != size {
            overlay.frame = CGRect(origin: .zero, size: size)
        }
        if bounds.width != lastLayoutWidth {
            lastLayoutWidth = bounds.width
            setNeedsRemoteSelectionUpdate()
        }
        bringSubviewToFront(caretsView)
    }

    func setNeedsRemoteSelectionUpdate() {
        guard !isRemoteSelectionUpdateScheduled else { return }
        isRemoteSelectionUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isRemoteSelectionUpdateScheduled = false
            self.updateRemoteSelections()
        }
    }

    private func updateRemoteSelections() {
        selectionsView.subviews.forEach { $0.removeFromSuperview() }
        caretsView.subviews.forEach { $0.removeFromSuperview() }
        let now = Date()
        for selection in remoteSelections where lastRanges[selection.userID] != selection.range {
            lastRanges[selection.userID] = selection.range
            lastMoves[selection.userID] = now
        }
        let length = textStorage.length
        for selection in remoteSelections where selection.range.location != NSNotFound && NSMaxRange(selection.range) <= length {
            guard let start = position(from: beginningOfDocument, offset: selection.range.location),
                  let end = position(from: start, offset: selection.range.length),
                  let textRange = textRange(from: start, to: end) else { continue }

            if selection.range.length > 0 {
                for rect in selectionRects(for: textRange) where !rect.rect.isEmpty {
                    let highlight = UIView(frame: rect.rect)
                    highlight.backgroundColor = selection.color.withAlphaComponent(0.25)
                    selectionsView.addSubview(highlight)
                }
            }

            var caret = caretRect(for: end)
            guard caret.origin.x.isFinite, caret.origin.y.isFinite else { continue }
            caret.size.width = 2
            let caretView = UIView(frame: caret)
            caretView.backgroundColor = selection.color
            caretsView.addSubview(caretView)

            // the name tag covers text, so show it only for a moment after the cursor moves
            let shownFor = now.timeIntervalSince(lastMoves[selection.userID] ?? .distantPast)
            guard shownFor < Self.nameTagDuration else { continue }
            let label = UILabel()
            label.text = " \(selection.name) "
            label.font = .systemFont(ofSize: 10, weight: .semibold)
            label.textColor = .white
            label.backgroundColor = selection.color
            label.layer.cornerRadius = 3
            label.layer.masksToBounds = true
            label.sizeToFit()
            label.frame.origin = CGPoint(x: caret.minX, y: max(0, caret.minY - label.bounds.height))
            label.accessibilityLabel = String(localized: "\(selection.name)’s cursor")
            caretsView.addSubview(label)
            UIView.animate(withDuration: 0.3, delay: Self.nameTagDuration - shownFor, options: [.allowUserInteraction]) {
                label.alpha = 0
            }
        }
    }
}

/// SwiftUI wrapper around CollaborativeTextView bound to a SEEiOSDocument.
struct CollaborativeEditor: UIViewRepresentable {
    let document: SEEiOSDocument
    var remoteSelections: [RemoteSelection]
    var isEditable: Bool
    var showsChanges: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document)
    }

    func makeUIView(context: Context) -> CollaborativeTextView {
        let textView = CollaborativeTextView(textStorage: document.textStorage)
        textView.delegate = context.coordinator
        textView.inputAccessoryView = context.coordinator.makeAccessoryBar()
        context.coordinator.textView = textView
        document.editor = context.coordinator
        context.coordinator.resetTypingAttributes()
        #if DEBUG
        // e.g. launch with: -SEEDebugTypeText hello -SEEDebugTypeLocation 10
        // types one character at a time once the document is editable, then logs the text
        if let text = UserDefaults.standard.string(forKey: "SEEDebugTypeText") {
            let location = UserDefaults.standard.integer(forKey: "SEEDebugTypeLocation")
            var remaining = Array(text)
            var didStart = false
            Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak textView] timer in
                guard let textView else { return timer.invalidate() }
                guard textView.isEditable else { return }
                if !didStart {
                    didStart = true
                    textView.becomeFirstResponder()
                    textView.selectedRange = NSRange(location: min(location, textView.textStorage.length), length: 0)
                }
                if remaining.isEmpty {
                    timer.invalidate()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak textView] in
                        NSLog("SEEDebugText: %@", (textView?.text ?? "").debugDescription)
                    }
                } else {
                    textView.insertText(String(remaining.removeFirst()))
                }
            }
        }
        #endif
        return textView
    }

    func updateUIView(_ textView: CollaborativeTextView, context: Context) {
        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
        }
        textView.remoteSelections = remoteSelections
        context.coordinator.setShowsChanges(showsChanges)
    }

    static func dismantleUIView(_ textView: CollaborativeTextView, coordinator: Coordinator) {
        if coordinator.document.editor === coordinator {
            coordinator.document.editor = nil
        }
        textView.detach()
    }

    final class Coordinator: NSObject, UITextViewDelegate, SEEiOSDocumentEditor {
        let document: SEEiOSDocument
        weak var textView: CollaborativeTextView?
        private var showsChanges = false
        private var isChangeHighlightScheduled = false
        private var isSettingSelectionFromDocument = false

        init(document: SEEiOSDocument) {
            self.document = document
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(textStorageDidProcessEditing(_:)),
                                                   name: NSTextStorage.didProcessEditingNotification, object: document.textStorage)
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        // MARK: SEEiOSDocumentEditor

        func selectedRangeForDocument() -> NSRange {
            textView?.selectedRange ?? NSRange(location: 0, length: 0)
        }

        func setSelectedRangeFromDocument(_ range: NSRange) {
            guard let textView else { return }
            let length = textView.textStorage.length
            let location = min(range.location, length)
            isSettingSelectionFromDocument = true
            textView.selectedRange = NSRange(location: location, length: min(range.length, length - location))
            isSettingSelectionFromDocument = false
        }

        // MARK: UITextViewDelegate

        func textViewDidChangeSelection(_ textView: UITextView) {
            document.setComposingText(textView.markedTextRange != nil)
            if !isSettingSelectionFromDocument {
                document.localSelectionDidChange(textView.selectedRange)
            }
            resetTypingAttributes()
        }

        func textViewDidChange(_ textView: UITextView) {
            document.setComposingText(textView.markedTextRange != nil)
        }

        func resetTypingAttributes() {
            guard let textView, textView.markedTextRange == nil else { return }
            var attributes = document.baseAttributes
            let myUserID = TCMMMUserManager.myUserID() ?? ""
            attributes[NSAttributedString.Key(WrittenByUserIDAttributeName)] = myUserID
            attributes[NSAttributedString.Key(ChangedByUserIDAttributeName)] = myUserID
            textView.typingAttributes = attributes
        }

        // MARK: Change highlighting

        func setShowsChanges(_ flag: Bool) {
            guard flag != showsChanges else { return }
            showsChanges = flag
            scheduleChangeHighlight()
        }

        @objc private func textStorageDidProcessEditing(_ notification: Notification) {
            guard let storage = notification.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
            textView?.setNeedsRemoteSelectionUpdate()
            if showsChanges {
                scheduleChangeHighlight()
            }
        }

        private func scheduleChangeHighlight() {
            guard !isChangeHighlightScheduled else { return }
            isChangeHighlightScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isChangeHighlightScheduled = false
                self.applyChangeHighlight()
            }
        }

        /// Tints text in the color of whoever changed it last, like the Mac's change marks.
        /// Background colors are display only and never sent to other participants.
        private func applyChangeHighlight() {
            guard let textView, textView.markedTextRange == nil else {
                if showsChanges { scheduleChangeHighlight() }
                return
            }
            let storage = textView.textStorage
            let wholeRange = NSRange(location: 0, length: storage.length)
            guard wholeRange.length > 0 else { return }
            let selectedRange = textView.selectedRange
            storage.beginEditing()
            storage.removeAttribute(.backgroundColor, range: wholeRange)
            if showsChanges {
                var colors: [String: UIColor] = [:]
                let userManager = TCMMMUserManager.sharedInstance()
                storage.enumerateAttribute(NSAttributedString.Key(ChangedByUserIDAttributeName), in: wholeRange) { value, range, _ in
                    guard let userID = value as? String else { return }
                    let color = colors[userID] ?? {
                        let color = (userManager?.user(forUserID: userID)?.see_color ?? .systemGray).withAlphaComponent(0.18)
                        colors[userID] = color
                        return color
                    }()
                    storage.addAttribute(.backgroundColor, value: color, range: range)
                }
            }
            storage.endEditing()
            if textView.selectedRange != selectedRange {
                setSelectedRangeFromDocument(selectedRange)
            }
        }

        // MARK: Keyboard accessory

        func makeAccessoryBar() -> UIView {
            let toolbar = UIToolbar()
            toolbar.items = [
                UIBarButtonItem(title: "⇥", style: .plain, target: self, action: #selector(insertTab)),
                UIBarButtonItem(systemItem: .flexibleSpace),
                UIBarButtonItem(image: UIImage(systemName: "keyboard.chevron.compact.down"), style: .plain, target: self, action: #selector(dismissKeyboard)),
            ]
            toolbar.items?.first?.accessibilityLabel = String(localized: "Insert Tab")
            toolbar.items?.last?.accessibilityLabel = String(localized: "Hide Keyboard")
            toolbar.sizeToFit()
            return toolbar
        }

        @objc private func insertTab() {
            textView?.insertText("\t")
        }

        @objc private func dismissKeyboard() {
            textView?.resignFirstResponder()
        }
    }
}
