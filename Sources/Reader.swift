import SwiftUI
import AppKit

enum Source: String, CaseIterable, Identifiable {
    case direct = "Quick Read only"
    case floating = "Skydive window · beta"
    case inline = "Codex voice chat"
    var id: Self { self }
}

private final class Watcher: @unchecked Sendable {
    let source: Source
    let sessions: SessionFollower?
    let floating: SkydiveFollower?
    init(_ source: Source) {
        self.source = source
        sessions = source == .inline ? SessionFollower() : nil
        floating = source == .floating ? SkydiveFollower() : nil
    }
    func poll(_ extended: Bool) -> Update {
        sessions?.poll(extended: extended) ?? floating?.poll() ?? Update(status: "Ready for Skydive to send text")
    }
}

@MainActor
final class Reader: ObservableObject {
    let speech = Speech()
    let quick = QuickEntry()
    private let hotKeys = HotKeys()
    @Published var source = Source.inline { didSet { resetSource() } }
    @Published var extended = false
    @Published private(set) var shortcuts = Shortcuts.standard
    @Published private(set) var shortcutError: String?
    weak var editor: ShortcutRecorder?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcuts = .load(from:defaults)
    }

    @discardableResult
    func choose(_ selection: Shortcuts) -> String? {
        if let error = hotKeys.apply(selection) {
            if editor == nil { shortcutError = error }
            return error
        }
        shortcuts = selection
        selection.save(to:defaults)
        shortcutError = nil
        return nil
    }

    func restoreShortcuts() {
        shortcutError = hotKeys.restore(shortcuts)
        shortcuts = hotKeys.bindings
    }
    @Published var status = "Checking for a voice chat…"
    @Published var needsAccess = false
    @Published var larger = false
    private let queue = DispatchQueue(label: "reader.watch", qos: .utility)
    private var watcher: Watcher?
    private var timer: Timer?
    private var polling = false

    func start() {
        quick.submit = { [weak self] value in self?.speech.submit(value, direct: true) }
        quick.stop = { [weak self] in self?.speech.stop() }
        hotKeys.action = { [weak self] chord in
            guard let self else { return }
            if let editor = self.editor, NSApp.isActive {
                editor.receive(chord)
                return
            }
            if chord == self.shortcuts.stop { self.quick.dismiss(); self.speech.stop() }
            else { self.quick.present() }
        }
        restoreShortcuts()
        speech.warm()
        resetSource()
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer?.tolerance = 0.08
    }

    private func resetSource() {
        speech.stop(clear: true)
        status = "Connecting…"
        needsAccess = false
        watcher = Watcher(source)
        polling = false
        tick()
    }

    private func tick() {
        guard !polling, let watcher else { return }
        if source == .direct {
            if status != "Ready for Skydive to send text" { status = "Ready for Skydive to send text" }
            return
        }
        polling = true
        let includeMore = extended
        queue.async { [weak self] in
            let result = watcher.poll(includeMore)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.watcher === watcher else { return }
                self.polling = false
                if self.status != result.status { self.status = result.status }
                if self.needsAccess != result.needsAccess { self.needsAccess = result.needsAccess }
                if result.changed { self.speech.stop(clear: true) }
                for text in result.replies { self.speech.submit(text) }
            }
        }
    }

    func openAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct ReaderView: View {
    @ObservedObject var reader: Reader
    @ObservedObject var speech: Speech
    @Environment(\.colorScheme) private var scheme
    @State private var help = false
    @State private var editingKeys = false
    let hide: () -> Void
    private var tint: Color { scheme == .dark ? Color(red: 0.35, green: 0.84, blue: 0.81) : Color(red: 0, green: 0.38, blue: 0.39) }
    private var state: String {
        if speech.paused { return "Paused" }
        if speech.speaking { return "Reading" }
        if speech.busy { return "Preparing" }
        return "Ready"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName:"waveform").font(.system(size: 23, weight:.semibold))
                    .foregroundStyle(.white).frame(width: 44,height: 44)
                    .background(LinearGradient(colors: [.teal, Color(red:0.03,green:0.26,blue:0.46)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:13))
                Text("Skydive Reader").font(.system(size: 23, weight:.bold))
                Spacer()
                Label(state, systemImage: speech.paused ? "pause.circle.fill" : speech.busy ? "waveform" : "checkmark.circle.fill")
                    .font(.system(size: 14, weight:.semibold)).foregroundStyle(tint)
            }
            VStack(alignment:.leading,spacing: 10) {
                HStack {
                    Button { reader.quick.present() } label: {
                        Label("Quick Read", systemImage: "text.cursor").frame(minWidth: 116)
                    }.buttonStyle(.borderedProminent).tint(tint).controlSize(.large)
                    Spacer()
                    Text("Shortcut")
                    Menu {
                        ForEach(Shortcuts.presets.indices,id:\.self) { i in
                            let option = Shortcuts.presets[i]
                            if let key = option.quick {
                                Button { reader.choose(option) } label: {
                                    if option == reader.shortcuts {
                                        Label(key.label,systemImage:"checkmark")
                                    } else { Text(key.label) }
                                }
                            }
                        }
                        Divider()
                        Button("Custom…") { editingKeys = true }
                        Button("Off") { reader.choose(.off) }
                    } label: {
                        Text(reader.shortcuts.quick?.label ?? "Off")
                    }
                    .fixedSize().accessibilityLabel("Quick Read shortcut")
                    .accessibilityValue(reader.shortcuts.quick?.spoken ?? "Off")
                    .sheet(isPresented:$editingKeys) { ShortcutEditor(reader:reader) }
                }
                HStack(spacing:6) {
                    Text(reader.shortcutError ?? reader.shortcuts.hint)
                        .foregroundStyle(reader.shortcutError != nil ? Color.orange : Color.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    Button("Custom…") { editingKeys = true }.buttonStyle(.link)
                }.font(.system(size:14))
            }
            VStack(alignment: .leading,spacing:10) {
                HStack {
                    Text("Last reply").font(.system(size: 15,weight:.semibold)).foregroundStyle(tint)
                    Spacer()
                    Button { reader.larger.toggle() } label: {
                        Image(systemName:reader.larger ? "textformat.size.smaller" : "textformat.size.larger")
                    }.font(.title3).buttonStyle(.plain).accessibilityLabel(reader.larger ? "Smaller text" : "Larger text")
                }
                ScrollView {
                    Text(speech.last.isEmpty ? "Open Skydive separately. Choose Quick Read only below, then click How to use for a first conversation." : speech.last)
                        .font(.system(size: reader.larger ? 28 : 21, weight:.regular,design:.rounded))
                        .lineSpacing(3).frame(maxWidth:.infinity,alignment:.leading)
                        .textSelection(.enabled)
                }.id(speech.last).frame(height: 114)
                HStack(spacing: 8) {
                    Button { speech.togglePause() } label: {
                        Label(speech.paused ? "Resume" : "Pause", systemImage:speech.paused ? "play.fill" : "pause.fill")
                            .frame(maxWidth:.infinity)
                    }.disabled(!speech.busy)
                    Button { speech.stop() } label: {
                        Label("Stop",systemImage:"stop.fill").frame(maxWidth:.infinity)
                    }.disabled(!speech.busy)
                    Button { speech.repeatLast() } label: {
                        Label("Repeat",systemImage:"arrow.counterclockwise").frame(maxWidth:.infinity)
                    }.disabled(speech.last.isEmpty)
                }.controlSize(.large)
            }.padding(16).background(tint.opacity(scheme == .dark ? 0.11 : 0.065),in:RoundedRectangle(cornerRadius:18))
            if !speech.notice.isEmpty { Text(speech.notice).font(.system(size:14)).foregroundStyle(.orange) }
            HStack {
                Text("Voice")
                Spacer()
                Picker("Voice", selection:$speech.voice) {
                    ForEach(Voice.allCases) { Text($0.name).tag($0) }
                }.labelsHidden().frame(width: 230)
            }
            HStack(spacing: 14) {
                Text("Speed")
                Slider(value:$speech.speed,in:0.75...1.5,step:0.05).tint(tint).accessibilityLabel("Reading speed")
                Text(String(format:"%.2f×",speech.speed)).monospacedDigit().frame(width:56,alignment:.trailing)
            }
            Divider()
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text("Auto-read")
                    Spacer()
                    Picker("Auto-read",selection:$reader.source) {
                        ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width:230)
                }
                Text(reader.status).font(.system(size: 14,weight: .medium)).foregroundStyle(tint).fixedSize(horizontal:false,vertical:true)
                if reader.source == .inline {
                    Toggle("Include other assistant replies and updates", isOn:$reader.extended).font(.system(size:14))
                }
                if reader.needsAccess {
                    Button("Open Accessibility settings") { reader.openAccess() }
                }
            }.frame(minHeight: 85,alignment:.top)
            HStack {
                Button("How to use") { help.toggle() }.popover(isPresented:$help,arrowEdge:.bottom) {
                    VStack(alignment:.leading,spacing: 12) {
                        Text("Your first Skydive conversation").font(.headline)
                        Text("Keep Reader running. Choose Quick Read only, open Skydive separately, then say or paste this prompt.")
                        Text("Write a one-sentence greeting on screen and leave it there. Press \(reader.shortcuts.quick?.spoken ?? "the Quick Read button"), and wait for the empty Quick Read field. Only if it appears, type the same greeting there and press Return once.")
                            .textSelection(.enabled).foregroundStyle(tint)
                        Text("If the shortcut does not work, click Quick Read, paste the greeting and press Return. Escape cancels.")
                        Text("Auto-read").font(.headline)
                        Text("Codex follows new written replies in a local voice chat. The Skydive beta looks only for labeled reply text and requires Accessibility. If it finds none, use Quick Read.")
                        Text("Hide keeps Reader running. Click its Dock icon to return. All voices run on this Mac.").foregroundStyle(.secondary)
                    }.padding(20).frame(width:350)
                }
                Spacer()
                Button("Hide") { hide() }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(22).frame(width: 460)
        .font(.system(size: 16))
        .background(Color(nsColor:.windowBackgroundColor))
    }
}
