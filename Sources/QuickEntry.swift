import AppKit
import Carbon

enum Shortcut: String, CaseIterable, Identifiable {
    case standard = "⌃⌥⌘R"
    case alternate = "⌃⇧R"
    case space = "⌃⇧Space"
    case off = "Off"
    var id: Self { self }
    var flags: UInt32 {
        self == .standard ? UInt32(controlKey | optionKey | cmdKey) : UInt32(controlKey | shiftKey)
    }
    var stop: String { self == .standard ? "⌃⌥⌘." : "⌃⇧." }
}

final class HotKeys {
    private var handler: EventHandlerRef?
    private var showRef: EventHotKeyRef?
    private var stopRef: EventHotKeyRef?
    var action: ((Bool) -> Void)?
    private let signature: OSType = 0x534B5952  // SKYR

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil, MemoryLayout.size(ofValue: key), nil, &key)
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            guard err == noErr, key.signature == owner.signature else { return OSStatus(eventNotHandledErr) }
            owner.action?(key.id == 2)
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ choice: Shortcut) -> String {
        remove()
        guard choice != .off else { return "Open Quick Read from the menu bar." }
        guard handler != nil, RegisterEventHotKey(UInt32(choice == .space ? kVK_Space : kVK_ANSI_R), choice.flags,
             EventHotKeyID(signature: signature, id: 1), GetApplicationEventTarget(), 0, &showRef) == noErr
        else { return "Shortcut in use. Choose a different one." }
        guard RegisterEventHotKey(UInt32(kVK_ANSI_Period), choice.flags, EventHotKeyID(signature: signature, id: 2),
                GetApplicationEventTarget(), 0, &stopRef) == noErr else { return "Use Stop in Reader. The stop shortcut is busy." }
        return choice.stop + " stops speech from any app."
    }

    func remove() {
        if let showRef { UnregisterEventHotKey(showRef) }
        if let stopRef { UnregisterEventHotKey(stopRef) }
        showRef = nil; stopRef = nil
    }
    deinit { remove(); if let handler { RemoveEventHandler(handler) } }
}

private final class ReplyEditor: NSTextView {
    var send: (() -> Void)?
    var cancel: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if hasMarkedText() { super.keyDown(with: event) }
            else if event.modifierFlags.contains(.shift) { insertNewline(nil) }
            else { send?() }
        case kVK_Escape: cancel?()
        default: super.keyDown(with: event)
        }
    }
}

final class ReaderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var escape: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { escape?() }
}

@MainActor
final class QuickEntry: NSObject, NSWindowDelegate {
    private let panel: ReaderPanel
    private let editor = ReplyEditor()
    private var previous: NSRunningApplication?
    var submit: ((String) -> Void)?
    var stop: (() -> Void)?

    override init() {
        panel = ReaderPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 200),
                            styleMask: [.titled,.fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.title = "Skydive Reader — Quick Read"
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        panel.escape = { [weak self] in self?.cancel() }
        guard let content = panel.contentView else { return }
        let label = NSTextField(labelWithString: "Quick Read")
        label.font = .systemFont(ofSize: 19, weight: .semibold)
        label.frame = NSRect(x: 22,y: 153,width: 320,height: 28)
        let hint = NSTextField(labelWithString: "Return to read    ·    Shift–Return for a new line    ·    Esc to cancel")
        hint.font = .systemFont(ofSize: 14)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 22,y: 13,width: 500,height: 22)
        let scroll = NSScrollView(frame: NSRect(x: 20,y: 45,width: 500,height: 101))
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
        editor.send = { [weak self] in self?.send() }
        editor.cancel = { [weak self] in self?.cancel() }
        scroll.documentView = editor
        content.addSubview(label); content.addSubview(hint); content.addSubview(scroll)
        panel.initialFirstResponder = editor
    }

    func present() {
        if !panel.isVisible {
            previous = NSWorkspace.shared.frontmostApplication
            editor.string = ""
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(editor)
    }

    private func send() {
        let value = editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
        if !value.isEmpty { submit?(value) }
    }
    private func cancel() { dismiss(); stop?() }
    func dismiss() {
        let target = previous
        previous = nil
        editor.string = ""
        panel.orderOut(nil)
        if let target, !target.isTerminated, target.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            NSApp.yieldActivation(to: target)
            if !target.activate(from: .current, options: []) { target.activate(options: []) }
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard panel.isVisible else { return }
        previous = nil
        editor.string = ""
        panel.orderOut(nil)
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
        editor.keyDown(with: event)
        return editor.string.isEmpty
    }
    #endif
}
