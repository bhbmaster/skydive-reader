import SwiftUI
import AppKit
import Carbon

@MainActor
final class ShortcutRecorder: ObservableObject {
    enum Action: String { case quick = "Quick Read", stop = "Stop" }
    @Published var draft: Shortcuts
    @Published private(set) var recording: Action?
    @Published var error: String?
    private var monitor: Any?

    init(_ draft: Shortcuts) { self.draft = draft }

    func begin(_ action: Action) {
        cancel()
        recording = action
        // Key events only reach this monitor inside Reader while recording.
        // It neither watches other apps nor requires Input Monitoring access.
        let target = NSApp.keyWindow
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak target] event in
            guard let self, self.recording != nil, let target,
                  target === NSApp.keyWindow, event.window == nil || target === event.window else { return event }
            self.receive(event)
            return nil
        }
    }

    func receive(_ event: NSEvent) {
        if event.isARepeat { return }
        if Int(event.keyCode) == kVK_Escape { cancel(); return }
        receive(KeyChord(event:event))
    }

    func receive(_ chord: KeyChord) {
        guard let action = recording else { return }
        if let reason = chord.validationError { error = reason; return }
        if chord.isSystemShortcut { error = "\(chord.label) is used by macOS. Try another."; return }
        set(action, to:chord)
    }

    func set(_ action: Action, to chord: KeyChord?) {
        cancel()
        if action == .quick { draft.quick = chord } else { draft.stop = chord }
        error = draft.validationError
    }

    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        error = nil
    }
}

struct ShortcutEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    @StateObject private var recorder: ShortcutRecorder

    init(reader: Reader) {
        self.reader = reader
        _recorder = StateObject(wrappedValue:ShortcutRecorder(reader.shortcuts))
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("Custom shortcuts", systemImage:"keyboard").font(.title2.bold())
            Text("Click Record, then press your shortcut. Include Control, Option or Command. You can add Shift.")
                .fixedSize(horizontal:false,vertical:true)
            VStack(spacing:12) {
                row(.quick,recorder.draft.quick)
                Divider()
                row(.stop,recorder.draft.stop)
            }.padding(14).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:14))
            Group {
                if let error = recorder.error ?? recorder.draft.validationError {
                    Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                } else if let action = recorder.recording {
                    Text("Press the keys for \(action.rawValue). Esc cancels recording.").foregroundStyle(.secondary)
                } else {
                    Text("These shortcuts work across apps and are saved on this Mac.").foregroundStyle(.secondary)
                }
            }.font(.callout).fixedSize(horizontal:false,vertical:true).frame(minHeight:36,alignment:.topLeading)
            HStack {
                Button("Use defaults") { recorder.cancel(); recorder.draft = .standard }
                Spacer()
                Button("Cancel") { recorder.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let error = reader.choose(recorder.draft) { recorder.error = error }
                    else { dismiss() }
                }
                .disabled(recorder.recording != nil || recorder.draft.validationError != nil)
                .keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .padding(22).frame(width:460)
        .background(Color(nsColor:.windowBackgroundColor))
        .onAppear { reader.editor = recorder }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { _ in
            if recorder.recording != nil {
                recorder.cancel()
                recorder.error = "Recording stopped when Reader lost focus. Try a different shortcut."
            }
        }
        .onDisappear { recorder.cancel(); reader.editor = nil }
    }

    private func row(_ action: ShortcutRecorder.Action, _ key: KeyChord?) -> some View {
        let listening = recorder.recording == action
        return HStack(spacing:10) {
            Text(action.rawValue).font(.headline)
            Spacer()
            Text(listening ? "Press keys…" : key?.label ?? "Off")
                .font(.system(size:16, weight:.medium))
                .foregroundStyle(listening ? Color.accentColor : Color.primary)
                .accessibilityLabel(listening ? "Press keys now" : key?.spoken ?? "Off")
            Button(listening ? "Cancel" : "Record") {
                if listening { recorder.cancel() } else { recorder.begin(action) }
            }.accessibilityLabel("\(listening ? "Cancel recording" : "Record") \(action.rawValue) shortcut")
            Button { recorder.set(action,to:nil) } label: { Image(systemName:"xmark.circle.fill") }
                .buttonStyle(.plain).disabled(key == nil)
                .help("Turn off the \(action.rawValue) shortcut")
                .accessibilityLabel("Turn off the \(action.rawValue) shortcut")
        }.frame(minHeight:30)
    }
}
