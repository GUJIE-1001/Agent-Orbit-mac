import AppKit

// Opt-in UI smoke test. All controls belong to this off-screen fixture.
// It never activates a real agent, enters a reply or accepts permissions.
@main
struct PermissionFixture {
    static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        guard AXIsProcessTrusted() else {print("AX test needs a trusted test runner");exit(2)}
        let frame=NSRect(x:-6000,y:500,width:325,height:160)
        func window(_ name:String,_ buttons:[String])->NSPanel {
            let w=NSPanel(contentRect:frame,styleMask:[.titled,.nonactivatingPanel],backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false
            w.title=name
            for (i,s) in buttons.enumerated() {
                let b=NSButton(title:s,target:nil,action:nil)
                b.frame=NSRect(x:10,y:15+i*44,width:295,height:36)
                w.contentView!.addSubview(b)
            }
            w.orderFrontRegardless()
            return w
        }
        let other=window("Other",["Allow"])
        let decoy=window("Unrelated",["Deny"])
        var active:NSWindow?
        var monitor:PermissionObserver?
        var received=0
        var revisited=false
        let examples:[(Agent,[String])]=[(.openAI,["允许一次","拒绝"]),(.gemini,["Allow for this chat","Don’t allow"]),(.claude,["Allow once","Deny"])]
        func verifyReply() {
            active?.orderOut(nil)
            let w=window("Question",[])
            active=w
            let thread=UUID(),question=CodexQuestion(title:"Pick a test",options:[])
            w.setAccessibilityDocument("codex://threads/"+thread.uuidString)
            let group=NSView(frame:NSRect(x:0,y:0,width:310,height:150))
            group.setAccessibilityElement(true)
            group.setAccessibilityRole(.group)
            group.setAccessibilityLabel(question.title)
            let answer=NSTextField(frame:NSRect(x:8,y:55,width:260,height:24))
            answer.placeholderString="Your answer"
            let send=NSButton(title:"Submit answer",target:nil,action:nil)
            send.frame=NSRect(x:8,y:10,width:160,height:32)
            w.contentView!.addSubview(group)
            group.addSubview(answer);group.addSubview(send)
            PermissionObserver.queue.asyncAfter(deadline:.now()+0.3) {
                let pid=getpid()
                guard let target=CodexAnswerForm.find(pid,thread,question),target.ready(pid,expected:""),
                      CodexAnswerForm.find(pid,UUID(),question)==nil,
                      CodexAnswerForm.find(pid,thread,CodexQuestion(title:"Other question",options:[]))==nil
                else {print("reply target did not match unique thread and question");exit(8)}
                print("PASS bound reply field, thread and question")
                func change(_ update:()->Void) {
                    DispatchQueue.main.sync(execute:update)
                    Thread.sleep(forTimeInterval:0.15)
                }
                change {answer.stringValue="Draft"}
                guard !target.ready(pid,expected:""),target.ready(pid,expected:"Draft")
                else {print("draft was not protected");exit(9)}
                print("PASS pre-existing draft blocks a reply")
                change {group.setAccessibilityLabel("Different question")}
                guard !target.ready(pid,expected:"Draft") else {print("question changed");exit(11)}
                print("PASS edited question invalidates old target")
                change {
                    group.setAccessibilityLabel(question.title)
                    w.setAccessibilityDocument("codex://threads/"+UUID().uuidString)
                }
                guard !target.ready(pid,expected:"Draft") else {print("thread changed");exit(12)}
                print("PASS thread switch invalidates old target")
                change {
                    w.setAccessibilityDocument("codex://threads/"+thread.uuidString)
                    send.title="Send"
                }
                guard !target.ready(pid,expected:"Draft"),CodexAnswerForm.find(pid,thread,question)==nil
                else {print("ambiguous composer remained eligible");exit(10)}
                print("PASS generic composer rejected without pressing any button")
                exit(0)
            }
        }
        // A single window contains two unrelated prompts, an extended scope,
        // and two lone buttons in distinct groups. Read controls only.
        func verifyGroups() {
            let w=window("Concurrent",[])
            active=w
            w.setAccessibilityDocument("https://example.invalid/thread/"+UUID().uuidString)
            var once=[NSButton]()
            let groups=[["Allow once","Deny"],["允许一次","拒绝"],["Always allow","Deny"],["Allow"],["Deny"]]
            for (i,titles) in groups.enumerated() {
                let box=NSView(frame:NSRect(x:0,y:i*30,width:320,height:30))
                box.setAccessibilityElement(true)
                box.setAccessibilityRole(.group)
                w.contentView!.addSubview(box)
                for (j,title) in titles.enumerated() {
                    let b=NSButton(title:title,target:nil,action:nil)
                    b.frame=NSRect(x:j*155,y:0,width:150,height:28)
                    box.addSubview(b)
                    if i<2 && j==0 {once.append(b)}
                }
            }
            let buttons=once
            PermissionObserver.queue.asyncAfter(deadline:.now()+0.3) {
                let list=PermissionScan.read(.claude,getpid(),[]) ?? []
                let inline=list.filter(\.canActInPlace)
                guard list.count==3,inline.count==2,inline[0] != inline[1],
                      inline.allSatisfy({PermissionScan.isLiveDecision($0,approve:true)}) else {
                    print("unexpected grouping or control identity");exit(6)
                }
                print("PASS concurrent groups do not borrow sibling controls")
                // Same AX nodes, window title, button labels and parent.
                // Only the underlying document changes. Neither an old Allow
                // nor an old Deny may be applied to the new request.
                DispatchQueue.main.sync {
                    w.setAccessibilityDocument("https://example.invalid/thread/"+UUID().uuidString)
                }
                Thread.sleep(forTimeInterval:0.15)
                let updated=(PermissionScan.read(.claude,getpid(),[]) ?? []).filter(\.canActInPlace)
                guard updated.count==inline.count,
                      inline.allSatisfy({old in
                          updated.contains{$0.control==old.control && $0.title==old.title && $0 != old} &&
                          !PermissionScan.isLive(old) && !PermissionScan.isLiveDecision(old,approve:true) &&
                          !PermissionScan.isLiveDecision(old,approve:false)
                      }),updated.allSatisfy({PermissionScan.isLiveDecision($0,approve:true)})
                else {print("reused controls crossed a document change");exit(13)}
                print("PASS document changes invalidate both decisions on reused controls")
                DispatchQueue.main.async {
                    buttons.forEach{$0.title="Always allow"}
                    PermissionObserver.queue.asyncAfter(deadline:.now()+0.2) {
                        guard updated.allSatisfy({!PermissionScan.isLiveDecision($0,approve:true)}) else {
                            print("stale AX controls remained actionable");exit(7)
                        }
                        print("PASS changed controls fail validation without a press")
                        DispatchQueue.main.async {verifyReply()}
                    }
                }
            }
        }
        func expect(_ n:Int) {
            let (agent,buttons)=examples[n]
            let name="Task \(n)"
            monitor=PermissionObserver(agent,getpid()) { requests in
                if requests.isEmpty {
                    guard received==n+1 else {print("unexpected dismissal");exit(3)}
                    print("PASS",name,"dismissal")
                    monitor=nil
                    if received==examples.count {
                        other.orderOut(nil);decoy.orderOut(nil)
                        print("PASS three clients, distinct windows and no duplicate alerts")
                        verifyGroups()
                        return
                    }
                    DispatchQueue.main.async {expect(n+1)}
                    return
                }
                guard received==n,requests.count==1,let item=requests.first,item.agent==agent,item.title==name,
                      Access.text(item.window,kAXTitleAttribute)==name,PermissionScan.isLive(item)
                      else {print("unexpected request");exit(4)}
                if n==0 && !revisited {
                    revisited=true
                    monitor?.update(background:false,jobs:[])
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.3) {monitor?.update(background:true,jobs:[])}
                    return
                }
                received+=1
                print("PASS",name,agent.rawValue,"correct window")
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
                    active?.orderOut(nil);active=nil
                }
            }
            // The first window also exercises recovery when an AX event is missed.
            let task=Job(id:name,agent:agent,title:name,start:Date())
            monitor?.update(background:true,jobs:n==0 ? [task]:[])
            DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
                let w=window(name,buttons)
                active=w
                if n>0 {NSAccessibility.post(element:w,notification:.windowCreated)}
            }
        }
        expect(0)
        DispatchQueue.main.asyncAfter(deadline:.now()+24){print("timeout",received);exit(5)}
        app.run()
    }
}
