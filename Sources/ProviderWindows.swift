import AppKit
import ApplicationServices

// Only controls and explicit status regions can supply a signal. There is no
// message-text parser, keyboard monitor, pasted answer or automatic approval.
enum ProviderWindowControl:Hashable {
    case generating,send,allow,once,deny,cancel,permission,question,input,submit,answer,skip,skipQuestion

    static func label(_ value:String)->String {
        guard value.utf8.count<=120 else {return ""}
        return value.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
            .lowercased().replacingOccurrences(of:"’",with:"'")
    }
    static func button(_ value:String)->Self? {
        switch label(value) {
        case "停止生成","停止回答","停止输出","停止回复","停止响应","停止执行","停止推理","停止任务",
             "stop generating","stop streaming","stop generating response","stop response","stop reply",
             "stop responding","stop execution","stop task":return .generating
        case "发送","发送消息","发送提示","send","send message","send prompt":return .send
        case "允许","批准","授权","allow","approve","authorize":return .allow
        case "允许一次","仅允许一次","允许本次操作","允许此操作","允许执行","本次允许","仅本次允许",
             "始终允许","同意执行","本次授权","允许本次会话","allow once","allow this action","approve once",
             "allow for this session","allow this time","always allow","allow execution":return .once
        case "拒绝","拒绝执行","不允许","不同意","拒绝授权","deny","decline","reject","don't allow","do not allow":return .deny
        case "取消","cancel":return .cancel
        case "提交回答","提交答案","提交选择","submit answer","submit answers","submit response":return .answer
        case "提交","继续","submit","continue":return .submit
        case "跳过此问题","跳过问题","skip question","skip this question":return .skipQuestion
        case "跳过","skip":return .skip
        default:return nil
        }
    }
    static func heading(_ value:String)->Self? {
        switch label(value) {
        case "权限请求","需要授权","请求授权","请求权限","授权确认","需要你确认权限","等待授权",
             "permission required","permission requested","approval required","permission request":return .permission
        case "需要你回答","需要你的回答","等待你的回答","等待用户回答","请回答以下问题","请回答问题",
             "请补充信息","需要你选择","等待用户输入","请回答","waiting for your answer",
             "answer required","user input required","please answer the following questions","question for you":return .question
        default:return nil
        }
    }
    // Call only for AX status/alert elements, never arbitrary AXStaticText.
    static func status(_ value:String)->ProviderTurn.State? {
        switch label(value) {
        case "回复已完成","已完成回复","回答完成","生成完成","已生成完毕","任务已完成","任务执行完成",
             "generation complete","response complete","response completed","finished responding","task completed":return .done
        case "生成失败","回复失败","回复生成失败","回答生成失败","任务执行失败","任务失败","执行任务失败",
             "generation failed","response failed","response generation failed","task failed","task execution failed":return .failed
        case "已停止生成","已停止回答","已停止回复","已取消生成","已取消任务","任务已取消","任务已停止",
             "response stopped","generation stopped","generation cancelled","generation canceled",
             "task cancelled","task canceled","task stopped":return .cancelled
        default:return nil
        }
    }
    // Accept only a labelled per-turn total in a control or status region.
    // Balance, context-window size, daily usage, and rounded counters are ambiguous.
    private static let totalPattern=try! NSRegularExpression(
        pattern:#"^(?:(?:本次|本轮|本条)(?:回复|回答|任务)?(?:总用量|共计|总计|总消耗)\s*[:：]?\s*(\d{1,3}(?:,\d{3})+|\d+)\s*tokens?|(?:this (?:turn|response|reply|task) total tokens|total tokens (?:for )?this (?:turn|response|reply|task))\s*:?\s*(\d{1,3}(?:,\d{3})+|\d+))$"#)
    static func total(_ value:String)->Int? {
        let text=label(value)
        guard text.contains("token"),let match=totalPattern.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let range=Range(match.range(at:match.range(at:1).location==NSNotFound ? 2:1),in:text),
              let count=Int(text[range].replacingOccurrences(of:",",with:"")),(1...1_000_000_000_000).contains(count) else {return nil}
        return count
    }
    static func request(_ group:Set<Self>)->ProviderTurn.State? {
        if (group.contains(.deny) && !group.isDisjoint(with:[.allow,.once])) ||
            (group.contains(.cancel) && (group.contains(.once) || group.isSuperset(of:[.permission,.allow]))) {
            return .permission
        }
        if group.isSuperset(of:[.answer,.skipQuestion]) ||
            (group.contains(.question) && !group.isDisjoint(with:[.submit,.answer]) &&
                !group.isDisjoint(with:[.skip,.skipQuestion,.input])) {return .question}
        return nil
    }
}

struct ProviderWindowSample {
    var running=false, ready=false
    var request:ProviderTurn.State?
    var terminal:ProviderTurn.State?
    var complete=true
    var tokens:Int?
    var plan:ProviderReading?

