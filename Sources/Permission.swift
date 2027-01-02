import AppKit
import ApplicationServices
import CryptoKit

// Only actionable controls count. Never classify the text of a conversation,
// a generic OK/Cancel dialog, or the mere presence of a running job.
enum PermissionControl {
    case allow, specific, deny, cancel, action, confirm, option, proceed, decline

    static func match(_ label:String, for agent:Agent)->Self? {
        guard !label.isEmpty,label.utf8.count<=180 else {return nil}
        let v=label.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of:"’",with:"'")
        switch v {
        case "allow","approve","允许","允許","批准","核准","同意":return .allow
        case "allow once","allow this time","allow for this chat","allow for this session","allow just once",
             "allow this conversation","always allow","approve once","approve for this session",
             "允许一次","允許一次","仅允许一次","僅允許一次","仅本次允许","始终允许","一律允許",
             "仅允许这一次","允许这一次","允许此对话","允许本次对话使用","在此对话中允许","在這個對話中允許","在本次会话中允许","批准一次":return .specific
        case "deny","decline","reject","don't allow","do not allow","don't approve","deny once",
             "拒绝","拒絕","不允许","不允許","不同意","不批准":return .deny
        case "cancel","取消","not now","以后再说","稍後再說":return .cancel
        default:break
        }
        switch agent {
        case .openAI:
            if ["yes, proceed","是，继续","是，繼續","yes, allow","是的，继续","是，继续执行"].contains(v) {return .proceed}
            if v.hasPrefix("no, and tell codex") || v.hasPrefix("否，并告诉") || v.hasPrefix("否，並告訴") {return .decline}
            if ["approval options","审批选项","核准選項"].contains(v) {return .option}
        case .gemini,.antigravity:
            if ["allow this action","允许此操作","允許這項操作","confirm this action","确认此操作",
                "確認這項操作","confirm form submit","确认提交表单","確認提交表單"].contains(v) {return .action}
            if ["continue","submit","confirm","继续","繼續","提交","确认","確認"].contains(v) {return .confirm}
            if ["do not allow this action","不允许此操作","不允許這項操作"].contains(v) {return .deny}
        case .claude:
            if ["allow for 30 days","允许 30 天","允許 30 天","allow for this conversation",
                "allow for session","允许本次会话","本次会话允许","此会话中允许"].contains(v) {return .specific}
        }
        return nil
    }

    var isApprove:Bool {[.allow,.specific,.proceed,.confirm].contains(self)}
    var isDeny:Bool {[.deny,.cancel,.decline].contains(self)}

    static func isAlwaysAllow(_ label:String)->Bool {
        let v=label.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return v.contains("always") || v.contains("始终") || v.contains("一律") || v.contains("30 day") || v.contains("30 天")
    }

    // Recognition is broader than authorization. Session, conversation,
    // persistent and generic confirmation options may identify a dialog,
    // but must never become Orbit's one-time Allow action.
    struct Label:Equatable {
        let kind:PermissionControl
        let text:String
        let button:Bool
        var once:Bool {
            guard button else {return false}
            switch kind {
            case .allow,.proceed:return true
            case .specific:
                return ["allow once","allow this time","allow just once","approve once",
                        "允许一次","允許一次","仅允许一次","僅允許一次","仅本次允许",
                        "仅允许这一次","允许这一次","批准一次"].contains(text)
            case .action:return ["allow this action","允许此操作","允許這項操作"].contains(text)
            default:return false
            }
        }
        init?(_ texts:[String],agent:Agent,enabled:Bool?,button:Bool) {
            guard enabled != false,texts.allSatisfy({$0.utf8.count<=180}) else {return nil}
            let values=texts.map{$0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}
                .filter{!$0.isEmpty}
            guard let text=values.first(where:{PermissionControl.match($0,for:agent) != nil}),
                  let key=PermissionControl.match(text,for:agent) else {return nil}
            kind=key;self.text=text
            // An AXHelp or description can contradict a short visible title.
            // Ambiguous and disabled controls cannot be pressed.
            self.button=button && enabled==true && values.allSatisfy{$0==text}
        }
    }
    static func pair(_ labels:[Label])->(allow:Int,deny:Int)? {
        let allow=labels.indices.filter{labels[$0].once}
        let deny=labels.indices.filter{labels[$0].button && labels[$0].kind.isDeny}
        guard allow.count==1,deny.count==1,matches(Set(labels.map(\.kind))) else {return nil}
        return (allow[0],deny[0])
    }

    static func matches(_ keys:Set<Self>)->Bool {
        if keys.contains(.deny) && !keys.isDisjoint(with:[.allow,.specific,.option,.action]) {return true}
        if keys.contains(.cancel) && !keys.isDisjoint(with:[.allow,.specific]) {return true}
        if keys.contains(.proceed) && keys.contains(.decline) {return true}
        return keys.contains(.action) && keys.contains(.confirm) && !keys.isDisjoint(with:[.cancel,.deny])
    }
}

