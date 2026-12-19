import Foundation

typealias Object = [String:Any]

struct WrittenReply {
    let text: String
    let inline: Bool

    static func parse(_ record: Object) -> WrittenReply? {
        guard record["type"] as? String == "response_item",
              let p = record["payload"] as? Object,
              p["type"] as? String == "message",
              p["role"] as? String == "assistant",
              let phase = p["phase"] as? String, ["commentary", "final_answer"].contains(phase),
              (p["status"] as? String ?? "completed") == "completed",
              (p["recipient"] as? String ?? "all") == "all",
              let items = p["content"] as? [Object], !items.isEmpty,
              items.allSatisfy({ $0["type"] as? String == "output_text" })
        else { return nil }
        var text = items.compactMap { $0["text"] as? String }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let marker = "::codex-realtime-inline{}"
        let inline = text.hasPrefix(marker + "\n") || text.hasPrefix(marker + "\r\n")
        if inline { text = text.dropFirst(marker.count).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !text.isEmpty, !text.hasPrefix("::"), !text.hasPrefix("<"), !text.hasPrefix("[STATUS]"),
              !text.hasPrefix("[COMPLETE]"), !text.hasPrefix("[INTERNAL]") else { return nil }
        return WrittenReply(text: text, inline: inline)
    }
}

// Owned exclusively by the polling queue. The initial scan reads only lifecycle
// records. At EOF, discard even a half-written line that predates attachment.
final class Rollout {
    private let url: URL
    private var identity: UInt64?
    private var offset: UInt64 = 0
    private var pending = Data()
    private var skipping = false
    private var known = Set<String>()
    private var voiceID: String?
    private(set) var activity: Date?
    private(set) var valid = true
    private static let realtime = Data("realtime_item".utf8)
    private static let meta = Data("session_meta".utf8)
    private static let response = Data("response_item".utf8)
    private static let datetime: ISO8601DateFormatter = {
        let d = ISO8601DateFormatter()
        d.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return d
    }()

    init(_ url: URL) { self.url = url }

    private func process(_ line: Data, baseline: Bool, since: Date) -> WrittenReply? {
        guard line.range(of: Self.realtime) != nil || line.range(of: Self.meta) != nil ||
              (!baseline && voiceID != nil && line.range(of: Self.response) != nil),
              let obj = try? JSONSerialization.jsonObject(with: line) as? Object,
              let type = obj["type"] as? String, let p = obj["payload"] as? Object else { return nil }
        if type == "session_meta" {
            if p["source"] is Object || p["forked_from_id"] != nil ||
                (p["id"] as? String).map({ !url.lastPathComponent.hasSuffix($0 + ".jsonl") }) == true {
                valid = false
                activity = nil
            }
            return nil
        }
        guard valid else { return nil }
        let stamp = (obj["timestamp"] as? String).flatMap { Self.datetime.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
        if type == "realtime_item", let kind = p["type"] as? String {
            let id = p["realtime_session_id"] as? String
            switch kind {
            case "realtime_session_started", "transcript_segment":
                guard let id, let stamp, !id.isEmpty else { return nil }
                if id != voiceID { known.removeAll() }
                voiceID = id
                activity = stamp
            case "realtime_session_ended", "realtime_session_closed", "realtime_session_stopped",
                 "realtime_session_failed", "realtime_session_finished", "realtime_session_disconnected":
                if id == nil || voiceID == id { voiceID = nil; activity = nil }
            default: break
            }
            return nil
        }
        guard !baseline, voiceID != nil, let stamp, stamp >= since, let reply = WrittenReply.parse(obj) else { return nil }
        let id = p["id"] as? String ?? "\(stamp.timeIntervalSince1970)-\(reply.text.hashValue)"
        guard known.insert(id).inserted else { return nil }
        return reply
    }

    func poll(baseline: Bool, since: Date) throws -> [WrittenReply] {
        guard valid else { return [] }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let inode = attrs[.systemFileNumber] as? UInt64,
              let size = attrs[.size] as? UInt64 else { throw CocoaError(.fileReadUnknown) }
        let reset = (identity != nil && inode != identity) || size < offset
        if reset {
            activity = nil; voiceID = nil; offset = 0; pending.removeAll(); skipping = false
        }
        identity = inode
        guard size > offset else { return [] }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try file.seek(toOffset: offset)
        let ignore = baseline || reset
        var replies = [WrittenReply]()
        while offset < size, let block = try file.read(upToCount: Int(min(256 * 1024, size - offset))), !block.isEmpty {
            offset += UInt64(block.count)
            var rest = block[...]
            while !rest.isEmpty {
                let end = rest.firstIndex(of: 10) ?? rest.endIndex
                if !skipping && pending.count + rest.distance(from: rest.startIndex, to: end) <= 2_097_152 {
                    pending.append(rest[..<end])
                } else { skipping = true }
                guard end != rest.endIndex else { break }
                if !skipping, let reply = process(pending, baseline: ignore, since: since) { replies.append(reply) }
                pending.removeAll(keepingCapacity: true)
                skipping = false
                rest = rest[rest.index(after: end)...]
            }
        }
        if ignore && !pending.isEmpty { skipping = true; pending.removeAll() }
        return replies
    }
}

struct Update {
    var status: String
    var replies: [String] = []
    var changed = false
    var needsAccess = false
}

final class SessionFollower {
    private let root: URL
    private let since: Date
    private var files: [URL:Rollout] = [:]
    private(set) var followed: URL?
    private var starting = true
    private var latestActivity = Date.distantPast

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions"),
         since: Date = Date()) {
        self.root = root
        self.since = since
    }