    mutating func add(_ controls:Set<ProviderWindowControl>) {
        if controls.contains(.generating) {running=true}
        if controls.contains(.send) {ready=true}
        if let waiting=ProviderWindowControl.request(controls),request != .permission {request=waiting}
    }
}

// One opaque ID per observed turn, retained through interruptions. A send
// button coming back can mean success, cancellation, or a switch to another
// chat. Clear the indicator in that case, never announce a guessed result.
struct ProviderWindowProgress {
    let provider:ProviderID
    private(set) var turn:ProviderTurn?
    private var seenRunning=false
    private var previousEnd:ProviderTurn.State?
    private var baseline:Int?
    private var silence:Date?
    init(_ provider:ProviderID) {self.provider=provider}

    mutating func clear(at now:Date)->ProviderTurn? {
        defer {self=Self(provider)}
        guard let turn else {return nil}
        return ProviderTurn(provider:provider,id:turn.id,start:turn.start,at:now,state:.cleared)
    }
    mutating func update(_ sample:ProviderWindowSample,at now:Date)->ProviderTurn? {
        // A terminal status left over from the previous turn must first
        // disappear. Repeated polls of the same request are idempotent.
        let fresh=sample.terminal != previousEnd
        if sample.complete || sample.terminal != nil {previousEnd=sample.terminal}
        var next:ProviderTurn.State
        if let request=sample.request,request.waiting {
            next=request
        } else if sample.running {
            next = .running
        } else if let end=sample.terminal,end.ended,seenRunning,fresh,sample.complete || sample.ready {
            next=end
        } else {
            guard let turn else {return nil}
            if silence==nil {silence=now}
            let age=now.timeIntervalSince(silence!)
            if age>=90 || (sample.complete && age>=1 && (sample.ready || turn.state.waiting)) {
                return clear(at:now)
            }
            return nil
        }
        silence=nil
        if turn==nil {baseline=sample.tokens}
        if sample.complete && sample.tokens==nil {baseline=nil}
        if next == .running {seenRunning=true}
        guard turn?.state != next else {return nil}
        let id=turn?.id ?? "ax:"+provider.rawValue+":"+UUID().uuidString
        let event=ProviderTurn(provider:provider,id:id,start:turn?.start ?? now,at:now,state:next,
                               tokens:next.ended && sample.tokens != baseline ? sample.tokens:nil,
                               requestID:next.waiting ? UUID().uuidString:nil)
        if next.ended {turn=nil;seenRunning=false}
        else {turn=event}
        return event
    }
}

private enum ProviderWindowScan {
    static func attribute(_ node:AXUIElement,_ name:String)->CFTypeRef? {
        var result:CFTypeRef?
        return AXUIElementCopyAttributeValue(node,name as CFString,&result) == .success ? result:nil
    }
    static func windows(_ pid:pid_t)->[AXUIElement]? {
        let root=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root,0.12)
        return attribute(root,kAXWindowsAttribute) as? [AXUIElement]
    }
    private static let roles=[kAXRoleAttribute,kAXSubroleAttribute,"AXARIARole","AXHidden"] as CFArray
    private static let labels=[kAXEnabledAttribute,kAXTitleAttribute,kAXDescriptionAttribute,kAXHelpAttribute] as CFArray
    private static let containers:Set<String>=[kAXWindowRole,kAXSheetRole,kAXGroupRole,kAXScrollAreaRole,
        kAXSplitGroupRole,"AXWebArea","AXDialog","AXRadioGroup","AXTabGroup","AXForm"]
    private static let statusRoles:Set<String>=["AXStatus","AXAlert","AXApplicationStatus","AXApplicationAlert","status","alert"]
    private static func attributes(_ node:AXUIElement,_ keys:CFArray)->[Any] {
        var result:CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node,keys,[],&result) == .success else {return []}
        return result as? [Any] ?? []
    }
    private static func children(_ node:AXUIElement)->[AXUIElement] {
        var count=0,items:CFArray?
        guard AXUIElementGetAttributeValueCount(node,kAXChildrenAttribute as CFString,&count) == .success,count>0,
              AXUIElementCopyAttributeValues(node,kAXChildrenAttribute as CFString,max(0,count-32),min(32,count),&items) == .success
        else {return []}
        return items as? [AXUIElement] ?? []
    }

    static func sample(_ window:AXUIElement,deadline:TimeInterval,readPlan:Bool)->ProviderWindowSample {
        typealias Control=ProviderWindowControl
        var sample=ProviderWindowSample(),groups=[AXUIElement:Set<Control>]()
        var plan=PlanControl()
        let now=Date()
        var rows=[AXUIElement:[AXUIElement]]()
        var stack:[(AXUIElement,AXUIElement?,Int)]=[(window,nil,0)]
        var statuses=Set<ProviderTurn.State>(),visited=0
        var totals=[AXUIElement:Int]()
        func status(_ text:String,_ node:AXUIElement) {
            if readPlan {plan.add(text,now:now)}
            if let end=Control.status(text) {statuses.insert(end)}
            if let amount=Control.total(text) {totals[node]=amount}
        }
        while !stack.isEmpty,visited<200,ProcessInfo.processInfo.systemUptime<deadline {
            let (node,parent,depth)=stack.removeLast()
            visited+=1
            let meta=attributes(node,roles)
            guard meta.count==4,let role=meta[0] as? String else {sample.complete=false;continue}
            if meta[3] as? Bool == true {continue}
            let names=meta.prefix(3).compactMap{$0 as? String}
            if names.contains(where:statusRoles.contains) {
                for name in [kAXTitleAttribute,kAXDescriptionAttribute,kAXValueAttribute] {
                    if let text=attribute(node,name) as? String {status(text,node)}
                }
                // Chromium can put the announcement in one direct text
                // child of its role=status node. Never inspect a text list.
                let items=children(node)
                if items.count==1,let item=items.first,attribute(item,kAXRoleAttribute) as? String==kAXStaticTextRole,
                   let text=attribute(item,kAXValueAttribute) as? String {
                    status(text,node)
                }
                continue
            }
            if role==kAXButtonRole || role=="AXMenuButton" {
                let values=attributes(node,labels)
                let enabled=values.first as? Bool != false
                for case let text as String in values.dropFirst() {
                    if readPlan {plan.add(text,now:now)}
                    if let amount=Control.total(text) {totals[node]=amount}
                    guard let key=Control.button(text) else {continue}
                    if enabled || key == .send || key == .answer || key == .submit {
                        sample.add([key])
                        if let parent {groups[parent,default:[]].insert(key)}
                    }
                    break
                }
            } else if readPlan && (role==kAXProgressIndicatorRole || role=="AXLevelIndicator") {
                let keys=[kAXTitleAttribute,kAXDescriptionAttribute,kAXValueDescriptionAttribute] as CFArray
                let details=attributes(node,keys).compactMap{$0 as? String}
                for text in details {plan.add(text,now:now)}
                if details.count>1,details.allSatisfy({$0.utf8.count<=75}) {
                    plan.add(details.joined(separator:" "),now:now)
                }
            } else if role=="AXHeading",let parent {
                for case let text as String in attributes(node,labels).dropFirst() {
                    if let key=Control.heading(text) {groups[parent,default:[]].insert(key)}
                }
            } else if [kAXTextAreaRole,kAXTextFieldRole,kAXRadioButtonRole,kAXCheckBoxRole].contains(role),let parent {
                // A field contributes presence only. Never read its value.
                groups[parent,default:[]].insert(.input)
            } else if containers.contains(role),depth<26 {
                let items=children(node)
                let modal=role==kAXSheetRole || names.contains("AXDialog") || names.contains("AXSystemDialog")
                if modal {
                    for case let text as String in attributes(node,labels).dropFirst() {
                        if let key=Control.heading(text) {groups[node,default:[]].insert(key)}
                    }
                }
                // Cross only transparent one-child wrappers. Different
                // groups, dialogs and windows must not lend each other buttons.
                let scope:AXUIElement?
                if role==kAXGroupRole && items.count==1 && !modal {scope=parent ?? node}
                else if role==kAXGroupRole || role=="AXForm" || modal {scope=node}
                else {scope=nil}
                if let scope,scope==node,let parent,!modal {rows[parent,default:[]].append(node)}
                for child in items {stack.append((child,scope,depth+1))}
            }
        }
        for (node,group) in groups {
            sample.add(group)
            // A titled prompt may put its buttons one row below the heading.
            // Inherit context only, never combine actions in different rows.
            if !group.isDisjoint(with:[.permission,.question]) {
                let context=group.intersection([.permission,.question,.input])
                for child in rows[node] ?? [] {if let row=groups[child] {sample.add(row.union(context))}}
            }
        }
        if !stack.isEmpty {sample.complete=false}
        if readPlan {sample.plan=plan.reading(now:now)}
        if statuses.count==1 {sample.terminal=statuses.first}
        if sample.complete,totals.count==1 {sample.tokens=totals.values.first}
        return sample
    }
}

