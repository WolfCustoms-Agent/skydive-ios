import Foundation

extension MessageComposer {
    // Coordinates are normalized to the portrait frame, origin at the top left.
    struct Field: Sendable {
        let box: CGRect
        // Used only within this focus attempt. Never send or log OCR labels.
        let recipient: String
        var point: CGPoint { CGPoint(x:box.midX, y:box.midY) }
    }

    static func compact(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func isNewMessage(_ labels: [Label]) -> Bool {
        labels.contains { $0.box.midY < 0.23 && compact($0.text) == "newmessage" }
    }

    // The model chooses the intended recipient. Independently reject a blank
    // address, a picker, a search field or more than one plausible message body.
    static func newField(_ labels: [Label]) -> Field? {
        let upper = labels.filter { (0.055...0.35).contains($0.box.midY) && $0.confidence >= 0.35 }
        let rows = upper.filter {
            let text = $0.text.trimmingCharacters(in:.whitespaces).lowercased()
            return $0.box.minX < 0.25 && (text == "to" || text.hasPrefix("to:") || text.hasPrefix("to :"))
        }
        guard rows.count == 1, let to = rows.first else { return nil }
        let neighbors = upper.filter {
            abs($0.box.midY-to.box.midY) < 0.017 && $0.box.minX >= to.box.maxX-0.01 && $0.box.minX < 0.8
        }.sorted { $0.box.minX < $1.box.minX }
        let recipient = String(compact(to.text).dropFirst(2)) + neighbors.map { compact($0.text) }.joined()
        guard !recipient.isEmpty, !["search","name","recipient","addrecipient"].contains(recipient) else { return nil }
        let hints: Set<String> = ["imessage","lmessage","iimessage","textmessage",
                                  "textmessagesms","textmessagemms","textmessagercs"]
        let candidates = labels.filter {
            let box = $0.box
            return $0.confidence >= 0.40 && hints.contains(compact($0.text)) &&
                (0.085...0.45).contains(box.minX) && box.maxX < 0.86 && box.width > 0.035 &&
                (0.006...0.055).contains(box.height) &&
                ((0.42...0.71).contains(box.midY) || (0.79...0.95).contains(box.midY))
        }
        guard candidates.count == 1, let hint = candidates.first else { return nil }
        let picker = labels.contains {
            guard $0.box.midY > to.box.maxY, $0.box.midY < hint.box.minY,
                  $0.box.minX < 0.35, $0.confidence >= 0.4 else { return false }
            let name = compact($0.text)
            return ["contacts","suggestions","search","recent","recents","suggestedcontacts",
                    "allcontacts","showmore","topmatches","matches","foundincontacts"].contains(name)
                || name == recipient || name.hasPrefix("searchcontacts")
        }
        return picker ? nil : Field(box:hint.box,recipient:recipient)
    }

    // A caret is a thin, continuous accent-colored stroke near the start of
    // the empty body. A keyboard, blinking To cursor or round icon isn't proof.
    static func hasCaret(rgba: [UInt8], width: Int, height: Int) -> Bool {
        guard width >= 10, height >= 14, rgba.count == width * height * 4 else { return false }
        func ink(_ x: Int, _ y: Int) -> Bool {
            let i = (y * width + x) * 4
            let r = Int(rgba[i]), g = Int(rgba[i+1]), b = Int(rgba[i+2])
            return (b >= 125 && b-r > 60 && b-g > 26) || (g >= 125 && g-r > 55 && g-b > 30)
        }
        let gap = max(3,width / 6)
        for x in gap..<(width-gap) {
            var run = 0
            for y in 0..<height {
                if ink(x,y) && !ink(x-gap,y) && !ink(x+gap,y) {
                    run += 1
                    if run >= height / 3 && y >= height / 2 && y-run < height / 2 { return true }
                } else { run = 0 }
            }
        }
        return false
    }
}

// One focus request may try a second tap, always from a new observation.
// A different recipient cancels the operation even if the body hasn't moved.
struct NewMessageAttempt {
    private var recipient: String?
    private var taps = 0
    mutating func accept(_ field: MessageComposer.Field) -> Bool {
        if let recipient { return recipient == field.recipient }
        recipient = field.recipient
        return true
    }
    mutating func nextTap(_ field: MessageComposer.Field) -> CGPoint? {
        guard accept(field), taps < 2 else { return nil }
        taps += 1
        return field.point
    }
}
