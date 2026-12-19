import AppKit
import ApplicationServices

enum ReplyLabel {
    // Test the accessibility metadata only, never a substring of a visible message.
    static func identifiesReply(_ raw: String) -> Bool {
        let key = raw.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        return ["assistanttext","assistantmessage","assistantreply","assistantresponse","assistantoutput",
                "chatgptreply","chatgptresponse","chatgptmessage","skydivereply","skydiveresponse",
                "skydiveassistanttext","skydiveassistantmessage","skydiveassistantreply",
                "skydiveassistantresponse","skydiveassistantoutput"].contains(key)
    }
}

// Baseline every label present at attach time. Wait for streaming changes to
// settle, then read only the new suffix if the text later grows in place.
struct FloatingUpdates {
    private var before: Set<String> = []
    private var first = true
    private var pending: (String, Date)?
    private var committed: String?

    mutating func change(_ visible: [String], now: Date = Date()) -> String? {
        let unique = Set(visible.filter { !$0.isEmpty })
        defer { before = unique; first = false }
        if first { return nil }
        if let (candidate, _) = pending, !unique.contains(candidate) { pending = nil }
        let added = unique.subtracting(before)
        if added.count == 1, let value = added.first {
            pending = (value, now)
        } else if added.count > 1 {
            pending = nil
        }
        guard let (value, start) = pending, now.timeIntervalSince(start) >= 1.1 else { return nil }
        pending = nil
        defer { committed = value }
        if let old = committed, old.count > 15, value.hasPrefix(old) {
            return String(value.dropFirst(old.count))
        }
        return value
    }
}

final class SkydiveFollower {
    static let bundleID = "com.openai.sky.dive"
    private var pid: pid_t?
    private var updates = FloatingUpdates()
    private var baselineNeeded = true
    private var seen = false

    private func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static let names = ["AXRole","AXHidden","AXMinimized","AXIdentifier","AXDescription",
                                "AXValue","AXVisibleChildren","AXChildren"]

    // One round trip per node instead of up to eight. Missing attributes come back as errors and read as nil.
    private func attributes(_ element: AXUIElement) -> [String: AnyObject] {
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, Self.names as CFArray, [], &raw) == .success,
              let values = raw as? [AnyObject], values.count == Self.names.count else { return [:] }
        var result = [String: AnyObject]()
        for (name, value) in zip(Self.names, values) where CFGetTypeID(value) != AXValueGetTypeID() {
            result[name] = value
        }
        return result
    }

    private func replies(_ node: AXUIElement, depth: Int, left: inout Int, tagged: Bool = false) -> [String] {
        guard depth < 14, left > 0 else { return [] }
        left -= 1
        let info = attributes(node)
        let role = info["AXRole"] as? String ?? ""
        guard ["AXWindow","AXGroup","AXSplitGroup","AXScrollArea","AXStaticText"].contains(role),
              info["AXHidden"] as? Bool != true,
              info["AXMinimized"] as? Bool != true else { return [] }
        let identifier = info["AXIdentifier"] as? String ?? ""
        if identifier.range(of: "(input|user|prompt|editor|draft|composerfield|reasoning|toolbar|history|sidebar|transcript|debug|instruction|settings)", options: [.regularExpression,.caseInsensitive]) != nil {
            return []
        }
        let marked = tagged || ReplyLabel.identifiesReply(identifier)
            || ReplyLabel.identifiesReply(info["AXDescription"] as? String ?? "")
        if role == "AXStaticText" {
            guard marked else { return [] }
            let value = (info["AXValue"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.count < 65_536 else { return [] }
            return [value]
        }
        let children = (info["AXVisibleChildren"] ?? info["AXChildren"]) as? [AXUIElement] ?? []
        let parts = children.prefix(80).flatMap { replies($0, depth: depth + 1, left: &left, tagged: marked) }
        return marked && !parts.isEmpty ? [parts.joined(separator:"\n")] : parts
    }

    func poll() -> Update {
        guard AXIsProcessTrusted() else {
            baselineNeeded = true
            return Update(status: "Allow Accessibility to look for replies", needsAccess: true)
        }
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first,
              !running.isTerminated, !running.isHidden else {
            baselineNeeded = true
            return Update(status: "Waiting for Skydive to appear")
        }
        let id = running.processIdentifier
        let target = AXUIElementCreateApplication(id)
        AXUIElementSetMessagingTimeout(target, 0.20)
        guard let windows = attribute(target, "AXWindows") as? [AXUIElement] else {
            return Update(status: "Skydive window unavailable. Try Quick Read.")
        }
        let changed = pid != nil && id != pid
        if changed || baselineNeeded {
            updates = FloatingUpdates()
            seen = false
            baselineNeeded = false
        }
        pid = id
        var budget = 240
        let values = windows.prefix(8).flatMap { replies($0, depth: 0, left: &budget) }
        if !values.isEmpty { seen = true }
        let output = updates.change(values)
        return Update(status: seen ? "Following labeled Skydive replies" : "No labeled reply found. Try Quick Read.",
                      replies: output.map { [$0] } ?? [], changed: changed)
    }
}