// The CLI log and the native UI can describe the same turn. Keep a single
// owner for each signal, without suppressing a simultaneous desktop chat.
struct ProviderWindowTarget:Equatable {
    enum Scope {case all,prompts,permission}
    let provider:ProviderID
    let scope:Scope

    static func match(_ name:String,_ bundle:String,_ package:String,
                      modes:[ProviderID:ProviderMode])->Self? {
        guard !bundle.isEmpty else {return nil}
        let blocked=["com.apple.safari","com.apple.webapp","com.google.chrome","org.chromium.",
                     "org.mozilla.","com.microsoft.edgemac","com.brave.","company.thebrowser.",
                     "com.apple.terminal","com.googlecode.iterm2","dev.warp.","com.mitchellh.ghostty"]
        guard !blocked.contains(where:bundle.lowercased().hasPrefix) else {return nil}
        for provider in modes.keys {
            let names=provider.appNames
            guard names.contains(name),names.contains(package) else {continue}
            let pair=[name,package]
            if provider == .kimi && bundle=="com.moonshot.kimichat" {return Self(provider:provider,scope:.prompts)}
            if pair.contains("Kimi Code") || pair.contains("Qwen Code") || pair.contains("DeepSeek Harness") {return nil}
            if provider == .tencent && pair.contains(where:{["CodeBuddy","CodeBuddyIDE","CodeBuddy CN"].contains($0)}) {
                return Self(provider:provider,scope:.permission)
            }
            if provider == .workbuddy && pair.contains(where:{["WorkBuddy","WorkBuddy AI"].contains($0)}) {
                return Self(provider:provider,scope:.permission)
            }
            if pair.contains("MiniMax Code") {return Self(provider:provider,scope:.permission)}
            if pair.contains("Grok Build") || pair.contains("ZCode") {
                return Self(provider:provider,scope:.prompts)
            }
            return Self(provider:provider,scope:.all)
        }
        return nil
    }
    func filter(_ sample:ProviderWindowSample)->ProviderWindowSample {
        if scope == .all {return sample}
        let waiting=scope == .permission && sample.request != .permission ? nil:sample.request
        return ProviderWindowSample(ready:sample.ready,request:waiting,complete:sample.complete)
    }
}

