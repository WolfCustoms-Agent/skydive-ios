import Foundation
import CoreFoundation
import CoreGraphics
import CellUse

struct GlideCursor {
    let width: Int
    let height: Int
    var x: Double?
    var y: Double?
    private(set) var dragStart: CGPoint?

    var isVerticalDrag: Bool {
        guard let start = dragStart, let x, let y else { return false }
        return abs(y - start.y) > abs(x - start.x)
    }

    // The listening surface has no remote tap targets. Only a navigation
    // request may leave it. Keep all text and touch input outside the app.
    static func permitsCommand(_ command: [String:Any], outsideApp: Bool) -> Bool {
        if outsideApp || requestsHome(command) { return true }
        switch command["type"] as? String {
        case "computer.inspect", "computer.wait", "computer.sleep": return true
        default: return false
        }
    }

    static func requestsHome(_ command: [String:Any]) -> Bool {
        guard command["modifiers"] == nil || (command["modifiers"] as? [Any])?.isEmpty == true else { return false }
        switch command["type"] as? String {
        case "computer.press": return (command["key"] as? String)?.lowercased() == "home"
        case "computer.hotkey":
            let keys = command["keys"] as? [String]
            guard keys == nil || keys?.count == 1 else { return false }
            let name = (command["name"] as? String ?? keys?.first ?? "").lowercased()
            return name == "home" || name == "show_desktop"
        default: return false
        }
    }

    // A desktop drag can span several server messages, including a long hold
    // without movement. Keep a physical contact down across those messages.
    mutating func contact(_ command: [String:Any]) throws -> [PhoneInputEvent]? {
        let kind = command["type"] as? String
        let invalid = GlideError("Invalid touch sequence.")
        func point(_ x: Double?, _ y: Double?) throws -> CGPoint {
            guard let x, let y, (0...1).contains(x/Double(width)),
                  (0.055...0.95).contains(y/Double(height)) else { throw invalid }
            return CGPoint(x:x/Double(width),y:y/Double(height))
        }
        if dragStart == nil {
            if kind == "computer.release" { throw invalid }
            guard kind == "computer.drag" || kind == "computer.hold",
                  command["to"] == nil, command["x"] == nil, command["y"] == nil else { return nil }
            _ = try decode(command)
            let p = try point(x,y)
            return [.touch(x:p.x,y:p.y,phase:.began)]
        }
        switch kind {
        case "computer.move":
            let a = try point(x,y)
            _ = try decode(command)
            let b = try point(x,y)
            let count = min(12,max(1,Int(ceil(hypot(b.x-a.x,b.y-a.y)*22))))
            let slowFinish = isVerticalDrag
            return (1...count).map { i in
                let t = Double(i)/Double(count)
                let f = slowFinish ? t * (2 - t) : t
                return .touch(x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f,phase:.moved)
            }
        case "computer.release":
            let p = try point(x,y)
            dragStart = nil
            return [.touch(x:p.x,y:p.y,phase:.ended)]
        case "computer.wait","computer.sleep","computer.inspect": return nil
        default: throw invalid
        }
    }

    private func swipe(_ from: CGPoint, _ to: CGPoint) throws -> PhoneAction {
        let action = PhoneAction.swipe(fromX:from.x/Double(width),fromY:from.y/Double(height),
            toX:to.x/Double(width),toY:to.y/Double(height),duration:0.35)
        guard action.inputValidationError == nil,
              min(from.y,to.y) >= Double(height)*0.055, max(from.y,to.y) <= Double(height)*0.95 else {
            throw GlideError("Swipe outside app area.")
        }
        return action
    }