struct PermissionRequest:Equatable {
    let agent:Agent
    let pid:pid_t
    let window:AXUIElement
    let control:AXUIElement
    let link:URL?
    let title:String
    let allowControl:AXUIElement?
    let denyControl:AXUIElement?
    var label:String {title.isEmpty || defaults.bool(forKey:"private") ? agent.rawValue:title}
    fileprivate var group:AXUIElement?
    fileprivate var allowLabel:PermissionControl.Label?,denyLabel:PermissionControl.Label?
    fileprivate var webArea:AXUIElement?
    fileprivate var windowTag:Data?,pageTag:Data?
    var canActInPlace:Bool {allowControl != nil && denyControl != nil}

    init(agent:Agent,pid:pid_t,window:AXUIElement,control:AXUIElement,link:URL?,title:String,
         allowControl:AXUIElement?=nil,denyControl:AXUIElement?=nil) {
        self.agent=agent;self.pid=pid;self.window=window;self.control=control
        self.link=link;self.title=title
        self.allowControl=allowControl;self.denyControl=denyControl
    }

    static func ==(a:Self,b:Self)->Bool {
        a.agent==b.agent && a.pid==b.pid && CFEqual(a.window,b.window) &&
            CFEqual(a.control,b.control) && a.title==b.title && a.group==b.group &&
            a.allowControl==b.allowControl && a.denyControl==b.denyControl &&
            a.allowLabel==b.allowLabel && a.denyLabel==b.denyLabel &&
            a.webArea==b.webArea && a.windowTag==b.windowTag && a.pageTag==b.pageTag
    }

    // Construct a navigation-only URL from a trusted app route and UUID.
    // Never open a URL supplied by a button, a message or the page itself.
    static func destination(_ agent:Agent,document:URL?,title:String,jobs:[Job])->URL? {
        if agent == .claude,let u=document,u.scheme=="https",u.host=="claude.ai",
           u.pathComponents.count==3,u.pathComponents[1]=="chat",let id=UUID(uuidString:u.lastPathComponent) {
            return URL(string:"claude://claude.ai/chat/"+id.uuidString.lowercased())
        }
        guard agent == .openAI else {return nil}
        if let u=document,u.scheme=="codex",u.host=="threads",u.pathComponents.count==2,
           let id=UUID(uuidString:u.lastPathComponent) {return URL(string:"codex://threads/"+id.uuidString.lowercased())}
        // Never guess from the most recent turn or from the only running task.
        let threads=jobs.filter{$0.agent == .openAI && !$0.title.isEmpty &&
            (title==$0.title || title==$0.title+" – ChatGPT" || title=="ChatGPT - "+$0.title)}
        guard threads.count==1,let id=threads[0].threadID else {return nil}
        return URL(string:"codex://threads/"+id.uuidString.lowercased())
    }

