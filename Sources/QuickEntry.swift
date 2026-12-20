import AppKit
import Carbon

private final class ReplyEditor: NSTextView {
    var send: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if hasMarkedText() { super.keyDown(with: event) }
            else if event.modifierFlags.contains(.shift) { insertNewline(nil) }
            else { send?() }
        default: super.keyDown(with: event)
        }
    }
}

class ReaderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var escape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { escape?() }
}

private final class QuickReadContent: NSView {
    let field = NSRect(x:20,y:68,width:520,height:112)

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
        let outline = NSBezierPath(roundedRect:field,xRadius:10,yRadius:10)
        NSColor.labelColor.withAlphaComponent(0.055).setFill()
        outline.fill()
        NSColor.systemTeal.withAlphaComponent(0.8).setStroke()
        outline.lineWidth = 1.5
        outline.stroke()
    }
}

private final class QuickReadPanel: ReaderPanel {
    // Handle dismissal before a text view, button or scroll view consumes it.
    // This is local to Quick Read and never intercepts Escape in another app.
    private func isCancel(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.control,.option,.shift,.command])
        return Int(event.keyCode) == kVK_Escape ||
            (modifiers == .command && event.charactersIgnoringModifiers?.lowercased() == "w")
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isCancel(event) { cancelOperation(nil); return true }
        return super.performKeyEquivalent(with:event)
    }

    override func sendEvent(_ event: NSEvent) {
        if isCancel(event) { cancelOperation(nil); return }
        super.sendEvent(event)
    }
}

@MainActor
final class QuickEntry: NSObject, NSWindowDelegate {
    private let panel: QuickReadPanel
    private let editor = ReplyEditor()
    private let stopHint = NSTextField(labelWithString:"")
    private lazy var readButton = NSButton(title:"Read (Return)",target:self,action:#selector(send))
    private lazy var cancelButton = NSButton(title:"Cancel (Esc)",target:self,action:#selector(cancel))
    var submit: ((String) -> Void)?
    var stop: (() -> Void)?
    var stopKey: KeyChord? { didSet { updateHint() } }

    override init() {
        // A nonactivating panel takes keyboard focus even when the main window
        // is closed. Ordering it out hands focus back without an activation race.
        panel = QuickReadPanel(contentRect: NSRect(x:0,y:0,width:560,height:256),
                               styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
        super.init()
        panel.title = "Skydive Reader — Quick Read"
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.delegate = self
        panel.escape = { [weak self] in self?.cancel() }
        let content = QuickReadContent(frame:panel.contentLayoutRect)
        panel.contentView = content
        let heading = NSTextField(labelWithString:"Type or paste the text you want to hear.")
        heading.font = .systemFont(ofSize:19,weight:.semibold)
        heading.frame = NSRect(x:20,y:216,width:520,height:26)
        let hint = NSTextField(labelWithString:"Shift + Return adds a new line. Esc cancels and stops speech.")
        hint.font = .systemFont(ofSize:15)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x:20,y:190,width:520,height:22)
        let scroll = NSScrollView(frame:content.field)
        scroll.drawsBackground = false
        editor.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 10
        editor.frame = NSRect(origin: .zero, size: scroll.contentSize)
        editor.textContainerInset = NSSize(width: 8, height: 8)
        editor.font = .systemFont(ofSize: 21)
        editor.isRichText = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.allowsUndo = false
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.setAccessibilityLabel("Reply to read")
        editor.setAccessibilityHelp("Return reads aloud. Shift and Return add a line. Escape cancels.")
        editor.send = { [weak self] in self?.send() }
        scroll.documentView = editor
        stopHint.font = .systemFont(ofSize:14,weight:.medium)
        stopHint.frame = NSRect(x:20,y:12,width:240,height:40)
        stopHint.maximumNumberOfLines = 2
        stopHint.cell?.wraps = true
        updateHint()
        for button in [cancelButton,readButton] {
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.sizeToFit()
        }
        readButton.bezelColor = .systemTeal
        readButton.setFrameOrigin(NSPoint(x:540-readButton.frame.width,y:16))
        cancelButton.setFrameOrigin(NSPoint(x:readButton.frame.minX-10-cancelButton.frame.width,y:16))
        stopHint.frame.size.width = cancelButton.frame.minX-32
        for view in [heading,hint,scroll,stopHint,cancelButton,readButton] { content.addSubview(view) }
        panel.initialFirstResponder = editor
    }

    private func updateHint() {
        stopHint.stringValue = stopKey.map { "Stop speech after Return\n\($0.displayLabel)" }
            ?? "To stop after Return,\nopen Reader and click Stop."
    }

    func present() {
        if !panel.isVisible {
            editor.string = ""
            panel.center()
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
    }

    @objc private func send() {
        let value = editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
        if !value.isEmpty { submit?(value) }
    }

    @objc private func cancel() { dismiss(); stop?() }

    func dismiss() {
        editor.string = ""
        panel.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancel()
        return false
    }

    func windowDidResignKey(_ notification: Notification) {
        if panel.isVisible { dismiss() }
    }

    #if TESTING
    func preview() throws {
        guard let view = panel.contentView else { return }
        let bounds = view.bounds
        view.layoutSubtreeIfNeeded()
        if let rep = view.bitmapImageRepForCachingDisplay(in:bounds) {
            view.cacheDisplay(in:bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/quick.png"))
        }
        guard panel.makeFirstResponder(editor), panel.firstResponder === editor else { throw CocoaError(.coderInvalidValue) }
    }

    func exercise(_ text: String, code: Int) -> Bool {
        editor.string = text
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: UInt16(code)) else { return false }
        if code == kVK_Escape { panel.sendEvent(event) }
        else { editor.keyDown(with:event) }
        return editor.string.isEmpty
    }
    #endif
}