final class ProviderWindows {
    var event:((ProviderTurn)->Void)?
    var plan:((ProviderID,ProviderReading)->Void)?
    private var modes=[ProviderID:ProviderMode]()
    private var clients=[pid_t:ProviderWindowClient]()
    private var listeners=[NSObjectProtocol]()

    func watch(_ modes:[ProviderID:ProviderMode]) {
        guard !modes.isEmpty else {stop();return}
        let changed=Set(modes.keys.filter{self.modes[$0] != modes[$0]})
        self.modes=modes
        if listeners.isEmpty {
            let center=NSWorkspace.shared.notificationCenter
            for name in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                         NSWorkspace.didActivateApplicationNotification] {
                listeners.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] note in
                    let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    self?.refresh(app?.processIdentifier)
                })
            }
        }
        refresh(nil,changed:changed)
    }
    private func refresh(_ activated:pid_t?,changed:Set<ProviderID>=[]) {
        var next=[pid_t:ProviderWindowClient]()
        if AXIsProcessTrusted() {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
                guard let name=app.localizedName,let bundle=app.bundleIdentifier,let url=app.bundleURL,url.pathExtension=="app",
                      let target=ProviderWindowTarget.match(name,bundle,url.deletingPathExtension().lastPathComponent,modes:modes)
                else {continue}
                let pid=app.processIdentifier
                if let prior=clients[pid],prior.app==app,!prior.app.isTerminated,prior.target==target,!changed.contains(target.provider) {
                    next[pid]=prior
                    if activated==pid {prior.schedule()}
                } else {
                    let client=ProviderWindowClient(app,target){ [weak self] in self?.event?($0) }
                    if modes[target.provider] != .web {
                        client.plan={ [weak self] reading in self?.plan?(target.provider,reading) }
                    }
                    next[pid]=client
                }
            }
        }
        let previous=clients
        clients=next
        for (pid,old) in previous where next[pid] !== old {old.stop()}
    }
    func reveal(_ id:String)->Bool {
        guard AXIsProcessTrusted() else {return false}
        return clients.values.contains{$0.reveal(id)}
    }
    func stop() {
        for token in listeners {NSWorkspace.shared.notificationCenter.removeObserver(token)}
        listeners=[]
        modes=[:]
        let previous=clients
        clients=[:]
        for client in previous.values {client.stop()}
    }
    deinit {stop()}
}

