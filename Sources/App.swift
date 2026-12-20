import AppKit
import SwiftUI
import AVFoundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var panel: ReaderPanel!
    private var model: Reader!

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.dropFirst().first == "--silent-check" {
            Task { await silentCheck() }
            return
        }
        model = Reader()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Skydive Reader")
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel("Skydive Reader")
            button.toolTip = "Skydive Reader • Click for controls, right-click for quick actions"
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        panel = ReaderPanel(contentRect: .zero, styleMask: [.titled,.closable,.fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = "Skydive Reader"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.escape = { [weak self] in self?.model.speech.stop() }
        let content = NSHostingView(rootView: ReaderView(reader:model, speech:model.speech, hide: { [weak self] in self?.panel.orderOut(nil) }).padding(.top,16))
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        panel.center()
        setupMenu()
        model.start()
        show()
    }

    private func setupMenu() {
        let root = NSMenu()
        let main = root.addItem(withTitle:"Reader",action:nil,keyEquivalent:"")
        let app = NSMenu(title:"Reader")
        app.addItem(withTitle:"Quit Skydive Reader",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        main.submenu = app
        let edit = root.addItem(withTitle:"Edit",action:nil,keyEquivalent:"")
        let menu = NSMenu(title:"Edit")
        for (label, action, key) in [("Cut","cut:","x"), ("Copy","copy:","c"), ("Paste","paste:","v"), ("Select All","selectAll:","a")] {
            menu.addItem(withTitle:label,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        edit.submenu = menu
        NSApp.mainMenu = root
    }

    @objc func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            func add(_ title:String, _ selector:Selector) {
                menu.addItem(withTitle:title,action:selector,keyEquivalent:"").target = self
            }
            add("Show Reader", #selector(show))
            add("Quick Read", #selector(quick))
            add(model.speech.paused ? "Resume" : "Pause", #selector(pause))
            add("Stop", #selector(stop))
            add("Repeat last reply", #selector(again))
            menu.addItem(.separator())
            menu.addItem(withTitle:"Quit Skydive Reader", action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if panel.isKeyWindow { panel.orderOut(nil) }
        else { show() }
    }

    @objc func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    @objc func quick() { model.quick.present() }
    @objc func pause() { model.speech.togglePause() }
    @objc func stop() { model.speech.stop() }
    @objc func again() { model.speech.repeatLast() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil { show() }
        return false
    }

    // This mode takes no text input and never instantiates a session watcher or a player.
    private func silentCheck() async {
        let args = CommandLine.arguments
        guard args.count == 3 else { exit(2) }
        let folder = URL(fileURLWithPath: args[2], isDirectory: true)
        let sample = "Welcome to Skydive Reader. The morning sky is clear."
        let engine = NeuralVoice()
        do {
            for voice in Voice.allCases {
                let data: Data?
                if voice == .mac { data = await MacVoice().wave(sample) }
                else { data = await engine.wave(sample, voice: voice) }
                guard let data else { print("Failed to synthesize", voice.name); exit(3) }
                let name = voice == .mac ? "Mac.wav" : "Kokoro-\(voice.rawValue).wav"
                try data.write(to:folder.appendingPathComponent(name), options:.atomic)
                print(voice.name, data.count, "bytes")
            }
            exit(0)
        } catch { exit(4) }
    }
}

#if !TESTING
@main
enum SkydiveReader {
    @MainActor static func main() {
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(CommandLine.arguments.dropFirst().first == "--silent-check" ? .accessory : .regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
