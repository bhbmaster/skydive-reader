import SwiftUI

struct ReaderHelp: View {
    enum Page: String, CaseIterable { case start = "Get started", sources = "Auto-read", controls = "Controls" }
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var reader: Reader
    @Environment(\.colorScheme) private var scheme
    @State private var page = Page.start

    private func section(_ title:String, _ text:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).fontWeight(.semibold).foregroundStyle(scheme == .dark ? Color(red:0.35,green:0.84,blue:0.81) : Color(red:0,green:0.38,blue:0.39))
            Text(text).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("How to use Reader").font(.title2.bold())
            Picker("Help topic",selection:$page) {
                ForEach(Page.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth:.infinity)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    switch page {
                    case .start:
                        section("1. Try a voice", "Choose Voice and Speed, then click Test voice. Kokoro comes with Reader and works offline. The Mac voice comes from macOS.")
                        section("2. Start Skydive separately", "Leave Reader running and choose Quick Read only under Auto-read. Open Skydive and start a conversation.")
                        section("3. Say this to Skydive", "Write a one-sentence greeting on screen and leave it there. Press \(reader.shortcuts.quick?.spoken ?? "the Quick Read button") and wait for the empty Quick Read field. Only if it appears, type the same greeting there and press Return once.")
                        section("If you hear nothing", "Open Quick Read, paste the greeting and press Return. If it’s already in Last reply, click Repeat.")
                    case .sources:
                        section("Quick Read only", "You or Skydive enter text in Quick Read and press Return. Text on screen alone won’t be read. Use this mode when asking Skydive to send replies to Reader.")
                        section("Codex voice chat", "Reads new inline replies in a local Codex voice chat. Turn on Include other assistant replies and updates for more messages. A floating reply may be missing from Codex.")
                        section("Skydive window · beta", "Looks for labeled replies in the Skydive window. Requires Accessibility permission. If no reply is detected, use Quick Read instead.")
                        section("Avoid hearing replies twice", "Use one method per reply. Reader starts in Codex voice chat mode each time you open it.")
                    case .controls:
                        section("Quick Read", "Type or paste text. Return reads it, Shift + Return adds a line, and Esc or Cancel discards it and stops speech. Clicking away discards the draft.")
                        section("Stop from another app", reader.shortcuts.stop.map { "After Quick Read closes, press \($0.spoken) to stop speech." } ?? "The Stop shortcut is off. Right-click the waveform and choose Stop.")
                        section("Shortcuts", "Choose a preset or Custom… to record your own keys. Click × to disable one shortcut or Off to disable both. Saved shortcuts survive a restart.")
                        section("Playback and text", "Pause or resume speech, stop it or repeat the last reply. Click the A button to resize the text. Test voice plays a sample when Reader is idle.")
                        section("Hide and quit", "Hide or close the window to keep Reader running. Reopen it from the waveform or Dock. Quit stops Reader and resets the voice, speed and input mode.")
                    }
                }.padding(.trailing,6).lineSpacing(2)
            }.id(page).frame(height:398)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }.font(.system(size:15)).padding(22).frame(width:448)
        .background(Color(nsColor:.windowBackgroundColor))
        .onExitCommand { dismiss() }
    }
}