    mutating func decode(_ command: [String:Any]) throws -> PhoneAction? {
        let invalid = GlideError("Unsupported control request")
        func axis(_ value: Any?, _ previous: Double?, _ limit: Int) throws -> Double? {
            guard let value else { return previous }
            let axis = value as? [String:Any]
            var n = value as? Double ?? axis?["absolute"] as? Double
            if let delta = axis?["relative"] as? Double, let previous { n = previous + delta }
            guard let n, n.isFinite, n >= 0, n < Double(limit) else { throw invalid }
            return n
        }
        guard (command["modifiers"] as? [Any] ?? []).isEmpty else { throw invalid }
        switch command["type"] as? String {
        case "computer.move","computer.click":
            let a = try axis(command["x"],x,width)
            let b = try axis(command["y"],y,height)
            x = a; y = b
            if command["type"] as? String == "computer.move" { return nil }
            guard let a, let b, (command["button"] as? String ?? "left") == "left",
                  ((command["count"] ?? command["clicks"]) as? Int ?? 1) == 1,
                  (0.055...0.95).contains(b/Double(height)) else { throw invalid }
            return .tap(x:a/Double(width),y:b/Double(height))
        case "computer.drag","computer.hold":
            let button = (command["button"] ?? command["key"]) as? String
            guard button == "left" || (button == nil && command["type"] as? String == "computer.drag") else { throw invalid }
            let from = command["from"] as? [String:Any]
            guard let a = try axis(from?["x"],x,width), let b = try axis(from?["y"],y,height) else { throw invalid }
            let start = CGPoint(x:a,y:b)
            let end = command["to"] as? [String:Any] ?? command
            if end["x"] == nil && end["y"] == nil {
                dragStart = start; x = a; y = b
                return nil
            }
            dragStart = nil
            guard let c = try axis(end["x"],a,width), let d = try axis(end["y"],b,height) else { throw invalid }
            let action = try swipe(start,CGPoint(x:c,y:d))
            x = c; y = d
            return action
        case "computer.scroll":
            let dx = (command["dx"] ?? command["delta_x"]) as? Double ?? 0
            let vertical = (command["dy"] ?? command["delta_y"] ?? command["y"]) as? Double ?? 0
            guard dx.isFinite, vertical.isFinite else { throw invalid }
            if abs(dx) > abs(vertical) {
                let start = dx < 0 ? 0.8 : 0.2
                return .swipe(fromX:start,fromY:0.5,toX:1-start,toY:0.5,duration:0.35)
            }
            let dy = vertical
            // One bounded gesture per fresh screen. The list's content
            // displacement can differ from finger travel on iOS.
            guard dy != 0 else { throw invalid }
            let distance: Double
            switch abs(dy) {
            case ...3: distance = 0.08
            case ...12: distance = 0.25
            default: distance = 0.64
            }
            let start = 0.5 + (dy < 0 ? distance : -distance) / 2
            return .swipe(fromX:0.5,fromY:start,toX:0.5,toY:1-start,duration:distance < 0.4 ? 0.23 : 0.30)
        case "computer.hotkey":
            guard command["name"] as? String == "spotlight" else { throw invalid }
            // Spotlight gesture on the Home Screen.
            return .swipe(fromX:0.5,fromY:0.3,toX:0.5,toY:0.77,duration:0.3)
        case "computer.press":
            guard let value = command["character"] as? String, value.count == 1,
                  PhoneAction.typeText(value).inputValidationError == nil else { throw invalid }
            return .typeText(value)
        case "computer.text":
            guard !QuickLaunch.reserved(command) else { throw invalid }
            let action = PhoneAction.typeText(command["text"] as? String ?? "")
            guard action.inputValidationError == nil else { throw invalid }
            return action
        case "computer.release":
            defer { dragStart = nil }
            guard let start = dragStart, let x, let y else { return nil }
            return try swipe(start,CGPoint(x:x,y:y))
        default: throw invalid
        }
    }
}

// Keep the session alive while the target app changes orientation, the
// input service reattaches, or the display waits for a fresh frame.
enum GlideControlState: Equatable {
    case disconnected, paused, ready

    static func evaluate(sameDevice: Bool, channelOpen: Bool, background: Bool,
                         inputReady: Bool, freshFrame: Bool) -> Self {
        guard sameDevice, channelOpen else { return .disconnected }
        return background && inputReady && freshFrame ? .ready : .paused
    }
}

// Inspired by Mobile Dive's supervision of local controls. DeviceHub ties
// frames and HID to one session, so only that session is replaced. The
// WebRTC call and its command receipts survive. All times are monotonic.
struct LiveControlRecovery {
    enum Step { case wait, fence, retire, connect, restored, expired }
    private var lostAt: Double?
    private var nextAttempt = 0.0
    private var retryDelay = 2.0
    private var unreadySince: Double?
    var blocked: Bool { lostAt != nil }
    func needsHelp(at now: Double) -> Bool { lostAt.map { now - $0 >= 20 } ?? false }

