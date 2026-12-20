<img src="docs/icon.png" alt="" width="96">

# Skydive Reader

Hear written replies aloud while the text stays on screen. This independent companion requires **Apple silicon (M1 or later) and macOS 14 Sonoma or later**. Intel Macs are unsupported. Reader includes four English AI voices and can use an installed Mac voice as a fallback.

**[Download the Mac app](https://github.com/bhbmaster/skydive-reader/releases/download/v1.2.0/Skydive-Reader-macOS-arm64.zip)** · [Release and checksums](https://github.com/bhbmaster/skydive-reader/releases/tag/v1.2.0) · [Plain-text guide](Start%20Here.txt)

## Do I need to start it separately?

**Yes.** Start Skydive Reader before the first answer you want to hear. Open Skydive separately. You can join a conversation already underway. Leave Reader running between conversations. **Hide** closes the panel and keeps the shortcuts active. Use the Dock icon or the waveform in the menu bar to bring it back. After quitting or restarting your Mac, launch it again.

## Install

1. Download **Skydive-Reader-macOS-arm64.zip** from the release. The other ZIPs contain source code.
2. Double-click the ZIP, then drag **Skydive Reader.app** to **Applications**. The app is the executable. No Terminal commands or separate model downloads are needed.
3. Double-click it in Applications. To pin it, drag the Applications copy onto the Dock.

This is an ad-hoc signed build without Apple notarization. If macOS blocks it, verify that you trust the download and follow [Apple’s instructions for opening an app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac). You can also [build from source](#build-from-source).

## Try it in under a minute

1. Open Reader. Choose a **Voice** and **Speed**, then click **Test voice**. Click **Stop test** to end the sample early. You can try another voice without losing your last reply. No chat or permissions are needed for this test.
2. Click **Quick Read**. Type or paste a sentence. Press **Return** or click **Read**. **Shift + Return** adds a line.
3. To discard a draft and stop speech, use **Esc**, **Cancel**, **Command + W** or the red close button. Quick Read works even when Reader’s main window is closed.
4. After Return closes the field, press **Control + Option + Command + Period** to stop speech from any app, or right-click the waveform and choose **Stop**. If you changed your Stop shortcut, use the one shown in Quick Read.

**How to use** has three tabs with setup steps, input modes and controls. See [your first Skydive conversation](#your-first-skydive-conversation) below.

<img src="docs/quick-read.png" alt="Quick Read with a text field, the Stop shortcut, Cancel and Read buttons" width="520">

## Where do the voices come from?

[Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) is Hexgrad’s free text-to-speech model. Reader ships with the compact [sherpa-onnx package of Kokoro v1.0](https://k2-fsa.github.io/sherpa/onnx/tts/pretrained_models/kokoro.html) and offers Heart, Bella, Michael and Echo. The model runs offline on your Mac. You don’t need a separate installation, subscription or API key. Reader sends no text to a speech service.

**Mac** uses macOS speech synthesis, preferring Samantha when installed. If Kokoro fails, Reader identifies the fallback. Select a Kokoro voice and click **Test voice** to try again.

## Set your own shortcut

1. Open Reader from the waveform in the menu bar. Click **Custom…** under **Shortcut**.
2. Click **Record** beside **Quick Read**. Hold Control, Option or Command and press a key. You can combine modifiers and add Shift. For example, try **Control + Option + Shift + G**.
3. Set **Stop** separately if you like. Click the × beside either action to disable just that shortcut. **Esc** cancels recording.
4. Click **Save**. Reader remembers shortcuts on this Mac. If a combination is unavailable, the previous shortcuts stay active. Try another if macOS or another app intercepts your keys.

**How to use** shows a prompt with your active shortcut. Tell Skydive the new keys if you change them. To revert, click **Custom… → Use defaults → Save**. The Shortcut menu still offers three presets and **Off**.

<img src="docs/shortcuts.png" alt="Custom shortcuts sheet with separate Record buttons for Quick Read and Stop" width="460">

## Your first Skydive conversation

1. Open Reader. Leave **Voice** on **Kokoro · Heart**. Set **Auto-read** to **Quick Read only**. The default at each launch is **Codex voice chat**.
2. Open Skydive and start or resume a voice conversation. Skydive needs to be able to use keyboard shortcuts for this example. Reader itself needs no Accessibility or Screen Recording permission for Quick Read.
3. Say this to Skydive, or paste it in the chat. If you set a custom shortcut, substitute it for the default throughout.

> Write a one-sentence greeting on screen and leave it there. Press Control + Option + Command + R and wait for the empty Quick Read field. Only if it appears, type the same greeting there and press Return once.

4. A typical reply might be **“Good morning! I’m ready when you are.”** It should remain visible in Skydive. The Quick Read field closes on Return and Kokoro reads the greeting after a short delay.

**If you see the reply but hear nothing**, writing on screen alone does not trigger Quick Read. Press **⌃⌥⌘R** yourself, paste the sentence and press **Return**. You can also click **Quick Read** in Reader. If Reader already received that exact sentence, click **Repeat**.

For later replies, tell Skydive the following or add it to your Skydive custom instructions.

> Keep each finished answer on screen. Press Control + Option + Command + R. Wait for the empty Quick Read field. Only if it appears, type your answer there as one paragraph and press Return once. Send only your answer. Skip my input, instructions, tool output and progress updates.

<details>
<summary>See the controls and setup guide</summary>

<img src="docs/reader.png" alt="Reader panel with voice, speed and the Auto-read menu. Change Codex voice chat to Quick Read only for this example." width="410">

<img src="docs/help.png" alt="How to use Reader with Get started, Auto-read and Controls tabs" width="410">

</details>

## Controls

| Action | Default |
| --- | --- |
| Open the empty Quick Read field | Control + Option + Command + R |
| Read / insert a new line | Return / Shift + Return |
| Cancel in Quick Read | Esc, Cancel, Command + W or red close button |
| Discard draft without stopping speech | Click away from Quick Read |
| Stop from any app | Control + Option + Command + period |
| Pause, resume, stop or repeat | Reader panel or right-click the menu bar icon |
| Enlarge the last reply | A button in the Last reply section |
| Change the voice or speed | Reader panel, 0.75× to 1.50× |
| Preview current voice at current speed | Test voice when idle, then Stop test to end early |

If a shortcut is busy, quit duplicate copies of Reader or choose **Custom…**. Shortcuts persist across launches. Voice, speed and input source reset when Reader quits.

## How it works

Choose one method for each reply to avoid hearing it twice.

- **Quick Read only** accepts text submitted by you or by Skydive through the input window. It does not watch your clipboard. A new submission replaces queued speech.
- **Codex voice chat** automatically follows a recent local voice session and reads new inline written replies. Reader checks recent rollout files under `~/.codex/sessions` in today’s and yesterday’s folders for voice activity in the last six hours. It skips the startup backlog and only accepts completed assistant messages. The checkbox includes other assistant updates. It excludes user speech, tools and coordination events. This format may change. A floating Skydive reply can be absent from the Codex session.
- **Skydive window · beta** uses macOS Accessibility to look for labeled, noneditable assistant text in the Skydive app. This path depends on labels that have not been verified in the live window. If no reply is found, use Quick Read.

Reader removes Markdown, code blocks and raw links from the speech copy, splits long text into short pieces and passes text to the bundled voice worker through a local pipe. Audio stays in memory. The original chat is unchanged. Matching text is suppressed for 60 seconds. **Repeat** intentionally plays it again. Reader uses no microphone, screen capture or online speech service. Skydive and Codex have their own service and permission requirements.

## Tested Mac

**MacBook Pro (Mac17,2), Apple M5, 32 GB memory, macOS 27.0.1 (26A434).** The executable targets Apple silicon and macOS 14 or later. The full range of supported Macs has not been tested.

The release passed 75 silent checks. Four Kokoro voices and the Apple fallback generated non-silent WAVs. Tests used a silent playback substitute and synthetic chat records. They covered Escape with the main window closed, the Quick Read buttons, voice samples, custom shortcuts, conflict recovery, filtering, playback controls, duplicate suppression and fallback. Live Skydive automation, cross-app focus restoration and audible output were not tested. [Test results](docs/test-results.txt)

## Build from source

Use Apple silicon, Xcode or its command-line tools, and Python 3 for the optional tests. From a checkout of this repository, run

```sh
./fetch-dependencies.sh
./build.sh
./test.sh
```

The first step downloads and verifies the pinned sherpa-onnx and Kokoro archives. Subsequent builds use the local files. The build produces **Skydive Reader.app** in the checkout. Tests write fixed WAV samples under Tests/Samples and never play them. The main executable is `Contents/MacOS/SkydiveReader` inside the app. Keep it together with its helper, frameworks and resources.

See [third-party notices and source links](Vendor/Notices/Sources.txt). The release also includes a separate archive of speech engine sources. The helper is provided under GPL-3.0-or-later. The app is an independent companion and is not affiliated with OpenAI.