    // Explicit user-clicked in-place decision. Re-validates process identity,
    // window ownership and live control label before pressing the AX control.
    func decide(_ approve:Bool,completion:@escaping(Bool)->Void) {
        guard let target=approve ? allowControl:denyControl,
              let app=NSRunningApplication(processIdentifier:pid),
              agent.matches(bundleIdentifier:app.bundleIdentifier),
              AXIsProcessTrusted() else {
            DispatchQueue.main.async {completion(false)}
            return
        }
        PermissionObserver.queue.async {
            guard !app.isTerminated,PermissionScan.isLiveDecision(self,approve:approve),!app.isTerminated else {
                DispatchQueue.main.async {completion(false)}
                return
            }
            let ok=AXUIElementPerformAction(target,kAXPressAction as CFString) == .success
            DispatchQueue.main.async {completion(ok)}
        }
    }

    func reveal() {
        guard let app=NSRunningApplication(processIdentifier:pid),
              agent.matches(bundleIdentifier:app.bundleIdentifier,name:app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent),
              AXIsProcessTrusted() else {return}
        let target=app.bundleURL,route=self.link
        PermissionObserver.queue.async {
            let exists=PermissionScan.isLive(self)
            if exists {
                if Access.attr(window,kAXMinimizedAttribute) as? Bool == true {
                    AXUIElementSetAttributeValue(window,kAXMinimizedAttribute as CFString,kCFBooleanFalse)
                }
                AXUIElementPerformAction(window,kAXRaiseAction as CFString)
                AXUIElementPerformAction(control,"AXScrollToVisible" as CFString)
            }
            DispatchQueue.main.async {
                guard !app.isTerminated else {return}
                if !exists,let link=route,let url=target {
                    NSWorkspace.shared.open([link],withApplicationAt:url,configuration:NSWorkspace.OpenConfiguration())
                } else if exists {
                    app.unhide()
                    app.activate(options:[])
                }
            }
        }
    }
}

enum Attention:Equatable {
    case permission(PermissionRequest)
    case question(Job,String)

    static func ==(lhs:Self,rhs:Self)->Bool {
        switch (lhs,rhs) {
        case let (.permission(a),.permission(b)):return a==b
        case let (.question(a,x),.question(b,y)):
            return a.agent==b.agent && a.id==b.id && a.threadID==b.threadID && x==y &&
                a.codexQuestion==b.codexQuestion
        default:return false
        }
    }

    var agent:Agent {
        switch self {
        case .permission(let request):return request.agent
        case .question(let job,_):return job.agent
        }
    }
    var headline:String {
        switch self {
        case .permission:return tr("需要你确认权限","Permission needed")
        case .question:return tr("需要你回答","Waiting for your answer")
        }
    }
    var caption:String {
        switch self {
        case .permission(let request):
            return request.label==agent.rawValue ? tr("点按返回任务查看请求","Open the task to review"):request.label
        case .question(let job,_):return job.displayTitle
        }
    }
    var codex:Bool {
        if case .question(let job,_)=self {return job.isCodex}
        return false
    }
    var name:String {
        if case .question(let job,_)=self {return job.app}
        return agent.rawValue
    }
    var symbol:String {
        if case .question=self {return "questionmark.bubble"}
        return "lock.shield"
    }
    var action:String {
        if case .question=self {return tr("回答","Reply")}
        return tr("查看","View")
    }
    func reveal() {
        switch self {
        case .permission(let request):request.reveal()
        case .question(let job,_):
            if job.isGravity {
                Agent.antigravity.openApp()
                return
            }
            if job.isClaudeCode {job.agent.openApp();return}
            guard let id=job.threadID,let url=URL(string:"codex://threads/"+id.uuidString.lowercased()),
                  let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.openAI.bundle) else {return}
            NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration())
        }
    }
}