    mutating func step(now: Double, attached: Bool, healthy: Bool, busy: Bool, route: @autoclosure () -> Bool) -> Step {
        if healthy && attached {
            guard blocked else { return .wait }
            self = Self()
            return .restored
        }
        guard let lostAt else {
            self.lostAt = now
            unreadySince = attached ? now : nil
            nextAttempt = now + 0.5
            return .fence
        }
        if now - lostAt >= 45 { return .expired }
        if !attached { unreadySince = nil }
        guard !busy else { return .wait }
        if attached {
            if unreadySince == nil { unreadySince = now }
            guard now - (unreadySince ?? now) >= 4 else { return .wait }
            unreadySince = nil
            return .retire
        }
        guard now >= nextAttempt else { return .wait }
        guard route() else {
            nextAttempt = now + 1
            return .wait
        }
        nextAttempt = now + retryDelay
        retryDelay = min(12, retryDelay * 2)
        return .connect
    }
}

// A screenshot can still be in flight when a swipe ends. Require the prior
// capture to have arrived after lift, and allow the page animation to settle.
// Reject commands already queued against the old view, even in the same batch.
struct NavigationFeedback {
    private(set) var pending: Date?
    private var publishedAt = -Double.infinity

    private(set) var vertical = false

    private(set) var tap = false
    private(set) var target: CGPoint?

    mutating func began(at lift: Date, vertical: Bool = false, tap: Bool = false, target: CGPoint? = nil) {
        self.target = target
        self.tap = tap
        pending = lift
        self.vertical = vertical
    }

    func canSample(previous: Date, frame: Date) -> Bool {
        guard let pending else { return true }
        if vertical || (tap && target != nil) {
            return frame > previous && frame.timeIntervalSince(pending) >= 0.12
        }
        return ready(previous:previous,frame:frame)
    }

    func ready(previous: Date, frame: Date, switchChanged: Bool = false) -> Bool {
        guard let pending else { return true }
        if tap, target != nil, switchChanged, frame > previous, frame.timeIntervalSince(pending) >= 0.12 { return true }
        let minimum = tap ? 0.12 : (vertical ? 0.24 : 0.35)
        return previous > pending && frame > previous && frame.timeIntervalSince(pending) >= minimum
    }

    mutating func published(at time: Double) {
        guard pending != nil else { return }
        pending = nil
        vertical = false
        tap = false
        target = nil
        publishedAt = time
    }

    func accepts(arrival: Double, kind: String?) -> Bool {
        switch kind {
        case "computer.inspect", "computer.sleep", "computer.wait": return true
        default: return pending == nil && arrival >= publishedAt
        }
    }
}

// Only match a unique lower composer hint. Focus and typing are separate turns.
enum MessageComposer {
    static let command = "[[skydive:focus-message]]"
    static let newCommand = "[[skydive:focus-new-message]]"
    struct Label: Sendable {
        let text: String
        let confidence: Float
        let box: CGRect  // Normalized, top left
    }
    static func target(_ labels: [Label]) -> CGPoint? {
        let names: Set<String> = ["imessage","text message","text message sms","text message rcs",
            "text message mms","message","type a message","write a message","aa"]
        var points = [CGPoint]()
        for label in labels where label.confidence >= 0.65 {
            let text = label.text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator:" ")
            let box = label.box
            guard names.contains(text), (0.075...0.72).contains(box.minX),
                  box.maxX < 0.86, (0.36...0.95).contains(box.midY),
                  (0.006...0.06).contains(box.height), box.width > 0 else { continue }
            if ["aa","message"].contains(text) && !(box.midY >= 0.81 || (0.44...0.68).contains(box.midY)) { continue }
            points.append(CGPoint(x:box.midX,y:box.midY))
        }
        return points.count == 1 ? points.first : nil
    }
}

