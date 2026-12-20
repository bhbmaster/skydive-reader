import AppKit
import Carbon

// Exercise the window server and responder chain. Send events only to this
// process, with invisible windows and no speech, watchers or global hotkeys.
@main
final class QuickReadWindowChecks: NSObject, NSApplicationDelegate {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = QuickReadWindowChecks()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        let controls = ReaderPanel(contentRect:NSRect(x:0,y:0,width:400,height:300),
            styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
        controls.isReleasedWhenClosed = false
        controls.alphaValue = 0
        controls.orderFront(nil)
        controls.close()

        let entry = QuickEntry()
        var cancels = 0, submissions = [String]()
        entry.stop = { cancels += 1 }
        entry.submit = { submissions.append($0) }
        guard let panel = NSApp.windows.first(where: { $0.title.contains("Quick Read") }),
              let buttons = panel.contentView?.subviews.compactMap({ $0 as? NSButton }),
              let read = buttons.first(where: { $0.title.contains("Read") }),
              let cancel = buttons.first(where: { $0.title.contains("Cancel") })
        else { print("Quick Read controls missing"); exit(1) }
        panel.alphaValue = 0
        func check(_ result:Bool, _ label:String) {
            if !result { print("FAIL —",label); exit(1) }
            print("PASS —",label)
        }
        func press(_ key:Int, _ characters:String, _ flags:NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,
                context:nil,characters:characters,charactersIgnoringModifiers:characters,
                isARepeat:false,keyCode:UInt16(key))!
            NSApp.sendEvent(event)
        }
        entry.present()
        guard let editor = panel.firstResponder as? NSTextView else { print("No editor focus"); exit(1) }
        check(panel.isKeyWindow && !controls.isVisible, "Quick Read immediately has keyboard focus with main window closed")
        editor.string = "Discard this."
        press(kVK_Escape,"\u{1b}")
        check(!panel.isVisible && editor.string.isEmpty && cancels == 1 && submissions.isEmpty,
              "Escape closes the panel and discards the draft with main window closed")
        entry.present()
        panel.makeFirstResponder(nil)
        press(kVK_Escape,"\u{1b}")
        check(!panel.isVisible && cancels == 2, "Escape also closes Quick Read outside the text field")
        entry.present()
        press(kVK_ANSI_W,"w",.command)
        check(!panel.isVisible && cancels == 3, "Command W closes Quick Read")
        entry.present()
        panel.performClose(nil)
        check(!panel.isVisible && cancels == 4, "window close button cancels")
        entry.present()
        editor.string = "Discard this too."
        cancel.performClick(nil)
        check(!panel.isVisible && cancels == 5 && editor.string.isEmpty && submissions.isEmpty, "Cancel button discards without submitting")
        entry.present()
        editor.string = "Read this."
        read.performClick(nil)
        check(!panel.isVisible && submissions == ["Read this."], "Read button submits once and closes")
        entry.present()
        editor.insertText("First",replacementRange: NSRange(location:0,length:0))
        press(kVK_Return,"\r",.shift)
        check(panel.isVisible && editor.string == "First\n", "Shift Return inserts a line in the open panel")
        editor.insertText("Second",replacementRange:NSRange(location:6,length:0))
        press(kVK_Return,"\r")
        check(!panel.isVisible && submissions == ["Read this.","First\nSecond"], "Return submits and closes after repeated openings")
        controls.orderFront(nil)
        controls.orderOut(nil)
        entry.present()
        press(kVK_Escape,"\u{1b}")
        check(!panel.isVisible && !controls.isVisible && cancels == 6, "Escape works after Hide without reopening Reader")
        exit(0)
    }
}