// Scan a bounded tail of each window, on a utility queue. Descend into
// containers only. In particular do not query AXValue on message text.
enum PermissionScan {
    // A client can reuse controls while navigating between tasks. Bind each
    // request to the actual AX documents, independently of navigation hints.
    // Never retain their raw URLs, query strings or stable cross-launch IDs.
    private static let key=SymmetricKey(size:.bits256)
    private static func documentTag(_ raw:CFTypeRef?)->Data? {
        guard let value=(raw as? URL)?.absoluteString ?? raw as? String,!value.isEmpty else {return nil}
        return Data(HMAC<SHA256>.authenticationCode(for:Data(value.utf8),using:key))
    }
    private static func sameDocument(_ request:PermissionRequest)->Bool {
        documentTag(Access.attr(request.window,kAXDocumentAttribute))==request.windowTag &&
            documentTag(request.webArea.flatMap{Access.attr($0,"AXURL")})==request.pageTag
    }
    private static let controls:Set<String>=[kAXButtonRole,kAXRadioButtonRole,kAXPopUpButtonRole,"AXMenuButton"]
    private static let containers:Set<String>=[kAXWindowRole,kAXSheetRole,kAXGroupRole,kAXScrollAreaRole,
        kAXSplitGroupRole,kAXListRole,kAXRowRole,"AXWebArea","AXDialog","AXRadioGroup","AXTabGroup"]
    private static let attributes=[kAXEnabledAttribute,kAXDescriptionAttribute,kAXTitleAttribute,kAXHelpAttribute] as CFArray
    private static func label(_ node:AXUIElement,_ agent:Agent,role:String)->PermissionControl.Label? {
        var values:CFArray?
        guard AXUIElementCopyMultipleAttributeValues(node,attributes,[],&values) == .success,
              let list=values as? [Any] else {return nil}
        return PermissionControl.Label(list.dropFirst().compactMap{$0 as? String},agent:agent,
                                       enabled:list.first as? Bool,button:role==kAXButtonRole)
    }
    static func isLiveDecision(_ request:PermissionRequest,approve:Bool)->Bool {
        guard let parent=request.group,let allow=request.allowControl,let deny=request.denyControl,
              let yes=request.allowLabel,let no=request.denyLabel,!CFEqual(allow,deny),
              let current=read(request.agent,request.pid,[]),current.contains(request) else {return false}
        // Both buttons must still have the exact same immediate parent, PID,
        // owning window and labels. Check the selected button last.
        let buttons=approve ? [(deny,no),(allow,yes)]:[(allow,yes),(deny,no)]
        for (node,expected) in buttons {
            var owner:pid_t=0
            guard AXUIElementGetPid(node,&owner) == .success,owner==request.pid,
                  let actual=Access.attr(node,kAXParentAttribute),CFEqual(parent,actual),
                  belongs(node,to:request.window),Access.text(node,kAXRoleAttribute)==kAXButtonRole,
                  label(node,request.agent,role:kAXButtonRole)==expected else {return false}
        }
        return sameDocument(request)
    }
    static func isLive(_ request:PermissionRequest)->Bool {
        let control=request.control
        let role=Access.text(control,kAXRoleAttribute)
        return controls.contains(role) && label(control,request.agent,role:role) != nil &&
            belongs(control,to:request.window) && sameDocument(request)
    }
    private static func belongs(_ control:AXUIElement,to expectedWindow:AXUIElement)->Bool {
        guard let window=Access.attr(control,kAXWindowAttribute) else {return false}
        if CFEqual(window,expectedWindow) {return true}
        guard CFGetTypeID(window)==AXUIElementGetTypeID() else {return false}
        let sheet=unsafeBitCast(window,to:AXUIElement.self)
        guard Access.text(sheet,kAXRoleAttribute)==kAXSheetRole,
              let parent=Access.attr(sheet,kAXParentAttribute) else {return false}
        return CFEqual(parent,expectedWindow)
    }
    private static func children(_ node:AXUIElement,restricted:inout Set<AXUIElement>)->[AXUIElement] {
        var count=0,items:CFArray?
        guard AXUIElementGetAttributeValueCount(node,kAXChildrenAttribute as CFString,&count) == .success,count>0,
              AXUIElementCopyAttributeValues(node,kAXChildrenAttribute as CFString,max(0,count-32),min(count,32),&items) == .success else {return []}
        let children=items as? [AXUIElement] ?? []
        if children.count != count {restricted.insert(node)}
        return children
    }
    private struct Scope {
        let webArea:AXUIElement?
        let title:String
        var nodes=[AXUIElement]()
        var labels=[PermissionControl.Label]()
        var anchor:AXUIElement?
    }
    static func read(_ agent:Agent,_ pid:pid_t,_ jobs:[Job],prior:[PermissionRequest]=[])->[PermissionRequest]? {
        let root=Access.app(pid)
        guard let windows=Access.attr(root,kAXWindowsAttribute) as? [AXUIElement] else {return nil}
        var prompts=[PermissionRequest]()
        let clock=ProcessInfo.processInfo,deadline=clock.systemUptime+0.25
        for window in windows.prefix(5) {
            var stack:[(AXUIElement,AXUIElement?,Int,AXUIElement?,String)]=[(window,nil,0,nil,"")]
            var scopes=[AXUIElement:Scope](),order=[AXUIElement](),restricted=Set<AXUIElement>()
            var count=0
            while count<210,clock.systemUptime<deadline,let (node,parent,depth,area,title)=stack.popLast() {
                count+=1
                let role=Access.text(node,kAXRoleAttribute)
                // A separate remember/scope selector may change the meaning
                // of a generic Allow. Leave that whole group to the client.
                if let parent,[kAXCheckBoxRole,kAXRadioButtonRole,kAXPopUpButtonRole,"AXMenuButton"].contains(role) {
                    restricted.insert(parent)
                }
                if controls.contains(role) || role=="AXHeading" {
                    guard let parent,let match=label(node,agent,role:role),
                          role != "AXHeading" || match.kind == .action else {continue}
                    // Finish each direct sibling group before picking actions.
                    // Bubbling button labels into a common ancestor could join
                    // a denial on one card to the approval on another.
                    if scopes[parent]==nil {
                        order.append(parent)
                        scopes[parent]=Scope(webArea:area,title:title)
                    }
                    scopes[parent]?.nodes.append(node)
                    scopes[parent]?.labels.append(match)
                    if role != "AXHeading",scopes[parent]?.anchor==nil {scopes[parent]?.anchor=node}
                } else if containers.contains(role) && depth<30 {
                    let web=role=="AXWebArea"
                    let name=web ? Access.text(node,kAXTitleAttribute):title
                    for child in children(node,restricted:&restricted) {stack.append((child,node,depth+1,web ? node:area,name))}
                }
            }
            restricted.formUnion(stack.compactMap{$0.1})
            var windowName:String?
            for group in order {
                guard let scope=scopes[group],let anchor=scope.anchor,
                      PermissionControl.matches(Set(scope.labels.map(\.kind))) else {continue}
                if scope.title.isEmpty,windowName==nil {windowName=Access.text(window,kAXTitleAttribute)}
                let name=scope.title.isEmpty ? (windowName ?? ""):scope.title
                let page=scope.webArea.flatMap{Access.attr($0,"AXURL")}
                let link=PermissionRequest.destination(agent,document:page as? URL,title:name,jobs:jobs)
                let caption=[agent.rawValue,"ChatGPT","Gemini","Antigravity","Claude"].contains(name) ? "":
                    String(name.prefix(90)).replacingOccurrences(of:"\n",with:" ")
                let pair=restricted.contains(group) ? nil:PermissionControl.pair(scope.labels)
                var item=PermissionRequest(agent:agent,pid:pid,window:window,control:anchor,link:link,title:caption,
                                           allowControl:pair.map{scope.nodes[$0.allow]},denyControl:pair.map{scope.nodes[$0.deny]})
                item.group=group
                item.webArea=scope.webArea
                item.windowTag=documentTag(Access.attr(window,kAXDocumentAttribute))
                item.pageTag=documentTag(page)
                item.allowLabel=pair.map{scope.labels[$0.allow]}
                item.denyLabel=pair.map{scope.labels[$0.deny]}
                prompts.append(item)
            }
            if !stack.isEmpty {
                // A bounded scan may miss an earlier group in the same window.
                for old in prior where CFEqual(old.window,window) {
                    guard clock.systemUptime<deadline else {break}
                    if let group=old.group,scopes[group]==nil,isLive(old) {prompts.append(old)}
                }
            }
        }
        return prompts
    }
}