// Asking arms one ordinary click only after a separate spoken answer.
struct VoicemailRequest {
    let point: CGPoint
    let transition: UUID
    let started: Double
    static let prefix = "[[skydive:ask-voicemail:"
    static let duration = 18.0
    static func parse(_ body: [String:Any], width: Int, height: Int, transition: UUID, now: Double) throws -> Self? {
        guard body["type"] as? String == "computer.text", let text = body["text"] as? String,
              text.hasPrefix(prefix) else { return nil }
        let invalid = GlideError("Invalid voicemail target.")
        let fields = text.dropFirst(prefix.count).dropLast(2).split(separator:":",omittingEmptySubsequences:false)
        guard text.hasSuffix("]]"), fields.count == 2, width > 0, height > 0,
              fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let x = Int(fields[0]), let y = Int(fields[1]),
              body["modifiers"] == nil || (body["modifiers"] as? [Any])?.isEmpty == true,
              body["keys"] == nil, body["key"] == nil else { throw invalid }
        let point = CGPoint(x:Double(x)/Double(width),y:Double(y)/Double(height))
        guard (0.03...0.97).contains(point.x), (0.12...0.95).contains(point.y) else { throw invalid }
        return Self(point:point,transition:transition,started:now)
    }
    static func affirmative(_ phrase: String) -> Bool {
        let words = phrase.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator:" ")
        return ["yes delete it","yes delete this voicemail","confirm delete voicemail",
                "yes delete this voice mail","confirm delete voice mail"].contains(words)
    }
    func accepts(_ action: PhoneAction?, transition: UUID, arrival: Double, now: Double,
                 voiceConfirmed: Bool, sameScreen: Bool) -> Bool {
        guard case let .tap(x,y) = action, voiceConfirmed, sameScreen,
              transition == self.transition, arrival >= started + 0.6, arrival <= now,
              now - started <= Self.duration else { return false }
        return abs(point.x - x) <= 0.018 && abs(point.y - y) <= 0.01
    }
}

// Draft controls are separate from normal typing, keyboard shortcuts and replies.
// Validate the entire payload before the first character reaches the phone.
enum DraftInput: Equatable {
    case focus, focusNew, write([PhoneAction]), select, backspace, enter

    // Normalize the two event forms without allowing arbitrary shortcuts,
    // repeated keys, or a second command hidden in a key event.
    private static func keyboard(_ body: [String:Any]) throws -> Self? {
        let invalid = GlideError("Unsupported keyboard edit.")
        let fields = ["key","name","keys","character"].filter { body[$0] != nil }
        guard fields.count == 1 else { throw invalid }
        if fields[0] == "character" { return nil }
        let raw: [String]
        if let keys = body["keys"] as? [String] { raw = keys }
        else if let key = (body["key"] ?? body["name"]) as? String { raw = [key] }
        else { throw invalid }
        let words = raw.map { $0.lowercased() }
        let command = ["cmd","command","meta","⌘"]
        let modifiers: [String]
        if let names = body["modifiers"] as? [String] { modifiers = names.map { $0.lowercased() } }
        else if let name = body["modifiers"] as? String { modifiers = [name.lowercased()] }
        else if body["modifiers"] == nil { modifiers = [] }
        else { throw invalid }
        let key: Self
        if words == ["a"], modifiers.count == 1, command.contains(modifiers[0]) {
            key = .select
        } else if words.count == 2, command.contains(words[0]), words[1] == "a", modifiers.isEmpty {
            key = .select
        } else {
            guard words.count == 1 else { throw invalid }
            switch words[0] {
            case "cmd+a","command+a","meta+a","⌘a","select_all","select all","selectall": key = .select
            case "backspace","deletebackward","⌫": key = .backspace
            case "enter","return","keypadenter","↵","⏎": key = .enter
            default: return nil
            }
            guard modifiers.isEmpty else { throw invalid }
        }
        guard body.keys.allSatisfy({ ["type","name","key","keys","modifiers","count","clicks"].contains($0) }),
              ["count","clicks"].allSatisfy({ field in
                  guard let value = body[field] else { return true }
                  guard let n = value as? NSNumber else { return false }
                  return CFGetTypeID(n) != CFBooleanGetTypeID() && n.doubleValue == 1
              })
        else { throw invalid }
        return key
    }

