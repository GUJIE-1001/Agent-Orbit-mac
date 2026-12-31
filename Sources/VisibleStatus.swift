import AppKit
import ApplicationServices

enum ChatSignal: String {case busy,idle,finished,stopped,unknown}

struct ChatControls {
    var busy=false, idle=false, done=false, stopped=false
    mutating func button(_ s:String,agent:Agent) {
        let v=s.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        switch v {
        case "stop generating","stop streaming","stop response","stop generating response","stop","停止生成","停止回答","停止回复","停止回覆","停止响应","停止输出","stop reply","stop responding":
            busy=true
        case "send","send message","send prompt","发送","发送消息","发送提示":idle=true
        case "使用语音模式","使用語音模式","use voice mode","start voice mode":if agent == .claude {idle=true}
        default:break
        }
    }
    mutating func announcement(_ v:String) {
        let text=v.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters)).lowercased()
        switch text {
        case "claude 已完成回复","claude 已完成回覆","claude has finished responding","claude finished responding","claude has finished its response": done=true
        case "已停止回复","已停止生成","claude 已停止回复","response stopped","claude stopped responding": stopped=true
        default:break
        }
    }
    var state:ChatSignal {
        if busy {return .busy}
        if stopped {return .stopped}
        if done {return .finished}
        return idle ? .idle:.unknown
    }
}

private enum Access {
    static func attr(_ node:AXUIElement,_ name:String)->CFTypeRef? {
        var out:CFTypeRef?
        return AXUIElementCopyAttributeValue(node,name as CFString,&out) == .success ? out:nil
    }
    static func text(_ node:AXUIElement,_ name:String)->String {
        (attr(node,name) as? String) ?? ""
    }
    static func children(_ node:AXUIElement,limit:Int=48)->[AXUIElement] {
        var items:CFArray?
        guard AXUIElementCopyAttributeValues(node,kAXChildrenAttribute as CFString,0,limit,&items) == .success else {return []}
        return (items as? [AXUIElement]) ?? []
    }
    static func app(_ pid:pid_t)->AXUIElement {
        let result=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(result,0.2)
        return result
    }
    static func chat(_ agent:Agent,_ pid:pid_t)->ChatSignal {
        let root=app(pid)
        guard let window=attr(root,kAXFocusedWindowAttribute) ?? attr(root,kAXMainWindowAttribute),
              CFGetTypeID(window)==AXUIElementGetTypeID() else {return .unknown}
        var todo:[(AXUIElement,Int,Bool)]=[(unsafeBitCast(window,to:AXUIElement.self),0,false)]
        var found=ChatControls()
        let start=ProcessInfo.processInfo.systemUptime
        for _ in 0..<125 {
            guard let (node,depth,web)=todo.popLast(),ProcessInfo.processInfo.systemUptime-start<0.42 else {break}
            let role=text(node,kAXRoleAttribute)
            if role==kAXButtonRole {
                for key in [kAXDescriptionAttribute,kAXTitleAttribute,kAXHelpAttribute] {
                    let s=text(node,key)
                    if !s.isEmpty {found.button(s,agent:agent)}
                }
                if found.busy {return .busy}
                if found.idle && agent == .openAI {return .idle}
            } else if role==kAXStaticTextRole {
                // In Claude the live-region status is just outside the conversation,
                // near the root of the web area. Don't read the message list or editor.
                if agent == .claude && web && depth<=4 {
                    found.announcement(text(node,kAXValueAttribute))
                    found.announcement(text(node,kAXDescriptionAttribute))
                }
            } else if ![kAXTextAreaRole,kAXTextFieldRole,kAXImageRole,kAXLinkRoleName,kAXListRole,kAXMenuBarRole,kAXTableRole].contains(role) {
                if role==kAXGroupRole {
                    let name=text(node,kAXDescriptionAttribute).lowercased()
                    if ["侧边栏","側邊欄","sidebar","对话消息","對話訊息","conversation messages","chat history","聊天记录"].contains(name) {continue}
                }
                let boundary=role=="AXWebArea"
                if boundary,agent == .claude,let url=attr(node,"AXURL") as? URL,
                   let route=url.pathComponents.dropFirst().first,["code","cowork"].contains(route) {continue}
                for child in children(node) {
                    todo.append((child,boundary ? 1:depth+1,web || boundary))
                }
            }
        }
        // A live region may still contain the last success while a new turn is pending.
        if found.done && !found.idle {return .unknown}
        return found.state
    }
    private static let kAXLinkRoleName="AXLink"

