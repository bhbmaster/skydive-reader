import AppKit
import SwiftUI
import Carbon
import AVFoundation

private func check(_ success: Bool, _ name: String) {
    if !success { print("FAIL —", name); exit(1) }
    print("PASS —", name)
}

// No audio device is used by the transport tests.
final class SilentPlayer: Playback {
    weak var delegate: AVAudioPlayerDelegate?
    var enableRate = false
    var rate: Float = 1
    var playing = false
    var stopped = false
    func play() -> Bool { playing = true; return true }
    func pause() { playing = false }
    func stop() { playing = false; stopped = true }
}

@main
struct Checks {
    static func sessions() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath:".build/test-"+UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let now = Date()
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let c = Calendar.current.dateComponents([.year,.month,.day],from:now)
        let dir = root.appendingPathComponent(String(format:"%04d/%02d/%02d",c.year!,c.month!,c.day!))
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let a = dir.appendingPathComponent("rollout-first.jsonl")
        let b = dir.appendingPathComponent("rollout-second.jsonl")
        func row(_ t:String, _ payload:Object, secs:Double = 0) -> Data {
            var d = try! JSONSerialization.data(withJSONObject:["type":t,"payload":payload,"timestamp":stamp.string(from:now.addingTimeInterval(secs))])
            d.append(10)
            return d
        }
        func message(_ text:String,_ id:String = UUID().uuidString,role:String = "assistant", phase:String = "commentary", type:String = "output_text", recipient:String = "all") -> Data {
            row("response_item", ["type":"message","id":id,"status":"completed","role":role,"phase":phase,
                    "recipient":recipient, "content":[["type":type, "text":text]]])
        }
        func append(_ data:Data,to url:URL) throws {
            let f = try FileHandle(forWritingTo:url)
            try f.seekToEnd()
            try f.write(contentsOf:data)
            try f.close()
        }
        let marker = "::codex-realtime-inline{}\n"
        let start = row("realtime_item", ["type":"realtime_session_started","realtime_session_id":"test"], secs:-25)
        let partial = message(marker+"Already started")
        try (start + message(marker+"Old") + partial.prefix(35)).write(to:a)
        try message(marker+"Unrelated").write(to:b)
        let follower = SessionFollower(root:root,since:now.addingTimeInterval(-1))
        func poll(_ more: Bool = false) -> [String] { follower.poll(extended:more,now:now).replies }
        check(poll().isEmpty && follower.followed?.lastPathComponent == a.lastPathComponent, "active voice thread selected without backlog")
        try append(partial.dropFirst(35),to:a)
        try append(message(marker+"Not a voice chat"),to:b)
        check(poll().isEmpty,"startup fragment and unrelated thread suppressed")
        let fresh = message(marker+"Hello café.","hi")
        let half = fresh.firstIndex(of:0xc3).map{$0+1} ?? 28
        try append(fresh.prefix(half),to:a)
        check(poll().isEmpty,"partial UTF-8 row buffered")
        try append(fresh.dropFirst(half) + fresh,to:a)
        check(poll()==["Hello café."] && poll().isEmpty,"completed once despite duplicate ID")
        var invalid = Data("bad row\n".utf8)
        for data in [
            message("[STATUS] test"),message("[COMPLETE] test"),message("<realtime>"),
            message(marker+"No",role:"developer"),message(marker+"No",role:"user"),
            message(marker+"No",role:"system"),message(marker+"No",phase:"analysis"),
            message(marker+"No",type:"input_text"),message(marker+"No",recipient:"functions"),
            row("event_msg",["type":"agent_message","message":marker+"No"]),
            row("response_item",["type":"function_call_output","output":marker+"No"]),
            row("realtime_item",["type":"transcript_segment","realtime_session_id":"test","text":marker+"No"])
        ] { invalid.append(data) }
        try append(invalid,to:a)
        check(poll(true).isEmpty,"coordination, transcript, tools, hidden phases and non-assistant content rejected")
        try append(message("Other",phase:"final_answer"),to:a)
        check(poll().isEmpty,"inline only by default")
        try append(message("Other",phase:"final_answer"),to:a)
        check(poll(true)==["Other"],"opt-in assistant updates")
        let another = row("realtime_item",["type":"realtime_session_started","realtime_session_id":"second"],secs:2)
        try append(another + message(marker+"New chat"),to:b)
        try append(message(marker+"Previous chat"),to:a)
        check(poll()==["New chat"],"switch only on newer voice activity")
        try append(message(marker+"Previous"),to:a)
        check(poll().isEmpty,"older voice thread ignored")
        try (another + message(marker+"Replaced")).write(to:b,options:.atomic)
        check(poll().isEmpty,"replacement baselined")
        try append(row("realtime_item",["type":"realtime_session_ended","realtime_session_id":"second"]) + message(marker+"Too late"),to:b)
        check(poll().isEmpty && follower.followed == nil,"closed chat stays silent without returning to earlier chats")
    }

    static func filters() {
        let cleaned = Prose.clean("# **Hello**\n- Use [the guide](https://example.com/a(b)).\n~~~swift\nunsafe()\n~~~\nVisit www.example.com/hello\nUse \u{0060}Return\u{0060}.")
        check(cleaned.contains("the guide") && cleaned.contains("Return") &&
              !["example","unsafe","*","#","http","["].contains(where:cleaned.contains),"Markdown, links and code cleaned")
        check(Prose.clean("[STATUS] test").isEmpty && Prose.clean("::hidden{}").isEmpty,"speech boundary blocks coordination")
        let parts = Prose.chunks(String(repeating:"Hello there friend. ", count:100)+String(repeating:"z",count:550))
        check(!parts.isEmpty && parts.allSatisfy({$0.count <= 195}) && parts.first!.count <= 104,"long prose split into bounded chunks")
        var recent = RecentReplies()
        check(recent.accept("Hello!") && !recent.accept("hello.") && recent.accept("New sentence."),"cross-source duplicate suppression")
        check(ReplyLabel.identifiesReply("assistantText") && !ReplyLabel.identifiesReply("User input") &&
              !ReplyLabel.identifiesReply("assistantInstructions"),"Skydive tag allowlist")
        var watch = FloatingUpdates()
        let now = Date()
        check(watch.change(["Old."],now:now) == nil && watch.change(["Old."],now:now+3) == nil,"floating baseline skipped")
        check(watch.change(["Reading"],now:now+4) == nil && watch.change(["Reading this new line."],now:now+5) == nil &&
              watch.change(["Reading this new line."],now:now+7) == "Reading this new line." &&
              watch.change(["Reading this new line."],now:now+9) == nil,"streamed floating text settles once")
        if !AXIsProcessTrusted() {
            check(SkydiveFollower().poll().needsAccess,"untrusted Accessibility path fails closed without prompt")
        }
    }

    @MainActor static func shortcuts(_ defaults:UserDefaults) throws {
        func key(_ code:Int, _ modifiers:NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with:.keyDown, location:.zero, modifierFlags:modifiers, timestamp:0,
                windowNumber:0, context:nil, characters:"",charactersIgnoringModifiers:"",
                isARepeat:false,keyCode:UInt16(code))!
        }
        check(Shortcuts.load(from:defaults) == .standard, "first launch retains the original shortcut pair")
        check(Shortcuts.presets.count == 3 && Shortcuts.presets.allSatisfy { $0.validationError == nil },
              "all original presets available")
        let recorder = ShortcutRecorder(.standard)
        recorder.begin(.quick)
        recorder.receive(key(kVK_ANSI_G,[]))
        check(recorder.error != nil && recorder.draft == .standard, "plain typing cannot become a global shortcut")
        recorder.receive(key(kVK_ANSI_G,[.shift]))
        check(recorder.error != nil && recorder.recording == .quick,"Shift alone is insufficient")
        recorder.receive(key(kVK_ANSI_Q,[.command]))
        check(recorder.error != nil && recorder.draft == .standard, "common Mac key equivalent protected")
        recorder.receive(key(kVK_Escape,[]))
        check(recorder.recording == nil && recorder.draft == .standard, "Escape cancels recording")
        let flags = controlKey | optionKey | shiftKey | cmdKey
        let modifiers:NSEvent.ModifierFlags = [.control,.option,.shift,.command]
        let first = KeyChord(kVK_ANSI_G,flags), second = KeyChord(kVK_ANSI_K,flags)
        let extra = KeyChord(kVK_ANSI_B,flags), blocked = KeyChord(kVK_ANSI_J,flags)
        recorder.begin(.quick)
        recorder.receive(key(kVK_ANSI_G,modifiers))
        check(recorder.recording == nil && recorder.draft.quick == first && first.label.hasPrefix("⌃⌥⇧⌘")
              && first.spoken.contains("Command"), "recorded physical key, modifiers and prompt text")
        recorder.begin(.stop)
        recorder.receive(key(kVK_ANSI_G,modifiers))
        check(recorder.draft.validationError != nil, "duplicate actions rejected")
        recorder.set(.stop,to:nil)
        check(recorder.draft.stop == nil && recorder.draft.quick == first, "Stop may be disabled separately")
        recorder.begin(.stop)
        recorder.receive(key(kVK_ANSI_K,modifiers))
        let pair = Shortcuts(quick:first,stop:second)
        check(recorder.draft == pair && recorder.error == nil, "independent Stop shortcut recorded")
        let owner = HotKeys()
        check(owner.apply(Shortcuts(quick:blocked,stop:nil)) == nil, "temporary conflicting global shortcut registered")
        let reader = Reader(defaults:defaults)
        check(reader.choose(pair) == nil, "custom global shortcuts registered")
        check(Reader(defaults:defaults).shortcuts == pair, "saved pair restored on next initialization")
        let busy = Shortcuts(quick:extra,stop:blocked)
        check(reader.choose(busy) != nil && reader.shortcuts == pair && Shortcuts.load(from:defaults) == pair,
              "failed second binding preserves active and saved selections")
        let verifier = HotKeys()
        check(verifier.apply(Shortcuts(quick:extra,stop:nil)) == nil,
              "failed edit releases its temporary registration")
        check(verifier.apply(Shortcuts(quick:first,stop:nil)) != nil &&
              verifier.apply(Shortcuts(quick:second,stop:nil)) != nil, "both previous keys still reserved")
        verifier.apply(.off)
        let swapped = Shortcuts(quick:second,stop:first)
        check(reader.choose(swapped) == nil && reader.shortcuts == swapped, "shortcut actions can swap keys")
        check(reader.choose(.off) == nil && Reader(defaults:defaults).shortcuts == .off &&
              verifier.apply(pair) == nil, "Off releases keys and survives a restart")
        verifier.apply(.off)
        busy.save(to:defaults)
        let restarted = Reader(defaults:defaults)
        restarted.restoreShortcuts()
        check(restarted.shortcuts.quick == extra && restarted.shortcuts.stop == nil && restarted.shortcutError != nil
              && Shortcuts.load(from:defaults) == busy, "startup conflict keeps available action without losing the saved pair")
        owner.apply(.off)
        restarted.choose(.off)
        check(restarted.choose(busy) == nil && restarted.shortcutError == nil, "released shortcut can be reclaimed")
        restarted.choose(.off)
        Shortcuts.standard.save(to:defaults)
    }

    @MainActor static func interface() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let suite = "io.github.bhbmaster.SkydiveReader.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        try shortcuts(defaults)
        let quick = QuickEntry()
        quick.stopKey = Shortcuts.standard.stop
        try quick.preview()
        print("PASS — hidden Quick Read panel accepts editor focus")
        var input = [String]()
        var stops = 0
        quick.submit = { input.append($0) }
        quick.stop = { stops += 1 }
        check(quick.exercise("  First\nline  ",code:kVK_Return) && quick.exercise("Second",code:kVK_Return)
               && input == ["First\nline","Second"],"Return submits twice and clears both times")
        check(quick.exercise("Cancel this",code:kVK_Escape) && input.count==2 && stops==1,"Escape cancels and stops")
        let model = Reader(defaults:defaults)
        let help = NSHostingView(rootView:ReaderHelp(reader:model))
        let helpWindow = NSWindow(contentRect:NSRect(origin:.zero,size:help.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
        helpWindow.contentView = help
        helpWindow.setContentSize(help.fittingSize)
        help.layoutSubtreeIfNeeded()
        if let rep = help.bitmapImageRepForCachingDisplay(in:help.bounds) {
            help.cacheDisplay(in:help.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/help.png"))
        }
        check(!helpWindow.isVisible && help.bounds.height < 600, "help guide fits the Reader window")
        let sheet = NSHostingView(rootView:ShortcutEditor(reader:model))
        let screen = NSWindow(contentRect:NSRect(origin:.zero,size:sheet.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
        screen.contentView = sheet
        screen.setContentSize(sheet.fittingSize)
        sheet.layoutSubtreeIfNeeded()
        if let rep = sheet.bitmapImageRepForCachingDisplay(in:sheet.bounds) {
            sheet.cacheDisplay(in:sheet.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/shortcuts.png"))
        }
        check(!screen.isVisible && sheet.bounds.width > 0, "shortcut editor renders offscreen")
        model.status = "Following Codex voice chat"
        let view = NSHostingView(rootView: ReaderView(reader:model,speech:model.speech,hide:{}).padding(.top,16))
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:view.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        if let rep = view.bitmapImageRepForCachingDisplay(in:bounds) {
            view.cacheDisplay(in:bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/preview.png"))
            print("Offscreen panel size",bounds.size)
        }
        check(!window.isVisible,"offscreen panel stayed hidden")
        for name in ["Kokoro-3","Mac"] {
            let wav = URL(fileURLWithPath:"Tests/Samples/"+name+".wav")
            let player = try AVAudioPlayer(contentsOf:wav)
            player.enableRate=true
            player.rate=1.25
            check(player.duration>1 && player.rate == 1.25 && !player.isPlaying,"player accepts "+name+" and speed, never started")
        }
    }

    @MainActor static func playback() async throws {
        var players = [SilentPlayer]()
        let app = URL(fileURLWithPath: ProcessInfo.processInfo.environment["READER_BUNDLE"] ?? "Skydive Reader.app").standardizedFileURL
        let speech = Speech(engine:NeuralVoice(bundle:app)) { data in
            guard data.starts(with:"RIFF".utf8) else { throw CocoaError(.fileReadCorruptFile) }
            let sink = SilentPlayer()
            players.append(sink)
            return sink
        }
        func waitForPlayer(_ count:Int) async throws {
            for _ in 1...400 {
                if players.count >= count { return }
                try await Task.sleep(nanoseconds:50_000_000)
            }
            check(false,"synthesis reached the silent player")
        }
        let quick = QuickEntry()
        quick.submit = { speech.submit($0, direct:true) }
        check(quick.exercise("The sky is clear.",code:kVK_Return) && speech.busy,"Quick Read enters the real render queue")
        try await waitForPlayer(1)
        check(speech.speaking && players[0].playing && speech.notice.isEmpty,"Kokoro reaches a silent test output")
        speech.togglePause()
        check(speech.paused && !players[0].playing,"pause")
        speech.speed = 1.25
        speech.togglePause()
        check(!speech.paused && players[0].playing && players[0].rate == 1.25,"resume and speed")
        speech.submit("The sky is clear.")
        speech.finished(players[0],success:true)
        check(!speech.busy,"same reply from auto-read is ignored")
        speech.repeatLast()
        try await waitForPlayer(2)
        check(players[1].playing,"repeat last")
        speech.stop()
        check(players[1].stopped && !speech.busy && !speech.last.isEmpty,"stop retains repeat text")
        speech.submit("A sunny morning.")
        speech.togglePause()
        speech.stop(clear:true)
        try await Task.sleep(nanoseconds:1_800_000_000)
        check(players.count==2 && !speech.busy && speech.last.isEmpty,"stale synthesis discarded after stop")
        let backup = Speech(engine:NeuralVoice(bundle:app.appendingPathComponent("missing"))) { _ in
            let sink = SilentPlayer(); players.append(sink); return sink
        }
        backup.submit("A clear morning.")
        try await waitForPlayer(3)
        check(players[2].playing && !backup.notice.isEmpty,"missing Kokoro triggers real Apple render with a silent test output")
        backup.stop()
        speech.voice = .bella
        speech.testVoice()
        check(speech.testing && speech.busy && speech.last.isEmpty, "voice test starts without a conversation")
        try await waitForPlayer(4)
        check(players[3].playing && players[3].rate == 1.25 && speech.notice.isEmpty,
              "voice sample uses Kokoro at the selected speed")
        speech.finished(players[3],success:true)
        check(!speech.testing && !speech.busy && speech.last.isEmpty, "completed test leaves Last reply empty")
        speech.testVoice()
        try await waitForPlayer(5)
        speech.submit("A real reply arrives.")
        check(players[4].stopped && !speech.testing && speech.last == "A real reply arrives.",
              "repeated test bypasses deduplication and yields to a new reply")
        try await waitForPlayer(6)
        speech.testVoice()
        check(!speech.testing && players[5].playing && !players[5].stopped, "test cannot interrupt a real reply")
        speech.finished(players[5],success:true)
        speech.voice = .mac
        speech.testVoice()
        try await waitForPlayer(7)
        check(players[6].playing && speech.testing && speech.notice.isEmpty, "Mac voice test reaches silent output")
        speech.stop()
        check(players[6].stopped && !speech.testing && speech.last == "A real reply arrives.",
              "Stop test preserves the last real reply")
        speech.repeatLast()
        try await waitForPlayer(8)
        check(players[7].playing && !speech.testing && speech.last == "A real reply arrives.", "Repeat still targets the real reply")
        speech.stop()
        backup.testVoice()
        try await waitForPlayer(9)
        check(players[8].playing && backup.testing && backup.notice.contains("Mac voice"),
              "voice test clearly identifies the fallback when Kokoro is unavailable")
        backup.stop()
    }

    @MainActor static func main() async throws {
        try sessions()
        filters()
        try interface()
        try await playback()
    }
}
