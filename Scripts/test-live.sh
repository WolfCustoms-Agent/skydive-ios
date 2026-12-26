#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
lib=libCellUse.dylib
if [[ $(uname -s) == Linux ]]; then lib=libCellUse.so; fi
swiftc -swift-version 6 -emit-module -emit-library -module-name CellUse Sources/CellUse/*.swift -o "$tmp/$lib" -emit-module-path "$tmp/CellUse.swiftmodule"
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import CellUse
do {
    var link = LiveControlRecovery()
    precondition(link.step(now:0,attached:true,healthy:true,busy:false,route:true) == .wait)
    precondition(link.step(now:1,attached:true,healthy:false,busy:false,route:true) == .fence)
    precondition(link.blocked && !link.needsHelp(at:4))
    precondition(link.step(now:2,attached:true,healthy:true,busy:false,route:true) == .restored)
    precondition(!link.blocked)
    precondition(link.step(now:3,attached:true,healthy:false,busy:false,route:true) == .fence)
    precondition(link.step(now:6,attached:true,healthy:false,busy:false,route:true) == .wait)
    precondition(link.step(now:7,attached:true,healthy:false,busy:false,route:true) == .retire)
    precondition(link.step(now:8,attached:false,healthy:false,busy:true,route:true) == .wait)
    precondition(link.step(now:9,attached:false,healthy:false,busy:false,route:false) == .wait)
    precondition(link.step(now:10,attached:false,healthy:false,busy:false,route:true) == .connect)
    precondition(link.step(now:11,attached:false,healthy:false,busy:false,route:true) == .wait)
    precondition(link.step(now:12,attached:false,healthy:false,busy:false,route:true) == .connect)
    precondition(link.step(now:15,attached:true,healthy:false,busy:false,route:true) == .wait)
    precondition(link.step(now:16,attached:true,healthy:true,busy:false,route:true) == .restored)
    precondition(!link.blocked && !link.needsHelp(at:30))
    precondition(link.step(now:20,attached:false,healthy:false,busy:false,route:true) == .fence)
    precondition(link.needsHelp(at:40))
    precondition(link.step(now:65,attached:false,healthy:false,busy:true,route:false) == .expired)
    print("Live control loss, transient recovery, stale driver, VPN wait, backoff and timeout passed")
}
do {
    let cases: [([String:Any], DraftInput)] = [
        (["type":"computer.hotkey","keys":["cmd","a"]],.select),
        (["type":"computer.hotkey","name":"Select All"],.select),
        (["type":"computer.press","key":"a","modifiers":["Command"]],.select),
        (["type":"computer.press","key":"Return"],.enter),
        (["type":"computer.press","key":"enter","count":1],.enter),
        (["type":"computer.press","key":"deleteBackward"],.backspace)]
    for (body,key) in cases {
        let parsed = try DraftInput.parse(body)
        precondition(parsed == key)
    }
    let bad: [[String:Any]] = [
        ["type":"computer.press","key":"enter","count":true],
        ["type":"computer.hotkey","keys":["cmd","a"],"clicks":2],
        ["type":"computer.press","key":"return","modifiers":"shift"],
        ["type":"computer.press","key":"backspace","character":"x"],
        ["type":"computer.hotkey","name":"cmd+a","key":"a"]]
    for body in bad {
        do { _ = try DraftInput.parse(body); fatalError("Unexpected keyboard combination") } catch {}
    }
    let id = UUID()
    var keys = DraftEditWindow()
    for key in [DraftInput.enter, .backspace, .select] {
        keys.completed(transition:id,selected:false,now:1,plain:true)
        precondition(keys.accept(key,kind:"computer.press",transition:id,now:2))
        precondition(!keys.accept(key,kind:"computer.press",transition:id,now:3))
        keys.completed(transition:id,selected:false,now:1,plain:true)
        precondition(!keys.accept(key,kind:"computer.press",transition:UUID(),now:2))
        keys.completed(transition:id,selected:false,now:1,plain:true)
        precondition(!keys.accept(key,kind:"computer.press",transition:id,now:20))
    }
    for selected in [true,false] {
        keys.completed(transition:id,selected:selected,now:1)
        precondition(!keys.accept(.enter,kind:"computer.press",transition:id,now:2))
    }
    print("Keyboard aliases, single-use edits, draft Return rejection and stale field checks passed")
}
var cursor = GlideCursor(width:720,height:1500)
@MainActor func check(_ json:String, _ expected:PhoneAction?) throws {
    let command = try JSONSerialization.jsonObject(with:Data(json.utf8)) as! [String:Any]
    let result = try cursor.decode(command)
    precondition(result == expected)
}
@MainActor func rejected(_ body:[String:Any]) {
    do { _ = try cursor.decode(body); fatalError("Unexpectedly accepted command") } catch {}
}
rejected(["type":"computer.click"])
try check(#"{"type":"computer.move","x":{"absolute":340},"y":750}"#,nil)
try check(#"{"type":"computer.click","x":{"relative":20}}"#,.tap(x:0.5,y:0.5))
try check(#"{"type":"computer.text","text":"hello"}"#,.typeText("hello"))
do {
    func label(_ text: String, _ y: Double, confidence: Float = 0.94) -> MessageComposer.Label {
        .init(text:text,confidence:confidence,box:CGRect(x:0.26,y:y,width:0.12,height:0.02))
    }
    let to = label("To:",0.14), recipient = label("Message",0.19)
    for hint in ["iMessage","Text Message • RCS","Text Message • SMS","Aa","Message…","Type a message"] {
        for y in [0.57,0.90] {
            let point = MessageComposer.target([to,recipient,label(hint,y)])
            precondition(point != nil && abs(point!.y-y-0.01) < 0.001)
        }
    }
    precondition(MessageComposer.target([to,recipient,label("Search",0.89)]) == nil)
    precondition(MessageComposer.target([label("iMessage",0.90,confidence:0.25)]) == nil)
    precondition(MessageComposer.target([label("Aa",0.58),label("Message",0.86)]) == nil)
    precondition(MessageComposer.target([label("Aa",0.962)]) == nil)
    let focus = ["type":"computer.text","text":MessageComposer.command]
    let parsed = try DraftInput.parse(focus)
    precondition(parsed == .focus && QuickLaunch.parse(focus) == nil)
    rejected(focus)
    let body = try DraftInput.parse(["type":"computer.text","text":"[[skydive:draft:Wait… I’m here—now]]"])
    precondition(body == .write([.typeText("Wait... I'm here-now")]))
    print("Apple Messages and Messenger composer targeting, recipient exclusion and ambiguous hints passed")
}
do {
    let command = ["type":"computer.text","text":MessageComposer.newCommand]
    let focus = try DraftInput.parse(command)
    precondition(focus == .focusNew && QuickLaunch.parse(command) == nil)
    rejected(command)
    do {
        _ = try DraftInput.parse(["type":"computer.text","text":MessageComposer.newCommand,"key":"return"])
        fatalError("Unvalidated new-message shortcut")
    } catch {}
    func line(_ text:String,_ x:Double,_ y:Double,_ c:Float = 0.95) -> MessageComposer.Label {
        .init(text:text,confidence:c,box:CGRect(x:x,y:y,width:0.13,height:0.018))
    }
    let title = line("New Message",0.38,0.08), to = line("To:",0.04,0.15)
    let selected = [title,to,line("Sample Contact",0.22,0.15)]
    let hint = line("i Message",0.19,0.57,0.52)
    precondition(MessageComposer.isNewMessage(selected))
    precondition(MessageComposer.newField([title,to,hint]) == nil)
    precondition(MessageComposer.newField(selected) == nil)
    precondition(MessageComposer.newField(selected+[line("Suggestions",0.12,0.32),hint]) == nil)
    precondition(MessageComposer.newField(selected+[line("Sample Contact",0.12,0.24),hint]) == nil)
    precondition(MessageComposer.newField(selected+[line("iMessage",0.15,0.22)]) == nil)
    precondition(MessageComposer.newField(selected+[hint,line("Text Message",0.20,0.89)]) == nil)
    precondition(MessageComposer.newField(selected+[line("iMessage",0.20,0.6,0.22)]) == nil)
    let first = MessageComposer.newField([title,line("To: Sample Contact",0.04,0.15),
                                         line("Text Message • RCS",0.19,0.88)])!
    let moved = MessageComposer.newField(selected+[hint])!
    let switched = MessageComposer.newField([title,line("To: Different Person",0.04,0.15),hint])!
    var retry = NewMessageAttempt()
    precondition(retry.nextTap(first) == first.point && retry.nextTap(moved) == moved.point)
    precondition(retry.nextTap(moved) == nil && !retry.accept(switched))
    var change = NewMessageAttempt()
    precondition(change.nextTap(first) != nil && change.nextTap(switched) == nil)
    print("New Message recipient, suggestions, moving field, retry limit and changed recipient passed")
}
do {
    func stroke(_ columns: Range<Int>, _ rows: Range<Int>, gray: Bool = false) -> Bool {
        var pixels = [UInt8](repeating:255,count:40*64*4)
        for x in columns {
            for y in rows {
                let i = (y*40+x)*4
                pixels[i] = 0
                pixels[i+1] = gray ? 0 : 110
                pixels[i+2] = gray ? 0 : 255
            }
        }
        return MessageComposer.hasCaret(rgba:pixels,width:40,height:64)
    }
    precondition(!stroke(0..<0,0..<0) && stroke(19..<22,16..<49))
    precondition(!stroke(19..<22,16..<49,gray:true) && !stroke(18..<21,12..<19))
    precondition(!stroke(3..<37,15..<51) && !stroke(18..<21,0..<24))
    print("Message body cursor, blink gap, text, colored icon and clipped line checks passed")
}
do {
    let transition = UUID()
    let question = ["type":"computer.text","text":"[[skydive:ask-voicemail:360:750]]"]
    let prompt = try VoicemailRequest.parse(question,width:720,height:1500,transition:transition,now:1)!
    rejected(question)
    rejected(["type":"computer.text","text":"[[skydive:cancel-voicemail]]"])
    precondition(QuickLaunch.parse(question) == nil)
    precondition(GlideAccount.voicemailInstructions(enabled:true).contains(VoicemailRequest.prefix))
    precondition(!GlideAccount.voicemailInstructions(enabled:false).contains(VoicemailRequest.prefix))
    precondition(VoicemailRequest.affirmative("Yes, delete it."))
    for wrong in ["", "no", "yes", "delete it", "don't delete it", "yes don't delete it", "yes delete it wait", "yes delete everything"] {
        precondition(!VoicemailRequest.affirmative(wrong))
    }
    let tap = PhoneAction.tap(x:0.5,y:0.5)
    precondition(prompt.accepts(tap,transition:transition,arrival:4,now:5,voiceConfirmed:true,sameScreen:true))
    precondition(!prompt.accepts(tap,transition:transition,arrival:4,now:5,voiceConfirmed:false,sameScreen:true))
    precondition(!prompt.accepts(tap,transition:transition,arrival:4,now:5,voiceConfirmed:true,sameScreen:false))
    precondition(!prompt.accepts(tap,transition:UUID(),arrival:4,now:5,voiceConfirmed:true,sameScreen:true))
    precondition(!prompt.accepts(tap,transition:transition,arrival:1.1,now:5,voiceConfirmed:true,sameScreen:true))
    precondition(!prompt.accepts(tap,transition:transition,arrival:20,now:21,voiceConfirmed:true,sameScreen:true))
    precondition(!prompt.accepts(.tap(x:0.8,y:0.5),transition:transition,arrival:4,now:5,voiceConfirmed:true,sameScreen:true))
    for invalid in ["100:0","810:450","120:1800","1:2:3","300:-5","x:y","360:500]][[skydive:clock"] {
        do {
            _ = try VoicemailRequest.parse(["type":"computer.text","text":"[[skydive:ask-voicemail:\(invalid)]]"],
                width:720,height:1500,transition:transition,now:1)
            fatalError("Invalid voicemail question accepted")
        } catch {}
    }
    print("Voicemail opt-in instructions, phrase, timing, screen change and wrong click rejection passed")
}
do {
    func draft(_ text: String) throws -> DraftInput? {
        try DraftInput.parse(["type":"computer.text","text":"[[skydive:draft:\(text)]]"])
    }
    let sample = String(repeating:"A",count:31) + " I'll be there soon."
    let message = try draft(sample)
    precondition(message == .write([.typeText(String(sample.prefix(32))),.typeText(String(sample.dropFirst(32)))]))
    let quotes = try draft("I’m “here”")
    precondition(quotes == .write([.typeText("I'm \"here\"")]))
    let maximum = try draft(String(repeating:"a",count:160))
    precondition(maximum == .write(Array(repeating:.typeText(String(repeating:"a",count:32)),count:5)))
    for bad in ["", "  ", "Hi\n", "Hi\r", "Hello\tthere","🚲","x]][[skydive:open:Maps",String(repeating:"a",count:161)] {
        do { _ = try draft(bad); fatalError("Unexpected draft input") } catch {}
    }
    let selection = try DraftInput.parse(["type":"computer.text","text":"[[skydive:select-draft]]"])
    let erase = try DraftInput.parse(["type":"computer.press","key":"backspace"])
    precondition(selection == .select && erase == .backspace)
    for wrong in [["type":"computer.text","text":"hello"],["type":"computer.press","key":"delete"],
                  ["type":"computer.ink","text":"[[skydive:draft:hello]]"],["type":"computer.text","text":"[[skydive:open:Messages]]"]] {
        let result = try DraftInput.parse(wrong)
        precondition(result == nil)
    }
    for bad in [["type":"computer.press","key":"backspace","count":2] as [String:Any],
                ["type":"computer.press","key":"backspace","modifiers":["cmd"]],
                ["type":"computer.text","text":"[[skydive:select-draft]]","modifiers":["cmd"]]] {
        do { _ = try DraftInput.parse(bad); fatalError("Unexpected modified edit") } catch {}
    }
    rejected(["type":"computer.text","text":"[[skydive:select-draft]]"])
    rejected(["type":"computer.press","key":"backspace"])
    let session = UUID()
    var edits = DraftEditWindow()
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:1))
    precondition(!edits.accept(selection,kind:"computer.text",transition:session,now:1))
    edits.completed(transition:session,selected:false,now:2)
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:3))
    edits.completed(transition:session,selected:false,now:4)
    precondition(edits.accept(selection,kind:"computer.text",transition:session,now:5))
    edits.completed(transition:session,selected:true,now:6)
    precondition(edits.accept(nil,kind:"computer.inspect",transition:session,now:7))
    precondition(edits.accept(nil,kind:"computer.move",transition:session,now:8,pointerIsIdle:true))
    precondition(edits.accept(erase,kind:"computer.press",transition:session,now:18))
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:19))
    edits.completed(transition:session,selected:true,now:10)
    precondition(!edits.accept(erase,kind:"computer.press",transition:UUID(),now:11))
    edits.completed(transition:session,selected:true,now:12)
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:31))
    edits.completed(transition:session,selected:true,now:25)
    precondition(edits.accept(nil,kind:"computer.click",transition:session,now:26))
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:27))
    edits.completed(transition:session,selected:true,now:28)
    precondition(edits.accept(nil,kind:"computer.move",transition:session,now:29,pointerIsIdle:false))
    precondition(!edits.accept(erase,kind:"computer.press",transition:session,now:30))
    print("Draft text validation, chunks, selection, single Backspace and expired edits passed")
}
SWIFT
# Run the same control tests without the Apple-only Keychain and UI code.
# Foundation supplies CGRect and CGPoint on Linux. Keep the production error
# and voicemail instructions in the fixture so their behavior is tested too.
if [[ $lib == libCellUse.so ]]; then
    app=Examples/CellUseDemo
    swiftc -frontend -parse "$app"/{GlideCommands,GlideAccount,GlideLive,LiveAssistance,MessageFocus,ProbeModel}.swift
    sed '/^import CoreGraphics$/d' "$app/GlideCommands.swift" > "$tmp/commands.swift"
    {
        echo 'import Foundation'
        sed -n '/^struct GlideError:/,/^}/p' "$app/GlideAccount.swift"
        echo 'enum GlideAccount {'
        sed -n '/^    nonisolated static func voicemailInstructions(/,/^    }/p' "$app/GlideAccount.swift"
        echo '}'
    } > "$tmp/account.swift"
    swiftc -swift-version 6 -I "$tmp" -L "$tmp" -lCellUse -Xlinker -rpath -Xlinker "$tmp" \
        "$tmp/commands.swift" "$app/MessageFocus.swift" "$tmp/account.swift" "$tmp/main.swift" -o "$tmp/check"
    "$tmp/check"
    exit 0
fi

cat >> "$tmp/main.swift" <<'SWIFT'
for (magnitude, distance) in [(1.0,0.08),(3,0.08),(4,0.25),(8,0.25),(12,0.25),(13,0.64),(1000,0.64)] {
    for delta in [magnitude,-magnitude] {
        guard case let .swipe(_, start, _, end, _) = try cursor.decode(["type":"computer.scroll","dy":delta]) else { fatalError() }
        precondition((end > start) == (delta > 0))
        precondition(abs(abs(end-start) - distance) < 0.0001 && start+end == 1)
    }
}
rejected(["type":"computer.scroll","dy":0])
rejected(["type":"computer.scroll","dy":Double.infinity])
rejected(["type":"computer.scroll","dx":Double.nan])
let ink: [String:Any] = ["type":"computer.ink","tool":"text1","text":"  Meet at 3.  "]
for (key,app) in [("F1", QuickLaunch.clock), ("F2", .spotify), ("F3", .maps), ("F4", .routine)] {
    let cmd: [String:Any] = ["type":"computer.press","key":key]
    precondition(QuickLaunch.parse(cmd) == app)
    precondition(!app.permitted(disabled:true,routineEnabled:true,outside:false,attempted:[]))
    precondition(!app.permitted(disabled:false,routineEnabled:true,outside:false,attempted:[app]))
    precondition(app.permitted(disabled:false,routineEnabled:true,outside:false,attempted:[]))
    precondition(app.permitted(disabled:false,routineEnabled:false,outside:false,attempted:[]) == (app != .routine))
    precondition(app.permitted(disabled:false,routineEnabled:true,outside:true,attempted:[]) == (app != .routine))
    precondition(QuickLaunch.parse(["type":"computer.press","key":key,"modifiers":["cmd"]]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.press","key":key,"character":"x"]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.text","text":key]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.ink","key":key,"text":key]) == nil)
    rejected(cmd)
}
precondition(QuickLaunch.parse(["type":"computer.press","key":"f5"]) == nil)
let instagram = ["type":"computer.text","text":"[[skydive:open:INSTAGRAM]]"]
precondition(QuickLaunch.parse(instagram) == .instagram && !QuickLaunch.instagram.usesAppList)
rejected(instagram)
precondition(QuickLaunch.routineURL.absoluteString == "shortcuts://run-shortcut?name=Skydive%20Alarms")
print("App link routes, opt-in, foreground, retry and reply isolation passed")
let answer = SessionNote.ink(ink)!
precondition(answer.text == "Meet at 3." && answer.kind == .reply)
precondition(answer.islandText == "Meet at 3.")
precondition(!SessionNote(.done,"Done")!.needsAlert)
precondition(SessionNote(.reply,"A longer answer")!.islandText == "A longer …")
for (name,app) in [("spotify",QuickLaunch.spotify),("clock",.clock),("maps",.maps)] {
    let token = "[[skydive:\(name)]]"
    let cmd = ["type":"computer.text","text":token]
    precondition(QuickLaunch.parse(cmd) == app)
    precondition(QuickLaunch.parse(["type":"computer.ink","text":token]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.text","text":name]) == nil)
    rejected(cmd)
}
for name in ["Messages", "A Test App", "WeChat 微信", "TV+", "One: Two"] {
    let token = "[[skydive:open:\(name)]]"
    let cmd: [String:Any] = ["type":"computer.text","text":token]
    let app = QuickLaunch.installed(name)
    precondition(QuickLaunch.parse(cmd) == app && app.usesAppList)
    precondition(app.permitted(disabled:false,routineEnabled:false,outside:true,attempted:[]))
    precondition(!app.permitted(disabled:true,routineEnabled:false,outside:false,attempted:[]))
    precondition(QuickLaunch.parse(["type":"computer.ink","text":token]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.text","text":token,"modifiers":["cmd"]]) == nil)
    precondition(QuickLaunch.parse(["type":"computer.text","text":name]) == nil)
    rejected(cmd)
}
for invalid in ["[[skydive:routine]]","[[skydive:clock]] trailing","[[skydive:shortcuts://]]",
                "[[skydive:open: ]]","[[skydive:open:Messages]] trailing","[[skydive:open:Mail\u{0}Other]]",
                "[[skydive:open:Mail]][[skydive:open:Maps]]","[[skydive:open:https://example.org]]",
                "[[skydive:open:\(String(repeating:"x",count:513))]]"] {
    let cmd = ["type":"computer.text","text":invalid]
    precondition(QuickLaunch.parse(cmd) == nil)
    rejected(cmd)
}
rejected(ink)
for (prefix,kind) in [("[done]",SessionNote.Kind.done),("[help]",.help)] {
    let result = SessionNote.ink(["type":"computer.ink","tool":"text1","text":prefix+" Test"])
    precondition(result?.kind == kind && result?.text == "Test")
}
precondition(SessionNote.ink(["type":"computer.ink","tool":"text1","text":"[done]"]) == nil)
precondition(SessionNote.ink(["type":"computer.ink","ink":["tool":"text1","text":"hi"]])?.text == "hi")
precondition(SessionNote.ink(["type":"computer.ink","tool":"text","text":"hi"])?.text == "hi")
precondition(SessionNote.ink(["type":"computer.ink","tool":"TEXT1","text":"hi"])?.text == "hi")
precondition(SessionNote.ink(["type":"computer.text","text":"private","tool":"text1"]) == nil)
precondition(SessionNote.ink(["type":"computer.ink","text":"private","tool":"pen"]) == nil)
precondition(SessionNote.label(["type":"computer.label.updated","title":"Looking…"])?.kind == .progress)
precondition(SessionNote.label(["type":"computer.label.updated","title":"  "]) == nil)
let long = SessionNote(.reply,String(repeating:"🎤",count:2000))!
precondition(long.text.utf8.count == 8000 && long.preview.text.utf8.count <= 240 && long.needsAlert)
precondition(answer.needsAlert && SessionNote(.help,"Help")!.needsAlert)
let multiline = SessionNote(.reply,"First\nSecond")!
precondition(multiline.text == "First\nSecond" && multiline.preview.text == "First Second" && multiline.needsAlert)
precondition(answer.appending(answer) == answer)
precondition(answer.appending(long).text == answer.text + "\n" + long.text)
precondition(!SessionNote(.progress,String(repeating:"x",count:500))!.needsAlert)
var saved = [SavedReply]()
let oldest = UUID()
for i in 0...30 {
    let expired = SavedReply.insert(SavedReply(id:i == 0 ? oldest : UUID(),date:Date(),note:long),into:&saved)
    precondition(expired == (i == 30 ? [oldest] : []))
}
precondition(saved.count == 30)
let history = try JSONDecoder().decode([SavedReply].self,from:JSONEncoder().encode(saved))
precondition(history == saved)
let encoded = try JSONEncoder().encode(long)
let decoded = try JSONDecoder().decode(SessionNote.self,from:encoded)
precondition(decoded == long)
print("Three scroll increments, direction, reply isolation, limits and encoding passed")
rejected(["type":"computer.click","x":900.0,"y":750.0])
rejected(["type":"computer.text","text":"hello\n"])
rejected(["type":"computer.confirm"])
rejected(["type":"computer.press","key":"return"])
rejected(["type":"computer.click","button":"right"])
func state(_ background:Bool, _ input:Bool, _ frame:Bool, device:Bool = true, channel:Bool = true) -> GlideControlState {
    GlideControlState.evaluate(sameDevice:device,channelOpen:channel,background:background,inputReady:input,freshFrame:frame)
}
precondition(state(false,true,true) == .paused)
precondition(state(true,false,true) == .paused)
precondition(state(true,true,false) == .paused)
precondition(state(true,true,true) == .ready)
precondition(state(true,true,true,device:false) == .disconnected)
precondition(state(true,true,true,channel:false) == .disconnected)
precondition(GlideCursor.requestsHome(["type":"computer.press","key":"home"]))
precondition(!GlideCursor.requestsHome(["type":"computer.press","key":"power"]))
precondition(!GlideCursor.requestsHome(["type":"computer.press","key":"home","modifiers":["cmd"]]))
try check(#"{"type":"computer.drag","from":{"x":360,"y":300},"to":{"x":360,"y":1200}}"#,.swipe(fromX:0.5,fromY:0.2,toX:0.5,toY:0.8,duration:0.35))
try check(#"{"type":"computer.hold","key":"left"}"#,nil)
try check(#"{"type":"computer.move","x":144}"#,nil)
try check(#"{"type":"computer.release"}"#,.swipe(fromX:0.5,fromY:0.8,toX:0.2,toY:0.8,duration:0.35))
try check(#"{"type":"computer.scroll","dx":20,"dy":0}"#,.swipe(fromX:0.2,fromY:0.5,toX:0.8,toY:0.5,duration:0.35))
rejected(["type":"computer.drag","to":["x":100.0,"y":0.0]])
precondition(GlideCursor.requestsHome(["type":"computer.hotkey","name":"show_desktop"]))
precondition(GlideCursor.requestsHome(["type":"computer.press","key":"Home"]))
precondition(!GlideCursor.requestsHome(["type":"computer.hotkey","keys":["cmd","home"]]))
try check(#"{"type":"computer.hotkey","name":"spotlight"}"#,.swipe(fromX:0.5,fromY:0.3,toX:0.5,toY:0.77,duration:0.3))
try check(#"{"type":"computer.text","text":"Spotify"}"#,.typeText("Spotify"))
try check(#"{"type":"computer.press","character":"a"}"#,.typeText("a"))
rejected(["type":"computer.press","character":"\n"])
rejected(["type":"computer.hotkey","name":"lock"])
for type in ["click","drag","scroll","text","press","move"] {
    let body = ["type":"computer." + type]
    precondition(!GlideCursor.permitsCommand(body,outsideApp:false))
    precondition(GlideCursor.permitsCommand(body,outsideApp:true))
}
precondition(GlideCursor.permitsCommand(["type":"computer.press","key":"home"],outsideApp:false))
precondition(GlideCursor.permitsCommand(["type":"computer.inspect"],outsideApp:false))
precondition(!GlideCursor.permitsCommand(["type":"computer.hotkey","name":"spotlight"],outsideApp:false))
var held = GlideCursor(width:720,height:1500)
_ = try held.decode(["type":"computer.move","x":360.0,"y":750.0])
for _ in 0..<2 {
    let down = try held.contact(["type":"computer.drag"])
    precondition(down == [.touch(x:0.5,y:0.5,phase:.began)])
    let wait = try held.contact(["type":"computer.sleep","duration":1.2])
    precondition(wait == nil && held.dragStart != nil)
    let up = try held.contact(["type":"computer.release"])
    precondition(up == [.touch(x:0.5,y:0.5,phase:.ended)] && held.dragStart == nil)
}
_ = try held.contact(["type":"computer.drag"])
let moves = try held.contact(["type":"computer.move","x":540.0,"y":1200.0])!
precondition(moves.count > 1 && moves.last == .touch(x:0.75,y:0.8,phase:.moved))
precondition(held.isVerticalDrag)
guard case let .touch(_, penultimate, _) = moves[moves.count-2] else { fatalError() }
precondition(penultimate > 0.79 && penultimate < 0.8)
let drop = try held.contact(["type":"computer.release"])
precondition(!held.isVerticalDrag)
precondition(drop == [.touch(x:0.75,y:0.8,phase:.ended)])
do { _ = try held.contact(["type":"computer.release"]); fatalError() } catch {}
let raw = #"{"rate_limit":{"primary_window":{"used_percent":30,"limit_window_seconds":18000,"reset_at":12345}}}"#
let baseline = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.utf8))
let usage = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.replacingOccurrences(of:"30",with:"32").utf8))
precondition(usage.changes(since:baseline).first?.points == 2)
let reset = try JSONDecoder().decode(AccountUsage.self,from:Data(raw.replacingOccurrences(of:"12345",with:"56789").utf8))
precondition(usage.changes(since:reset).isEmpty)
var swipeCursor = GlideCursor(width:720,height:1500)
_ = try swipeCursor.decode(["type":"computer.move","x":36.0,"y":150.0])
_ = try swipeCursor.contact(["type":"computer.drag"])
let swipeMove = try swipeCursor.contact(["type":"computer.move","x":684.0,"y":1350.0])!
precondition(swipeMove.count == 12)
let swipeEnd = try swipeCursor.contact(["type":"computer.release"])
precondition(swipeEnd == [.touch(x:0.95,y:0.9,phase:.ended)])
var feedback = NavigationFeedback()
let lift = Date(timeIntervalSinceReferenceDate:100)
precondition(feedback.accepts(arrival:0,kind:"computer.click"))
feedback.began(at:lift)
precondition(!feedback.ready(previous:lift-0.1,frame:lift+0.7))
precondition(!feedback.ready(previous:lift+0.1,frame:lift+0.25))
precondition(!feedback.accepts(arrival:3,kind:"computer.drag"))
precondition(feedback.accepts(arrival:3,kind:"computer.inspect"))
precondition(feedback.ready(previous:lift+0.3,frame:lift+0.7))
feedback.published(at:4)
precondition(!feedback.accepts(arrival:3.9,kind:"computer.click"))
precondition(feedback.accepts(arrival:4.1,kind:"computer.drag"))
feedback.began(at:lift+2)
precondition(!feedback.accepts(arrival:6,kind:"computer.hotkey"))
feedback.began(at:lift+3,tap:true)
precondition(!feedback.ready(previous:lift+2.99,frame:lift+3.2))
precondition(!feedback.ready(previous:lift+3.01,frame:lift+3.09))
precondition(feedback.ready(previous:lift+3.01,frame:lift+3.15))
precondition(!feedback.accepts(arrival:8,kind:"computer.click"))
feedback.published(at:8.1)
precondition(!feedback.accepts(arrival:8,kind:"computer.click"))
precondition(feedback.accepts(arrival:8.2,kind:"computer.click"))
feedback.began(at:lift,tap:true,target:CGPoint(x:0.9,y:0.5))
precondition(!feedback.ready(previous:lift-0.1,frame:lift+0.19))
precondition(feedback.ready(previous:lift-0.1,frame:lift+0.19,switchChanged:true))
precondition(!feedback.ready(previous:lift-0.1,frame:lift+0.05,switchChanged:true))
feedback.began(at:lift,vertical:true)
precondition(feedback.canSample(previous:lift-0.1,frame:lift+0.15))
precondition(!feedback.ready(previous:lift-0.1,frame:lift+0.15))
precondition(feedback.ready(previous:lift+0.15,frame:lift+0.3))
precondition(!feedback.accepts(arrival:20,kind:"computer.click"))
print("Post-tap frame and stale click rejection passed")
print("In-flight capture, page settling, queued gesture and fresh navigation checks passed")
print("Touch delivery and account window checks passed")
print("Command, handoff and listening screen checks passed")
var controlWait = ControlWait()
precondition(controlWait.update(.screen,now:0) == nil)
precondition(controlWait.update(.screen,now:1.49) == nil)
precondition(controlWait.update(.touch,now:1.5) == nil)
precondition(controlWait.update(.touch,now:3) == .touch)
precondition(controlWait.update(nil,now:3.01) == nil)
precondition(controlWait.update(.orientation,now:4) == nil)
precondition(controlWait.update(.orientation,now:5.5) == .orientation)
precondition(controlWait.update(nil,now:6) == nil)
print("Brief stalls, distinct control failures and immediate recovery passed")
var inboxItems = [SavedReply]()
let replyDir = URL(fileURLWithPath:CommandLine.arguments[1]).appending(path:"Replies")
let replyFile = replyDir.appending(path:"history.json")
let storage = ReplyStorage()
let firstTime = Date(timeIntervalSinceReferenceDate:1000)
let firstReply = SavedReply(id:UUID(),date:firstTime,note:long)
for kind in [SessionNote.Kind.done,.help,.reply,.progress] {
    let note = SessionNote(kind,"Example")!
    let alerts = kind == .reply || kind == .help
    precondition(note.needsAlert == alerts)
    precondition(note.islandPreview(hidden:false).text == "Example")
    precondition(note.islandPreview(hidden:true).text == (alerts ? "Message" : "Example"))
}
precondition(long.islandPreview(hidden:false).text.utf8.count <= 240)
ReplyPipeline.receive(firstReply,into:&inboxItems,persist:{storage.saveAsync($0,to:replyFile)})
ReplyPipeline.receive(firstReply,into:&inboxItems,persist:{_ in fatalError("Same ID persisted twice")})
let repeated = SavedReply(id:UUID(),date:firstTime+2,note:long)
ReplyPipeline.receive(repeated,into:&inboxItems,persist:{storage.saveAsync($0,to:replyFile)})
precondition(inboxItems.count == 2 && inboxItems.first?.note.text.utf8.count == 8000)
for i in 0..<30 {
    let entry = SavedReply(id:UUID(),date:firstTime+Double(50+i),note:SessionNote(.reply,"Reply \(i)")!)
    ReplyPipeline.receive(entry,into:&inboxItems,persist:{storage.saveAsync($0,to:replyFile)})
}
precondition(inboxItems.count == 30)
storage.drain()
let reloaded = try storage.load(from:replyFile)
precondition(reloaded == inboxItems)
try storage.clearSync(file:replyFile)
do { _ = try storage.load(from:replyFile); fatalError("Expected cleared file") } catch CocoaError.fileReadNoSuchFile {}
// Batch computer.ink lookahead coalescing.
let batchUpdates: [[String:Any]] = [
    ["op":"ready","command_id":"c1","command":["type":"computer.ink","tool":"text1","text":"Part 1"]],
    ["op":"ready","command_id":"c2","command":["type":"computer.ink","tool":"text1","text":"Dup"]],
    ["op":"ready","command_id":"c3","command":["type":"computer.ink","tool":"text1","text":"Part 2"]],
    ["op":"ready","command_id":"c4","command":["type":"computer.ink","tool":"text1","text":"[help] Blocked"]],
    ["op":"ready","command_id":"c5","command":["type":"computer.click","x":100.0,"y":200.0]]
]
let seenReceipts: [String:[String:Any]] = ["c2":["command_id":"c2","status":"succeeded"]]
precondition(ReplyPipeline.nextInkCoalesces(in:batchUpdates,after:0,receipts:seenReceipts,allowed:true))
precondition(!ReplyPipeline.nextInkCoalesces(in:batchUpdates,after:0,receipts:seenReceipts,allowed:false))
precondition(!ReplyPipeline.nextInkCoalesces(in:batchUpdates,after:2,receipts:seenReceipts,allowed:true))
precondition(!ReplyPipeline.nextInkCoalesces(in:batchUpdates,after:3,receipts:seenReceipts,allowed:true))
// Off-main-actor fast-path classification for pure reply / label messages.
let pureInkJSON = Data(#"{"type":"computer.commands","updates":[{"op":"ready","command_id":"r1","command":{"type":"computer.ink","tool":"text1","text":"Part A"}},{"op":"ready","command_id":"r2","command":{"type":"computer.ink","tool":"text","text":"Part B"}},{"op":"ready","command_id":"r3","command":{"type":"computer.annotations.clear"}}]}"#.utf8)
guard case .inkBatch(let fastCmds) = ReplyPipeline.extractFastFeedback(from:pureInkJSON) else { fatalError("Expected fast ink batch") }
precondition(fastCmds.count == 3 && fastCmds[0].note?.text == "Part A" && fastCmds[1].note?.text == "Part B" && fastCmds[2].isClear)
precondition(ReplyPipeline.nextInkCommandCoalesces(in:fastCmds,after:0,receipts:[:],allowed:true))
precondition(!ReplyPipeline.nextInkCommandCoalesces(in:fastCmds,after:1,receipts:[:],allowed:true))
let mixedJSON = Data(#"{"type":"computer.commands","updates":[{"op":"ready","command_id":"m1","command":{"type":"computer.click","x":100.0,"y":200.0}},{"op":"ready","command_id":"m2","command":{"type":"computer.ink","tool":"text1","text":"Done"}}]}"#.utf8)
precondition(ReplyPipeline.extractFastFeedback(from:mixedJSON) == nil)
let labelJSON = Data(#"{"type":"computer.label.updated","title":"Thinking…"}"#.utf8)
guard case .label(let fastLabel) = ReplyPipeline.extractFastFeedback(from:labelJSON) else { fatalError("Expected fast label") }
precondition(fastLabel.kind == .progress && fastLabel.text == "Thinking…")
let blankLabelJSON = Data(#"{"type":"computer.label.updated","title":"   "}"#.utf8)
precondition(ReplyPipeline.extractFastFeedback(from:blankLabelJSON) == .ignore)
let safetyJSON = Data(#"{"type":"computer.safety.started"}"#.utf8)
precondition(ReplyPipeline.extractFastFeedback(from:safetyJSON) == nil)
// Reply & help protection against annotations.clear, progress labels, stale local hints, and .done suppression.
let replyNote = SessionNote(.reply,"72 degrees")!
let doneNote = SessionNote(.done,"Went to home screen")!
let helpNote = SessionNote(.help,"Unlock iPhone")!
let progressNote = SessionNote(.progress,"Working…")!
precondition(!ReplyPipeline.shouldClearNote(replyNote))
precondition(!ReplyPipeline.shouldClearNote(helpNote))
precondition(ReplyPipeline.shouldClearNote(progressNote))
precondition(ReplyPipeline.shouldIgnoreDisplay(incoming:doneNote,current:nil,isLocal:false,sinceLastServerReply:10))
precondition(ReplyPipeline.shouldIgnoreDisplay(incoming:progressNote,current:replyNote,isLocal:false,sinceLastServerReply:10))
precondition(ReplyPipeline.shouldIgnoreDisplay(incoming:progressNote,current:helpNote,isLocal:false,sinceLastServerReply:10))
precondition(ReplyPipeline.shouldIgnoreDisplay(incoming:helpNote,current:replyNote,isLocal:true,sinceLastServerReply:1.5))
precondition(!ReplyPipeline.shouldIgnoreDisplay(incoming:helpNote,current:replyNote,isLocal:false,sinceLastServerReply:1.5))
precondition(!ReplyPipeline.shouldIgnoreDisplay(incoming:replyNote,current:helpNote,isLocal:false,sinceLastServerReply:0.5))
// IslandDispatchState priority preemption, foreground budget conservation, and post-alert hold.
var dispatch = IslandDispatchState()
precondition(!dispatch.canPublishWaveform(now:10,feedback:nil,sharingActive:true))
dispatch.setBackgrounded(true)
precondition(dispatch.canPublishWaveform(now:10,feedback:nil,sharingActive:true))
let wavePlan = dispatch.scheduleNonAlert()
precondition(wavePlan.startLoop && !dispatch.canPublishWaveform(now:10.04,feedback:nil,sharingActive:true))
let replyPlan = dispatch.enqueueReply(replyNote,hidden:false,now:10.05)
precondition(replyPlan.preemptNonAlert && replyPlan.startLoop && replyPlan.generation != wavePlan.generation)
precondition(!dispatch.canPublishWaveform(now:10.06,feedback:replyNote,sharingActive:true))
precondition(!dispatch.canPublishActionTurn(now:10.06,feedback:replyNote))
let secondQueued = dispatch.enqueueReply(helpNote,hidden:false,now:10.06)
precondition(!secondQueued.preemptNonAlert && !secondQueued.startLoop)
precondition(dispatch.takeNextReply()?.note == helpNote)
dispatch.didFinishAlert(now:10.08)
dispatch.finishLoop(generation:replyPlan.generation)
precondition(!dispatch.canPublishWaveform(now:12.0,feedback:nil,sharingActive:true))
precondition(dispatch.canPublishWaveform(now:15.0,feedback:nil,sharingActive:true))
dispatch.finishLoop(generation:wavePlan.generation) // Stale generation is ignored.
print("Island routing, privacy, repeated answers, async storage, fast-path dispatch and priority scheduling passed")
SWIFT
swiftc -swift-version 6 -I "$tmp" -L "$tmp" -lCellUse -Xlinker -rpath -Xlinker "$tmp" Examples/SharedBrand/SessionNote.swift Examples/CellUseDemo/{GlideAccount,AccountUsage,GlideCommands,MessageFocus,BrowserLogin,ReplyPipeline}.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$tmp/reply-store"