private final class ProviderWindowClient {
    var plan:((ProviderReading)->Void)?
    static let queue=DispatchQueue(label:"local.orbit.provider-windows",qos:.utility)
    let app:NSRunningApplication
    let target:ProviderWindowTarget
    let pid:pid_t
    private let emit:(ProviderTurn)->Void
    private var hook:AXObserver?
    private var pending:DispatchWorkItem?
    private var timer:Timer?
    private var active=[AXUIElement:ProviderWindowProgress]()
    private var recent=[(id:String,window:AXUIElement)]()
    private var scheduled=false,again=false,stopped=false
    private var nextScan=0.0

    init(_ app:NSRunningApplication,_ target:ProviderWindowTarget,_ emit:@escaping(ProviderTurn)->Void) {
        self.app=app;self.target=target;self.emit=emit;pid=app.processIdentifier
        Self.queue.async { [weak self] in
            guard let self,AXIsProcessTrusted(),!app.isTerminated else {return}
            var observer:AXObserver?
            if AXObserverCreate(self.pid,{ _,_,_,context in
                guard let context else {return}
                Unmanaged<ProviderWindowClient>.fromOpaque(context).takeUnretainedValue().schedule()
            },&observer) == .success,let observer {
                let root=AXUIElementCreateApplication(self.pid)
                AXUIElementSetMessagingTimeout(root,0.12)
                for name in [kAXWindowCreatedNotification,kAXSheetCreatedNotification,kAXLayoutChangedNotification,
                             kAXUIElementDestroyedNotification,kAXFocusedWindowChangedNotification,
                             kAXFocusedUIElementChangedNotification,kAXCreatedNotification,"AXLiveRegionChanged"] {
                    AXObserverAddNotification(observer,root,name as CFString,Unmanaged.passUnretained(self).toOpaque())
                }
            }
            let hook=observer
            DispatchQueue.main.async {
                guard !self.stopped else {return}
                if let hook {
                    self.hook=hook
                    CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)
                }
                self.schedule()
                DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in self?.schedule() }
            }
        }
    }

    func schedule() {
        guard !stopped,pending==nil else {return}
        if scheduled {again=true;return}
        let work=DispatchWorkItem { [weak self] in self?.scan() }
        pending=work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.14,nextScan-ProcessInfo.processInfo.systemUptime),execute:work)
    }

    private func scan() {
        pending=nil
        guard !stopped else {return}
        guard AXIsProcessTrusted(),!app.isTerminated else {reset();return}
        scheduled=true
        let pid=self.pid,app=self.app,readPlan=plan != nil
        Self.queue.async { [weak self] in
            let windows = !app.isTerminated && AXIsProcessTrusted() ? ProviderWindowScan.windows(pid):nil
            let deadline=ProcessInfo.processInfo.systemUptime+0.32
            var result=[AXUIElement:ProviderWindowSample]()
            for window in (windows ?? []).prefix(5) {
                guard ProcessInfo.processInfo.systemUptime<deadline else {break}
                result[window]=ProviderWindowScan.sample(window,deadline:deadline,readPlan:readPlan)
            }
            let samples=result
            DispatchQueue.main.async { [weak self] in
                guard let self,!self.stopped else {return}
                self.scheduled=false
                self.nextScan=ProcessInfo.processInfo.systemUptime+1.0
                guard AXIsProcessTrusted(),!self.app.isTerminated else {self.reset();return}
                self.apply(windows,samples)
                if self.again {self.again=false;self.schedule()}
            }
        }
    }

    private func apply(_ windows:[AXUIElement]?,_ samples:[AXUIElement:ProviderWindowSample]) {
        let now=Date()
        var updates=[ProviderTurn]()
        // Never join quota or wallet data across account windows.
        if let plan {
            let plans=samples.values.compactMap(\.plan)
            if plans.count==1 {plan(plans[0])}
        }
        if let windows {recent.removeAll{!windows.contains($0.window)}}
        for window in Set(samples.keys).union(active.keys) {
            var state=active[window] ?? ProviderWindowProgress(target.provider)
            if let windows,!windows.contains(window) {
                if let event=state.clear(at:now) {updates.append(event)}
            } else {
                let signal=target.filter(samples[window] ?? ProviderWindowSample(complete:false))
                if let event=state.update(signal,at:now) {
                    if event.state.ended {
                        recent.append((event.id,window))
                        if recent.count>32 {recent.removeFirst()}
                    }
                    updates.append(event)
                }
            }
            active[window]=state.turn == nil ? nil:state
        }
        if active.isEmpty {timer?.invalidate();timer=nil}
        else if timer==nil {
            let item=Timer(timeInterval:3,repeats:true){[weak self] _ in self?.schedule()}
            item.tolerance=0.35
            RunLoop.main.add(item,forMode:.common)
            timer=item
        }
        for event in updates where !stopped {emit(event)}
    }

    // Only a click on Orbit calls this path. Revalidate the exact originally
    // observed window, then raise it. Never press a button or enter an answer.
    private func windowForTurn(_ id:String)->AXUIElement? {
        active.first(where:{$0.value.turn?.id==id})?.key ?? recent.first(where:{$0.id==id})?.window
    }
    func reveal(_ id:String)->Bool {
        guard !stopped,!app.isTerminated,let window=windowForTurn(id) else {return false}
        let app=self.app,pid=self.pid
        Self.queue.async { [weak self] in
            guard self != nil,AXIsProcessTrusted(),!app.isTerminated,
                  ProviderWindowScan.windows(pid)?.contains(window)==true else {return}
            if ProviderWindowScan.attribute(window,kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,kCFBooleanFalse)
            }
            AXUIElementPerformAction(window,kAXRaiseAction as CFString)
            DispatchQueue.main.async {
                guard let self,!self.stopped,!app.isTerminated,self.windowForTurn(id)==window else {return}
                app.unhide()
                app.activate(options:[])
            }
        }
        return true
    }
    private func reset() {
        timer?.invalidate();timer=nil
        recent=[]
        let last=active
        active=[:]
        for var state in last.values {if let event=state.clear(at:Date()) {emit(event)}}
    }
    func stop() {
        stopped=true
        pending?.cancel()
        if let hook {CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)}
        hook=nil
        reset()
    }
}