    // Inspect recent dated directories only. Stick to one voice session. A newer
    // explicit voice event can switch it, an unrelated file write never can.
    func poll(extended: Bool, now: Date = Date()) -> Update {
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: root.path) else { return Update(status: "No local Codex sessions found") }
        var candidates = Set(files.keys)
        for day in [0, -1] {
            let date = Calendar.current.date(byAdding: .day, value: day, to: now) ?? now
            let c = Calendar.current.dateComponents([.year,.month,.day], from: date)
            let dir = root.appendingPathComponent(String(format:"%04d/%02d/%02d", c.year!,c.month!,c.day!))
            guard let list = try? manager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]) else { continue }
            for file in list where file.lastPathComponent.hasPrefix("rollout-") && file.pathExtension == "jsonl" {
                guard let attrs = try? file.resourceValues(forKeys: [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]),
                      attrs.isRegularFile == true, attrs.isSymbolicLink != true,
                      let modified = attrs.contentModificationDate, now.timeIntervalSince(modified) < 6 * 3600 else { continue }
                candidates.insert(file)
            }
        }
        var messages = [URL:[WrittenReply]]()
        var newest: (URL,Date)?
        for url in candidates {
            let reader = files[url] ?? Rollout(url)
            files[url] = reader
            do {
                messages[url] = try reader.poll(baseline: starting, since: since)
                if let date = reader.activity, now.timeIntervalSince(date) < 6 * 3600,
                   now.timeIntervalSince(date) >= -15,
                   (url == followed || starting || (date >= since && date > latestActivity)),
                   date > (newest?.1 ?? .distantPast) {
                    newest = (url,date)
                }
            } catch { files.removeValue(forKey: url) }
        }
        starting = false
        let previous = followed
        followed = newest?.0
        if let latest = newest?.1 { latestActivity = max(latestActivity, latest) }
        // Only a switch to another voice chat interrupts speech. When the followed
        // chat ends, finish reading it, including a reply written just before the end.
        let changed = previous != nil && followed != nil && previous != followed
        let source = followed ?? previous
        let accepted = source.map { (messages[$0] ?? []).filter { $0.inline || extended } } ?? []
        guard followed != nil else {
            return Update(status: "Waiting for a Codex voice chat", replies: accepted.map(\.text))
        }
        return Update(status: "Following Codex voice chat", replies: accepted.map(\.text), changed: changed)
    }
}