    // The account button is in the sidebar next to the window splitter.
    // Read just the tier under the button, skipping the name and chat area.
    static func claudePlan(_ pid:pid_t)->String? {
        let root=app(pid)
        guard let window=(attr(root,kAXWindowsAttribute) as? [AXUIElement])?.first else {return nil}
        var todo=[(window,false)]
        let start=ProcessInfo.processInfo.systemUptime
        for _ in 0..<120 {
            guard let (node,sidebar)=todo.popLast(),ProcessInfo.processInfo.systemUptime-start<0.45 else {break}
            let role=text(node,kAXRoleAttribute)
            if sidebar && role==kAXPopUpButtonRole {
                guard let group=children(node,limit:4).last,let badge=children(group,limit:3).last,
                      text(badge,kAXRoleAttribute)==kAXStaticTextRole else {continue}
                if let plan=Quota.claudeBadge(text(badge,kAXValueAttribute)) {return plan}
                continue
            }
            guard [kAXWindowRole,kAXGroupRole,kAXScrollAreaRole,"AXWebArea",kAXSplitGroupRole].contains(role) else {continue}
            let items=children(node,limit:16)
            if !sidebar,let divider=items.firstIndex(where:{text($0,kAXRoleAttribute)==kAXSplitterRole}),divider>0 {
                todo.append((items[divider-1],true))
            } else {
                for child in sidebar ? items:Array(items.reversed()) {todo.append((child,sidebar))}
            }
        }
        return nil
    }

    // Called only for a user-initiated Ultra check. Inspect the frontmost
    // Google One settings page and stop at its first current-plan title.
    static func onePlan(_ pid:pid_t)->String? {
        let root=app(pid)
        guard let focused=attr(root,kAXFocusedWindowAttribute),CFGetTypeID(focused)==AXUIElementGetTypeID() else {return nil}
        let window=unsafeBitCast(focused,to:AXUIElement.self)
        guard text(window,kAXTitleAttribute).contains("Google One") else {return nil}
        var todo=[(window,false)],heading=false
        let start=ProcessInfo.processInfo.systemUptime
        for _ in 0..<230 {
            guard let (node,inside)=todo.popLast(),ProcessInfo.processInfo.systemUptime-start<0.6 else {break}
            let role=text(node,kAXRoleAttribute)
            if role=="AXWebArea" {
                guard !inside,let url=attr(node,"AXURL") as? URL,GeminiUsage.planPage(url) else {continue}
            } else if inside && role=="AXHeading" {
                guard !heading else {return nil}
                if let title=children(node,limit:1).first {heading=GeminiUsage.currentHeading(text(title,kAXValueAttribute))}
                continue
            } else if inside && heading && role==kAXStaticTextRole {
                return GeminiUsage.planTitle(text(node,kAXValueAttribute))
            } else if ![kAXGroupRole,kAXScrollAreaRole,kAXWindowRole,kAXSplitGroupRole,kAXListRole,"AXTabGroup"].contains(role) {continue}
            for child in children(node,limit:32).reversed() {todo.append((child,inside || role=="AXWebArea"))}
        }
        return nil
    }

