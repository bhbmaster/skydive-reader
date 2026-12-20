import AppKit
import Carbon

struct KeyChord: Hashable, Codable {
    let key: UInt32
    let flags: UInt32

    init(_ key: Int, _ flags: Int) {
        self.key = UInt32(key)
        self.flags = UInt32(flags)
    }

    init(event: NSEvent) {
        var modifiers = 0
        if event.modifierFlags.contains(.control) { modifiers |= controlKey }
        if event.modifierFlags.contains(.option)  { modifiers |= optionKey }
        if event.modifierFlags.contains(.shift)   { modifiers |= shiftKey }
        if event.modifierFlags.contains(.command) { modifiers |= cmdKey }
        self.init(Int(event.keyCode), modifiers)
    }

    private static let symbols = [
        kVK_Space:"Space", kVK_LeftArrow:"←", kVK_RightArrow:"→",
        kVK_UpArrow:"↑", kVK_DownArrow:"↓", kVK_Home:"Home", kVK_End:"End",
        kVK_PageUp:"Page Up", kVK_PageDown:"Page Down", kVK_Delete:"⌫", kVK_ForwardDelete:"⌦"
    ]
    private static let functionKeys = [
        kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
        kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20
    ]

    // Carbon registers physical key codes. Show the corresponding unmodified
    // character on the current keyboard layout, even for Option combinations.
    private var name: String? {
        if let name = Self.symbols[Int(key)] { return name }
        if let index = Self.functionKeys.firstIndex(of:Int(key)) { return "F\(index + 1)" }
        guard key <= 50, ![kVK_Tab,kVK_Return].contains(Int(key)),
              let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let bytes = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue()
        guard let address = CFDataGetBytePtr(bytes) else { return nil }
        let keyboard = UnsafeRawPointer(address).assumingMemoryBound(to: UCKeyboardLayout.self)
        var chars = [UniChar](repeating: 0, count: 8), deadKey: UInt32 = 0, length = 0
        let result = UCKeyTranslate(keyboard, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                                    UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                    &deadKey, chars.count, &length, &chars)
        guard result == noErr, length > 0 else { return nil }
        let label = String(utf16CodeUnits:chars,count:length).uppercased()
        return label.rangeOfCharacter(from:.controlCharacters) == nil ? label : nil
    }

    private var modifiers: [(Int,String,String)] {
        [(controlKey,"⌃","Control"), (optionKey,"⌥","Option"),
         (shiftKey,"⇧","Shift"), (cmdKey,"⌘","Command")].filter { Int(flags) & $0.0 != 0 }
    }
    var label: String { modifiers.map(\.1).joined() + (name ?? "?") }
    private var keyName: String { name == "." ? "Period" : (name ?? "?") }
    var displayLabel: String { name == "." ? modifiers.map(\.1).joined() + " Period" : label }
    var spoken: String { (modifiers.map(\.2) + [keyName]).joined(separator:" + ") }

    var validationError: String? {
        guard flags & UInt32(controlKey | optionKey | cmdKey) != 0,
              flags & ~UInt32(controlKey | optionKey | cmdKey | shiftKey) == 0 else {
            return "Include Control, Option or Command with your key."
        }
        guard name != nil else { return "Try a letter, number, punctuation key, arrow or function key." }
        if flags == UInt32(cmdKey) && [kVK_ANSI_C,kVK_ANSI_V,kVK_ANSI_X,kVK_ANSI_A,
            kVK_ANSI_Z,kVK_ANSI_Q,kVK_ANSI_W,kVK_ANSI_S,kVK_ANSI_H,kVK_ANSI_M,
            kVK_Space].contains(Int(key)) {
            return "\(label) is a common Mac shortcut. Add another modifier."
        }
        return nil
    }

    var isSystemShortcut: Bool {
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr,
              let entries = raw?.takeRetainedValue() as? [[String:Any]] else { return false }
        return entries.contains {
            $0[kHISymbolicHotKeyEnabled as String] as? Bool == true &&
            $0[kHISymbolicHotKeyCode as String] as? UInt32 == key &&
            $0[kHISymbolicHotKeyModifiers as String] as? UInt32 == flags
        }
    }
}