// One observer per running client. Coalesce UI events; no timer while idle.
// A pending request or a known background job also gets a slow fallback
// check because web views may omit AX events when minimized.
final class PermissionObserver {
    static let queue=DispatchQueue(label:"local.orbit.permissions",qos:.utility)
    let agent:Agent,pid:pid_t
    private let change:([PermissionRequest])->Void
    private var hook:AXObserver?
    private var pending:DispatchWorkItem?
    private var fallback:Timer?
    private var scanning=false,again=false,background=false
    private var jobs=[Job]()
    private var last=[PermissionRequest]()
    private var nextScan=0.0

    init(_ agent:Agent,_ pid:pid_t,change:@escaping([PermissionRequest])->Void) {
        self.agent=agent;self.pid=pid;self.change=change
        Self.queue.async { [weak self] in
            var observer:AXObserver?
            guard AXObserverCreate(pid,{ _,_,_,context in
                guard let context else {return}
                Unmanaged<PermissionObserver>.fromOpaque(context).takeUnretainedValue().schedule()
            },&observer) == .success,let observer,let self else {return}
            let root=Access.app(pid)
            for name in [kAXSheetCreatedNotification,kAXWindowCreatedNotification,kAXLayoutChangedNotification,
                         kAXCreatedNotification,kAXUIElementDestroyedNotification,kAXFocusedUIElementChangedNotification] {
                AXObserverAddNotification(observer,root,name as CFString,Unmanaged.passUnretained(self).toOpaque())
            }
            DispatchQueue.main.async {
                self.hook=observer
                CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
                self.schedule()
                // Some clients build the initial accessibility tree after launch
                // without posting a window-created event. Recheck just once.
                DispatchQueue.main.asyncAfter(deadline:.now()+2) { [weak self] in
                    guard let self,self.jobs.isEmpty,self.last.isEmpty else {return}
                    self.schedule()
                }
            }
        }
    }