    static func parse(_ body: [String:Any]) throws -> Self? {
        let invalid = GlideError("Unsupported draft edit.")
        let kind = body["type"] as? String
        if kind == "computer.press" || kind == "computer.hotkey" { return try keyboard(body) }
        guard kind == "computer.text", let text = body["text"] as? String else { return nil }
        let prefix = "[[skydive:draft:"
        guard text.hasPrefix(prefix) || text == "[[skydive:select-draft]]" ||
              text == MessageComposer.command || text == MessageComposer.newCommand else { return nil }
        guard body["modifiers"] == nil || (body["modifiers"] as? [Any])?.isEmpty == true,
              body["key"] == nil, body["keys"] == nil, body["character"] == nil else { throw invalid }
        if text == MessageComposer.command { return .focus }
        if text == MessageComposer.newCommand { return .focusNew }
        if text == "[[skydive:select-draft]]" { return .select }
        guard text.hasSuffix("]]") else { throw invalid }
        let value = String(text.dropFirst(prefix.count).dropLast(2))
            .replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"‘",with:"'")
            .replacingOccurrences(of:"“",with:"\"").replacingOccurrences(of:"”",with:"\"")
            .replacingOccurrences(of:"…",with:"...").replacingOccurrences(of:"—",with:"-")
            .replacingOccurrences(of:"–",with:"-").replacingOccurrences(of:"\u{00A0}",with:" ")
        guard (1...160).contains(value.utf8.count), !value.trimmingCharacters(in:.whitespaces).isEmpty,
              !value.contains("[["), !value.contains("]]"), value.utf8.allSatisfy({ (32...126).contains($0) })
        else { throw invalid }
        let bytes = Array(value.utf8)
        let parts = stride(from:0,to:bytes.count,by:32).map { start in
            PhoneAction.typeText(String(decoding:bytes[start..<min(start+32,bytes.count)],as:UTF8.self))
        }
        guard parts.allSatisfy({ $0.inputValidationError == nil }) else { throw invalid }
        return .write(parts)
    }
}

// The draft path still requires selection before deletion and never permits
// Return. Plain field keys require a recent write and the same screen.
struct DraftEditWindow {
    private var state: (transition: UUID, selected: Bool, plain: Bool, until: Double)?

    mutating func completed(transition: UUID, selected: Bool, now: Double, plain: Bool = false) {
        state = (transition,selected,plain,now + (selected || plain ? 18 : 60))
    }

    mutating func accept(_ input: DraftInput?, kind: String?, transition: UUID, now: Double,
                         pointerIsIdle: Bool = false) -> Bool {
        if kind == "computer.inspect" || kind == "computer.wait" || kind == "computer.sleep" { return true }
        if kind == "computer.move" && pointerIsIdle { return true }
        defer { state = nil }
        guard input == .select || input == .backspace || input == .enter else { return true }
        guard let state, transition == state.transition, now <= state.until else { return false }
        if input == .enter { return state.plain && !state.selected }
        if input == .backspace { return state.plain || state.selected }
        return !state.selected
    }
}

// Only a complete command can request an installed app by display name.
// The paired service supplies the bundle identifier locally.
enum QuickLaunch: Hashable {
    case clock, spotify, maps, instagram, routine
    case installed(String)

    var usesAppList: Bool {
        if case .installed = self { return true }
        return false
    }
    static let routineURL = URL(string:"shortcuts://run-shortcut?name=Skydive%20Alarms")!

    static func reserved(_ command: [String:Any]) -> Bool {
        command["type"] as? String == "computer.text" &&
            (command["text"] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines)
                .lowercased().hasPrefix("[[skydive:") == true
    }

    static func parse(_ command: [String:Any]) -> Self? {
        if reserved(command) {
            guard command["modifiers"] == nil || (command["modifiers"] as? [Any])?.isEmpty == true,
                  let text = command["text"] as? String else { return nil }
            switch text {
            case "[[skydive:clock]]": return .clock
            case "[[skydive:spotify]]": return .spotify
            case "[[skydive:maps]]": return .maps
            default:
                let prefix = "[[skydive:open:"
                guard text.hasPrefix(prefix), text.hasSuffix("]]") else { return nil }
                let name = String(text.dropFirst(prefix.count).dropLast(2)).trimmingCharacters(in:.whitespaces)
                guard !name.isEmpty, name.utf8.count <= 512,
                      name.rangeOfCharacter(from:.controlCharacters) == nil,
                      !name.contains("[["), !name.contains("]]"), !name.contains("://") else { return nil }
                return name.caseInsensitiveCompare("Instagram") == .orderedSame ? .instagram : .installed(name)
            }
        }
        guard command["type"] as? String == "computer.press",
              command["modifiers"] == nil || (command["modifiers"] as? [Any])?.isEmpty == true,
              command["character"] == nil, command["keys"] == nil,
              (command["count"] as? Int ?? 1) == 1,
              let key = command["key"] as? String else { return nil }
        switch key.lowercased() {
        case "f1": return .clock
        case "f2": return .spotify
        case "f3": return .maps
        case "f4": return .routine
        default: return nil
        }
    }

    func permitted(disabled: Bool, routineEnabled: Bool, outside: Bool, attempted: Set<Self>) -> Bool {
        guard !disabled, !attempted.contains(self) else { return false }
        return self != .routine || (routineEnabled && !outside)
    }
}