    // Native SwiftUI settings use individual and combined accessibility labels.
    // Only descend into the Gemini Usage limits window. Never inspect a chat window.
    static func gemini(_ pid:pid_t,refresh:Bool)->(Quota?,Bool) {
        let root=app(pid)
        let windows=attr(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        let names=["用量限额","用量限制","用量限額","usage limits","usage limit"]
        guard let win=windows.first(where:{ names.contains(text($0,kAXTitleAttribute).trimmingCharacters(in:.whitespacesAndNewlines).lowercased()) }) else {return (nil,false)}
        var todo=[win], labels=[String]()
        let start=ProcessInfo.processInfo.systemUptime
        var pressed=false
        for _ in 0..<185 {
            guard let node=todo.popLast(),ProcessInfo.processInfo.systemUptime-start<0.8 else {break}
            let role=text(node,kAXRoleAttribute)
            if role==kAXButtonRole && refresh && !pressed {
                let name=text(node,kAXDescriptionAttribute).lowercased()
                if ["重新加载","重新載入","reload","refresh"].contains(name) {
                    pressed=AXUIElementPerformAction(node,kAXPressAction as CFString) == .success
                }
            }
            if [kAXTextFieldRole,kAXTextAreaRole,kAXListRole,kAXTableRole,kAXOutlineRole,kAXRowRole,kAXMenuBarRole].contains(role) {continue}
            if !refresh && role==kAXToolbarRole {continue}
            if role != kAXWindowRole && role != kAXButtonRole {
                for name in [kAXValueAttribute,kAXTitleAttribute,kAXDescriptionAttribute] {
                    let v=text(node,name).trimmingCharacters(in:.whitespacesAndNewlines)
                    if !v.isEmpty && v.count<2000 && labels.last != v {labels.append(v)}
                }
            }
            if ![kAXStaticTextRole,kAXButtonRole,kAXImageRole,kAXTextFieldRole].contains(role) {
                todo.append(contentsOf:children(node,limit:80).reversed())
            }
        }
        return (GeminiUsage.parse(labels),true)
    }
}

final class VisibleStatus {
    private let queue=DispatchQueue(label:"local.island.buttons",qos:.utility)
    private var busy=false
    private var reading=false
    private var checkingPlan=false
    var membership:((String?)->Void)?
    static let chrome="com.google.Chrome"
    static func currentGooglePlan()->String? {
        guard AXIsProcessTrusted(),let app=NSWorkspace.shared.frontmostApplication,app.bundleIdentifier==chrome else {return nil}
        return Access.onePlan(app.processIdentifier)
    }
    func checkGooglePlan(_ done:@escaping(String)->Void) {
        guard enabled,let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Self.chrome) else {return}
        NSWorkspace.shared.open([GeminiUsage.planURL],withApplicationAt:app,configuration:.init()) { _,error in
            guard error==nil else {return}
            func read(_ remaining:Int) {
                self.queue.asyncAfter(deadline:.now()+2) {
                    if let plan=Self.currentGooglePlan() {
                        DispatchQueue.main.async {done(plan)}
                    } else if remaining>1 {read(remaining-1)}
                }
            }
            read(6)
        }
    }
    static func currentClaudePlan()->String? {
        guard AXIsProcessTrusted(),let app=NSRunningApplication.runningApplications(withBundleIdentifier:Agent.claude.bundle).first else {return nil}
        return Access.claudePlan(app.processIdentifier)
    }
    func readClaudePlan() {
        guard !checkingPlan else {return}
        checkingPlan=true
        queue.async { [weak self] in
            let value=VisibleStatus.currentClaudePlan()
            DispatchQueue.main.async {
                self?.checkingPlan=false
                self?.membership?(value)
            }
        }
    }
    private var seen=[Agent:Job]()
    private var idle=[Agent:Int]()
    private var last=[Agent:Date]()
    var result:(([Job],[ResultEvent])->Void)?
    var usage:((Quota?,Bool)->Void)?
    var active:Bool { !seen.isEmpty }
    var enabled:Bool {AXIsProcessTrusted()}
    func clear() {
        seen.removeAll()
        last.removeAll()
        idle.removeAll()
        result?([],[])
    }
    func readGemini(refresh:Bool=false) {
        guard enabled,!reading else {return}
        guard let pid=NSRunningApplication.runningApplications(withBundleIdentifier:Agent.gemini.bundle).first?.processIdentifier else {
            usage?(nil,false);return
        }
        reading=true
        queue.async {
            let (q,window)=Access.gemini(pid,refresh:refresh)
            DispatchQueue.main.async {
                self.reading=false
                if self.enabled {self.usage?(q,window)}
            }
        }
    }
    // A reply only creates a completion when we observed its start.
    func observe(_ a:Agent,_ state:ChatSignal,at now:Date)->ResultEvent? {
        switch state {
        case .busy:
            if seen[a]==nil {
                seen[a]=Job(id:UUID().uuidString,agent:a,title:"",start:now,uncertain:true)
            }
            idle[a]=0
            last[a]=now
        case .idle,.finished,.stopped:
            guard let job=seen[a] else {return nil}
            idle[a,default:0]+=1
            if state == .idle && idle[a,default:0]<2 {return nil}
            seen.removeValue(forKey:a)
            return ResultEvent(job:job,end:state == .finished ? .done:state == .stopped ? .stop:.unknown,at:now)
        case .unknown:idle[a]=0
        }
        return nil
    }
    func probe(_ front:Agent?, hasCodex:Bool) {
        guard !busy else {return}
        guard enabled else {if active {clear()};return}
        let targets=([Agent.claude,.openAI]).compactMap { a -> (Agent,pid_t)? in
            if (a == .openAI && hasCodex) || (a != front && seen[a]==nil) {return nil}
            guard let app=NSRunningApplication.runningApplications(withBundleIdentifier:a.bundle).first else {return nil}
            return (a,app.processIdentifier)
        }
        let old=seen
        seen=seen.filter{ a,_ in targets.contains(where:{$0.0==a}) && -(last[a] ?? .distantPast).timeIntervalSinceNow<180 }
        if targets.isEmpty {if old != seen {result?(Array(seen.values),[])};return}
        busy=true
        queue.async {
            let answers=targets.map{($0.0, Access.chat($0.0,$0.1))}
            DispatchQueue.main.async {
                self.busy=false
                guard self.enabled else {return}
                var ends=[ResultEvent]()
                for (a,state) in answers {
                    if let e=self.observe(a,state,at:Date()) {ends.append(e)}
                }
                if self.seen != old || !ends.isEmpty {self.result?(Array(self.seen.values),ends)}
            }
        }
    }
}