    func update(background:Bool,jobs:[Job]) {
        guard background != self.background || jobs != self.jobs else {return}
        self.background=background;self.jobs=jobs
        if background {schedule()}
        else {
            pending?.cancel();pending=nil
            again=false
            last.removeAll()
        }
        reconcileTimer()
    }
    private func reconcileTimer() {
        guard background && (!jobs.isEmpty || !last.isEmpty) else {fallback?.invalidate();fallback=nil;return}
        guard fallback==nil else {return}
        let timer=Timer(timeInterval:3,repeats:true){[weak self] _ in self?.schedule()}
        timer.tolerance=0.4
        RunLoop.main.add(timer,forMode:.common)
        fallback=timer
    }
    private func schedule() {
        guard background,pending==nil else {return}
        if scanning {again=true;return}
        let work=DispatchWorkItem { [weak self] in self?.scan() }
        pending=work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.16,nextScan-ProcessInfo.processInfo.systemUptime),execute:work)
    }
    private func scan() {
        pending=nil
        guard background,!scanning,AXIsProcessTrusted() else {return}
        scanning=true
        let agent=agent,pid=pid,jobs=jobs,prior=last
        Self.queue.async { [weak self] in
            let requests=autoreleasepool {PermissionScan.read(agent,pid,jobs,prior:prior)}
            DispatchQueue.main.async {
                guard let self else {return}
                self.scanning=false
                self.nextScan=ProcessInfo.processInfo.systemUptime+1.25
                if self.background,let requests,self.last != requests {
                    self.last=requests
                    self.change(requests)
                    self.reconcileTimer()
                }
                if self.again {self.again=false;self.schedule()}
            }
        }
    }
    deinit {
        pending?.cancel()
        fallback?.invalidate()
        if let hook {CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(hook),.commonModes)}
    }
}