struct Shortcuts: Equatable, Codable {
    var quick: KeyChord?
    var stop: KeyChord?

    static let standard = preset(kVK_ANSI_R, controlKey | optionKey | cmdKey)
    static let alternate = preset(kVK_ANSI_R, controlKey | shiftKey)
    static let space = preset(kVK_Space, controlKey | shiftKey)
    static let off = Shortcuts(quick:nil,stop:nil)
    static let presets: [Shortcuts] = [.standard,.alternate,.space]

    private static func preset(_ key: Int, _ flags: Int) -> Shortcuts {
        Shortcuts(quick:KeyChord(key, flags), stop:KeyChord(kVK_ANSI_Period, flags))
    }

    var validationError: String? {
        if quick != nil && quick == stop { return "Choose different shortcuts for Quick Read and Stop." }
        return quick?.validationError ?? stop?.validationError
    }
    var hint: String {
        if let stop { return "\(stop.displayLabel) stops speech from any app." }
        return quick == nil ? "Use the buttons in Reader. Shortcuts are off." : "Use Stop in Reader to end speech."
    }

    private static let preference = "keyboardShortcuts.v1"
    static func load(from defaults: UserDefaults) -> Shortcuts {
        guard let data = defaults.data(forKey:preference),
              let value = try? JSONDecoder().decode(Self.self,from:data),
              value.validationError == nil else { return .standard }
        return value
    }
    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data,forKey:Self.preference) }
    }
}

// All registrations and Carbon callbacks execute on the application event thread.
final class HotKeys {
    private var handler: EventHandlerRef?
    private let signature: OSType = 0x534B5952
    private var nextID: UInt32 = 0
    private struct Registration {
        let id: UInt32
        let ref: EventHotKeyRef
    }
    private var active: [KeyChord:Registration] = [:]
    private(set) var bindings: Shortcuts = .off
    var action: ((KeyChord) -> Void)?

    init() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID), nil, MemoryLayout.size(ofValue: key), nil, &key)
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            guard err == noErr, key.signature == owner.signature,
                  let chord = owner.active.first(where: { $0.value.id == key.id })?.key
            else { return OSStatus(eventNotHandledErr) }
            owner.action?(chord)
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    // Reserve new keys before dropping the old ones. A failed second binding
    // only releases the temporary first binding. Swapping actions reuses both.
    @discardableResult
    func apply(_ requested: Shortcuts) -> String? {
        if let problem = requested.validationError { return problem }
        let wanted = [requested.quick, requested.stop].compactMap { $0 }
        var pending: [KeyChord:Registration] = [:]
        for chord in wanted where active[chord] == nil {
            nextID &+= 1
            var ref: EventHotKeyRef?
            guard handler != nil, !chord.isSystemShortcut,
                  RegisterEventHotKey(chord.key, chord.flags, EventHotKeyID(signature:signature,id:nextID),
                                      GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref) == noErr,
                  let ref else {
                for registration in pending.values { UnregisterEventHotKey(registration.ref) }
                let target = chord == requested.quick ? "Quick Read" : "Stop"
                return "\(target) shortcut \(chord.label) is unavailable. Choose another."
            }
            pending[chord] = Registration(id:nextID,ref:ref)
        }
        for (key, entry) in active where !wanted.contains(key) {
            UnregisterEventHotKey(entry.ref)
            active.removeValue(forKey:key)
        }
        active.merge(pending) { _, new in new }
        bindings = requested
        return nil
    }

    // A shortcut may have been claimed while Reader was closed. Keep the
    // other action available without overwriting the user's saved preference.
    func restore(_ saved: Shortcuts) -> String? {
        guard let problem = apply(saved) else { return nil }
        if let quick = saved.quick, apply(Shortcuts(quick:quick,stop:nil)) == nil { return problem }
        if let stop = saved.stop { apply(Shortcuts(quick:nil,stop:stop)) }
        return problem
    }

    deinit {
        for entry in active.values { UnregisterEventHotKey(entry.ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
