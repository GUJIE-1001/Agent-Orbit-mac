import AppKit

final class Controller:NSObject,NSApplicationDelegate {
    private lazy var window=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private lazy var canvas=IslandView(self)
    private let tokenQueue=DispatchQueue(label:"local.island.tokens",qos:.utility)
    private let index=TokenIndex()
    private var indexing=false
    private var pendingScan=false
    private lazy var accountDue:Date=testing ? .distantFuture:.distantPast
    private var readingAccount=false
    var pendingAccount:Bool {readingAccount && book.account==nil && span != .today}
    private(set) var book=TokenBook()
    private(set) var indexed=false
    private(set) var span:TokenSpan = .week
    private(set) var filter:Agent?
    private var chat=GeminiLedger()
    private var replies=[ResultEvent]()
    private var seeded=false
    private let ledgerKey="geminiTokenLedger"
    private var claudeLedger=ClaudeLedger()
    private let claudeKey="claudeTokenLedger"
    private var lastPlanCheck=Date.distantPast
    private(set) var claudePlan:String?
    func membership(_ a:Agent)->String? {
        if a == .claude,let claudePlan {return claudePlan}
        if a == .gemini,showingGravity,let tag=gravity?.googleTag,tag==data.gemini?.googleTag,
           gravity?.valid==true,let plan=data.gemini?.plan {return plan}
        return overviewQuota(a)?.plan
    }
    private var back:Page = .desk
    private let monitor=Monitor()
    private let windows=WindowTracker()
    let visible=VisibleStatus()
    let sync=UsageSync()
    private var nativeGemini:Quota?
    private(set) var showingGravity=false
    private(set) var gravity:Quota?
    private(set) var gravityBusy=false
    private(set) var gravityError:AntigravityUsage.Failure?
    private var gravityAttempt=Date.distantPast
    func overviewQuota(_ agent:Agent)->Quota? {
        if agent == .claude,let claudePlan,let cached=data.claude?.plan,cached != claudePlan {return nil}
        return agent == .gemini && showingGravity ? gravity:data.quota(agent)
    }
    func selectGravity(_ active:Bool) {
        showingGravity=active
        if active {refreshGravity()} else {syncPlanIfNeeded()}
        redraw()
    }
    private func refreshGravity(manual:Bool=false) {
        guard !testing,!gravityBusy,showingGravity,page == .desk,
              manual || -gravityAttempt.timeIntervalSinceNow>=180 else {return}
        let tag=data.gemini?.googleTag
        gravityAttempt=Date()
        gravityBusy=true
        redraw()
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result=AntigravityUsage.read(matching:tag)
            DispatchQueue.main.async {
                guard let self else {return}
                self.gravityBusy=false
                switch result {
                case let .success(q):self.gravity=q;self.gravityError=nil
                case let .failure(problem):self.gravity=nil;self.gravityError=problem
                }
                if self.showingGravity && self.page == .desk {
                    if tag != self.data.gemini?.googleTag {self.refreshGravity(manual:true)}
                    self.redraw()
                }
            }
        }
    }
    private var foreground:Agent?
    private var exposed:Agent?
    private var compactVisible=false
    private var idleNotch:IdleNotch?
    private var showPanel:Bool {page != .mini || compactVisible}
    private var secondary=[Job]()
    private var outside:Any?
    private var mainTimer:Timer?,deskTimer:Timer?,probeTimer:Timer?,bannerTimer:Timer?
    private var tick=0
    private var probePeriod:Double=0
    private var lastAccess=false
    private var hasUsageWindow=false
    private var queued=[Notice]()
    private var permissionObservers=[Agent:PermissionObserver]()
    private var permissions=[Agent:[PermissionRequest]]()
    private var waiting=[Attention]()
    private var acknowledged=[Attention]()
    var pendingRequest:Attention? {waiting.first}
    #if VERIFY
    private let testing=true
    #else
    private let testing=false
    #endif
    private var foregroundID:String?
    private var previousSync=Date.distantPast
    private var dispatched=[String:Date]()
    private var lastAuto:Date = .distantPast
    private(set) var top:CGFloat=38, cutout:CGFloat=221
    private(set) var page=Page.mini
    private(set) var notice:Notice?
    private(set) var data=Snapshot()
    private(set) var focus:Agent = .openAI
    private(set) var memory:MemorySample?
    private(set) var recent=[ResultEvent]()
    private var synced=false
    private(set) var loading=false
    private(set) var detail=false
    var tokensBusy:Bool {!indexed && indexing}
    var jobs:[Job] {data.jobs+secondary.filter{job in !data.jobs.contains{$0.agent==job.agent}}}

    func applicationDidFinishLaunching(_ notification:Notification) {
        let args=CommandLine.arguments
        if args.contains("--status") {
            print("Accessibility:",visible.enabled,"Gemini link:",UsageSocket().ping())
            for a in Agent.allCases {
                let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:a.bundle)
                print(a.rawValue,url?.lastPathComponent ?? "unavailable")
            }
            exit(0)
        }
        if !testing,let bundle=Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier:bundle).contains(where:{$0.processIdentifier != getpid()}) {
            NSApp.terminate(nil);return
        }
        window.prepare(canvas)
        monitor.history={ [weak self] previous in self?.seed(previous) }
        monitor.callback={ [weak self] snap,events in self?.receive(snap,events) }
        monitor.liveDone={ [weak self] _ in
            guard let self=self else {return}
            self.loading=false
            if self.page == .desk {self.redraw()}
        }
        visible.result={ [weak self] list,out in
            guard let self=self else {return}
            self.secondary=list
            self.handle(out)
            self.updateJobs()
            self.configureTimers()
        }
        data.gemini=GeminiUsage.cached()
        visible.membership={ [weak self] value in
            guard let self,value != self.claudePlan else {return}
            self.claudePlan=value
            self.recordClaude()
            if self.page == .desk {self.redraw()}
        }
        if !testing {
            if defaults.object(forKey:"geminiWeeklyBasis") != nil {defaults.removeObject(forKey:"geminiWeeklyBasis")}
            if let stored=defaults.data(forKey:ledgerKey),
               let prior=try? PropertyListDecoder().decode(GeminiLedger.self,from:stored) {
                chat=prior
                book.chat=chat.totals()
            }
            if let stored=defaults.data(forKey:claudeKey),
               let prior=try? PropertyListDecoder().decode(ClaudeLedger.self,from:stored) {
                claudeLedger=prior
                book.claudeChat=prior.totals()
            }
            monitor.chatSince=max(chat.last ?? .distantPast,Date().addingTimeInterval(-7*86400))
        }
        // Retain a known weekly boundary across restarts. A different default
        // Google account in Chrome must not silently replace the desktop meter.
        nativeGemini=data.gemini
        sync.reference={ [weak self] in self?.nativeGemini }
        sync.onState={ [weak self] in
            self?.configureTimers()
            if self?.page == .desk && self?.sync.querying==true {self?.redraw()}
        }
        sync.report={ [weak self] q,err,reason in
            guard let self=self else {return}
            if let q=q {
                let old=self.data
                let reading=GeminiUsage.resolved(q,previous:old.gemini)
                self.data.gemini=reading
                GeminiUsage.cache(reading)
                self.recordChats()
                self.checkQuota(old)
                if reading.googleTag != old.gemini?.googleTag {
                    self.gravityAttempt = .distantPast
                    if reading.googleTag != nil {self.refreshGravity()}
                }
            } else if err == .signin || err == .account {
                self.data.gemini?.googleTag=nil
                self.gravity?.googleTag=nil
            } else if err == .offline && reason == .manual && self.hasUsageWindow && self.visible.enabled {
                self.nativeRefresh()
            }
            self.configureTimers()
            if self.page == .desk || (q != nil && self.page == .mini && self.focus == .gemini) {self.redraw()}
        }
        visible.usage={ [weak self] quota,window in
            guard let self=self else {return}
            self.hasUsageWindow=window
            guard let input=quota,input.valid else {
                return
            }
            let old=self.data
            let reading=GeminiUsage.resolved(input,previous:old.gemini)
            self.nativeGemini=reading
            // A stale settings page must never revert a newer Chrome measurement.
            if let current=old.gemini,current.live,current.valid,
               reading.date.timeIntervalSince(current.date)<45,reading.plan==current.plan,
               UsageSocket.consistent(current,with:reading) {
                return
            }
            if let prev=old.gemini,prev.primary == reading.primary,prev.week == reading.week,prev.plan==reading.plan,
               abs(reading.date.timeIntervalSince(prev.date))<60 {
                return
            }
            self.data.gemini=reading
            GeminiUsage.cache(reading)
            self.recordChats()
            self.checkQuota(old)
            if self.page == .desk || (self.page == .mini && self.focus == .gemini) {self.redraw()}
        }
        windows.changed={ [weak self] agent in
            guard let self=self else {return}
            self.exposed=agent
            self.syncAttention()
            if self.page == .mini {self.resetFocus()}
            self.configureTimers()
        }
        activeChanged()
        #if VERIFY
        verify(args)
        return
        #else
        let nc=NSWorkspace.shared.notificationCenter
        nc.addObserver(self,selector:#selector(activeChanged),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        for event in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didHideApplicationNotification,NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(self,selector:#selector(clientWindowsChanged(_:)),name:event,object:nil)
        }
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.didWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(pauseHover),name:NSWorkspace.screensDidSleepNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.screensDidWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(resetHover),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(environmentChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        sync.checkConnection()
        show(.mini)
        monitor.refresh()
        // Opt-in once during installation. A normal idle launch only pings
        // the local host and makes no usage query.
        if args.contains("--initial-sync") {sync.manual()}
        mainTimer=timer(60,5){[weak self] in
            guard let self=self else {return}
            self.monitor.refresh()
            if !self.sync.connected || self.hasUsageWindow {self.visible.readGemini()}
            if self.page.dashboard {self.loadTokens()}
            if self.page == .desk {
                self.visible.readClaudePlan()
                if self.showingGravity {self.refreshGravity()}
            }
            if self.page == .tokens {self.loadAccount()}
            self.configureTimers()
        }
        #endif
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show(.desk);return true
    }
    @objc private func clientWindowsChanged(_ event:Notification) {
        guard let app=event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              Agent.find(app.bundleIdentifier) != nil else {return}
        windows.refresh(accessibility:visible.enabled)
        refreshPermissionClients()
    }
    @objc private func activeChanged() {
        let id=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if id==Bundle.main.bundleIdentifier {return}
        let changed=foregroundID != nil && foregroundID != id
        let lastApp=foreground
        foregroundID=id
        foreground=Agent.find(id)
        if changed && page.expanded {show(.mini)}
        if page == .mini {resetFocus()}
        if !testing {
            windows.refresh(accessibility:visible.enabled)
            refreshPermissionClients()
            if lastApp == .claude && foreground != .claude {visible.probe(.claude,hasCodex:true)}
            if foreground == .gemini || lastApp == .gemini {visible.readGemini()}
            if foreground == .claude {
                visible.readClaudePlan()
                visible.probe(.claude,hasCodex:true)
            }
            configureTimers()
        }
    }
    private func resetFocus(relayout:Bool=true) {
        let target=WindowVisibility.target(front:foreground,exposed:exposed,running:pendingRequest?.agent ?? jobs.first?.agent)
        let wasVisible=compactVisible,old=focus
        compactVisible=target != nil
        if let target=target {focus=target}
        guard relayout else {return}
        if wasVisible != compactVisible {layout()}
        else if old != focus {redraw()}
    }
    @objc private func pauseHover() {
        idleNotch?.disarm()
        idleNotch=nil
    }
    @objc private func resetHover() {
        guard idleNotch != nil else {return}
        pauseHover()
        layout()
    }
    @objc private func environmentChanged() {
        pauseHover()
        activeChanged()
        if page != .banner {show(.mini)} else {layout()}
        if -previousSync.timeIntervalSinceNow > 8 {monitor.refresh()}
    }
    private func timer(_ interval:TimeInterval,_ tolerance:TimeInterval,_ call:@escaping()->Void)->Timer {
        let t=Timer(timeInterval:interval,repeats:true){_ in call()}
        t.tolerance=tolerance
        RunLoop.main.add(t,forMode:.common)
        return t
    }
    func configureTimers() {
        if testing {return}
        let liveClocks=page == .tasks && !jobs.isEmpty
        let interval:TimeInterval=liveClocks ? 1:3
        if !page.dashboard || deskTimer?.timeInterval != interval {
            deskTimer?.invalidate();deskTimer=nil
        }
        if page.dashboard && deskTimer==nil {
            deskTimer=timer(interval,0.12){[weak self] in
                guard let self else {return}
                self.tick+=1
                if self.page == .tasks {self.canvas.updateClocks()}
                if interval==1 && self.tick%3 != 0 {return}
                let before=self.memory
                let now=MemorySample.read()
                self.memory=now
                let detailsChanged=self.detail && before?.details != now?.details
                if detailsChanged || before?.value != now?.value || before?.pressure != now?.pressure {self.canvas.updateMemory()}
                if !self.jobs.isEmpty {self.loadTokens(full:false)}
            }
        }
        let enabled=visible.enabled
        if enabled != lastAccess {
            lastAccess=enabled
            windows.refresh(accessibility:enabled)
            refreshPermissionClients()
            if enabled {
                visible.readGemini()
                visible.probe(.claude,hasCodex:true)
            } else {hasUsageWindow=false;visible.clear()}
        }
        let frontVisible=foreground != nil && foreground == exposed
        let period:Double
        if !enabled {period=0}
        else if (frontVisible && foreground == .claude) || visible.active {period=1.5}
        else if (frontVisible && foreground == .openAI && !data.jobs.contains(where:{$0.agent == .openAI})) ||
                (!sync.connected && ((frontVisible && foreground == .gemini) || page == .desk)) {period=3}
        else {period=0}
        if period == probePeriod {return}
        probePeriod=period
        probeTimer?.invalidate()
        probeTimer=nil
        guard period>0 else {return}
        probeTimer=timer(period,period/7){ [weak self] in
            guard let self=self else {return}
            if self.visible.enabled != self.lastAccess {self.configureTimers();return}
            guard self.lastAccess else {return}
            if !self.sync.connected && (self.foreground == .gemini || self.page == .desk) {
                self.visible.readGemini()
            }
            if self.visible.active || self.foreground == .claude || self.foreground == .openAI {
                self.visible.probe(self.foreground,hasCodex:self.data.jobs.contains{$0.agent == .openAI})
            }
        }
    }

    func show(_ next:Page) {
        let old=page
        if old == .banner && next != .banner {
            bannerTimer?.invalidate();bannerTimer=nil
            notice=nil
        }
        if next == .preferences {back=old.dashboard ? old:.desk}
        page=next
        if next == .tokens {loadAccount()}
        if next == .mini {
            detail=false
            resetFocus(relayout:false)
        }
        if next.dashboard && !old.dashboard {
            memory=MemorySample.read()
            if !testing {
                sync.checkConnection()
                visible.readGemini()
                loadTokens()
                if -previousSync.timeIntervalSinceNow > 5 {monitor.refresh()}
            }
        }
        if !page.expanded,let old=outside {NSEvent.removeMonitor(old);outside=nil}
        if !testing && page.expanded && outside==nil {
            outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] _ in
                guard let self,!self.window.frame.contains(NSEvent.mouseLocation) else {return}
                self.show(.mini)
            }
        }
        layout()
        configureTimers()
        if next == .desk && !testing {
            visible.readClaudePlan()
            if showingGravity {refreshGravity()} else {syncPlanIfNeeded()}
        }
        if next == .mini && !queued.isEmpty {advance()}
    }
    func layout() {
        guard let s=WindowVisibility.islandScreen else {pauseHover();window.withdraw(canvas);return}
        var center=s.frame.midX,anchor=s.frame.maxY
        if let a=s.auxiliaryTopLeftArea,let b=s.auxiliaryTopRightArea,s.safeAreaInsets.top>0 {
            cutout=ceil(b.minX-a.maxX)
            center=(a.maxX+b.minX)*0.5
            top=ceil(s.safeAreaInsets.top)
        } else {
            cutout=0;top=34;anchor=s.visibleFrame.maxY
        }
        if !showPanel {
            guard cutout>12,top>3 else {pauseHover();window.withdraw(canvas);return}
            let camera=NSRect(x:center-cutout/2,y:anchor-top,width:cutout,height:top)
            window.withdraw(canvas,to:testing ? nil:camera)
            if idleNotch?.camera != camera {
                pauseHover()
                idleNotch=IdleNotch(camera:camera){[weak self] in self?.show(.desk)}
                if !testing {idleNotch?.arm()}
            }
            return
        }
        let fromOrbit=idleNotch?.hovering==true && page == .desk ? idleNotch?.expanded:nil
        pauseHover()
        let width:CGFloat,height:CGFloat
        switch page {
        case .mini:width=cutout+180;height=top
        case .desk,.tasks,.tokens:
            width=min(s.frame.width-12,max(796,cutout+560))
            height=top+310
        case .preferences:width=max(446,cutout+210);height=top+137
        case .banner:width=max(464,cutout+202);height=top+79
        }
        let desired=NSRect(x:(center-width/2).rounded(),y:anchor-height,width:width,height:height)
        window.display(canvas,page:page,at:desired,testing:testing,fromOrbit:fromOrbit)
        redraw()
    }
    func redraw() {
        guard showPanel,!window.closing else {return}
        canvas.prepareLists()
        canvas.needsDisplay=true
        let text:String
        switch page {
        case .mini:
            if let request=pendingRequest {text=request.name+" · "+request.headline}
            else {text=focus.rawValue+" "+data.overview(focus)+tr("，点按展开工作台",", open dashboard")}
        case .banner where notice?.attention != nil:
            guard let item=notice?.attention else {return}
            text=item.name+" · "+item.headline+" · "+item.caption
        case .preferences:text=tr("设置，语言，退出插件","Settings, language, quit")
        case .tasks:text=tr("进行中","Running")+" \(jobs.count)   "+tr("最近结束","Recent")+" \(recent.count)"
        case .tokens:return // The chart sets its label from the already computed series.
        default:
            text=Agent.allCases.map { a in
                if a == .gemini && showingGravity {
                    let limits=gravity?.limits(a).map{$0.label+" \($0.left)%"} ?? []
                    return ["Antigravity",membership(a),gravityError?.message ?? limits.joined(separator:", ")].compactMap{$0}.joined(separator:" ")
                }
                return a.rawValue+" "+(membership(a) ?? "")+" "+data.overview(a)
            }.joined(separator:", ")
        }
        canvas.setAccessibilityLabel(text)
    }
    func toggle(){show(page == .mini ? .desk:.mini)}
    func closeSettings(){show(back)}
    func toggleMemory(){detail.toggle();canvas.updateMemory()}
    func chooseLanguage(_ english:Bool) {
        Language.english=english
        if !testing {defaults.set(english ? "en":"zh",forKey:"language")}
        redraw()
    }
    func selectSpan(_ s:TokenSpan){span=s;loadAccount();redraw()}
    func selectAgent(_ a:Agent?){filter=a;redraw()}
    private func seed(_ previous:[ResultEvent]) {
        let after=chat.last ?? .distantPast
        replies=previous.filter{$0.at>after && $0.job.agent == .gemini && !$0.job.isGravity}
        recent=Array((previous+book.indexedHistory).sorted{$0.at>$1.at}.prefix(32))
        seeded=true
        recordChats()
        if page == .tasks {redraw()}
    }
    private func recordChats() {
        guard seeded,chat.record(data.gemini,finished:replies,running:data.jobs) else {return}
        book.chat=chat.totals()
        if let date=chat.last {replies.removeAll{$0.at<=date}}
        if !testing,let saved=try? PropertyListEncoder().encode(chat) {defaults.set(saved,forKey:ledgerKey)}
        if page == .tokens || page == .tasks || page == .banner {canvas.updateTokens()}
    }
    private func recordClaude(_ events:[ResultEvent]=[]) {
        let plan=membership(.claude)
        let readings=overviewQuota(.claude) == nil ? []:data.claudeReadings
        guard claudeLedger.record(readings,plan:plan,events:events,code:book.codeTimes) else {return}
        if !testing,let saved=try? PropertyListEncoder().encode(claudeLedger) {defaults.set(saved,forKey:claudeKey)}
        let next=claudeLedger.totals()
        if book.claudeChat != next {
            book.claudeChat=next
            if page.dashboard || page == .banner {canvas.updateTokens()}
        }
    }
    func tokens(for job:Job)->Int? {book.tokens(for:job)}
    func open(_ a:Agent) {
        show(.mini)
        if !testing {a.openApp()}
    }
    func checkUltra() {
        guard !testing,!showingGravity,let q=data.gemini,q.plan?.hasPrefix("Ultra")==true,let week=q.second else {return}
        show(.mini)
        visible.checkGooglePlan { [weak self] plan in
            guard let self, var current=self.data.gemini,current.second?.reset==week.reset,
                  current.plan==q.plan,plan.hasPrefix("Ultra "),GeminiBasis.confirmed(plan) != nil else {return}
            current.plan=plan
            self.data.gemini=current
            GeminiUsage.cache(current)
            self.recordChats()
            if self.page == .desk {self.redraw()}
        }
    }
    private func syncPlanIfNeeded() {
        guard !testing,sync.enabled,-lastPlanCheck.timeIntervalSinceNow>900,
              data.gemini?.googleTag==nil || -(data.gemini?.date ?? .distantPast).timeIntervalSinceNow>900 else {return}
        lastPlanCheck=Date()
        sync.manual()
    }
    func refresh(_ a:Agent) {
        if a == .gemini && showingGravity {refreshGravity(manual:true);return}
        guard !testing else {return}
        if a == .openAI {book.account=nil;accountDue = .distantPast;reload();return}
        monitor.refresh()
        if a == .gemini {
            if sync.enabled {sync.manual()}
            else if visible.enabled {nativeRefresh()}
        } else {visible.readClaudePlan();visible.probe(.claude,hasCodex:true)}
    }
    private func nativeRefresh() {
        visible.readGemini(refresh:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.85){[weak self] in self?.visible.readGemini()}
    }
    // Only the multi-day chart needs the account history. Switching filters
    // shares one in-flight request, with no background polling while closed.
    private func loadAccount() {
        guard page == .tokens,span != .today,!readingAccount,Date()>=accountDue else {return}
        readingAccount=true
        LiveQuery.queue.async { [weak self] in
            let profile=autoreleasepool {LiveQuery.usage().flatMap{AccountTokens($0)}}
            DispatchQueue.main.async {
                guard let self else {return}
                self.readingAccount=false
                self.accountDue=Date().addingTimeInterval(profile == nil ? 90:900)
                self.book.account=profile
                if self.page == .tokens && self.span != .today {self.redraw()}
                else if self.page == .desk {self.canvas.updateTokens()}
            }
        }
    }
    private func loadTokens(full:Bool=true) {
        guard !testing else {return}
        if indexing {pendingScan=pendingScan || full;return}
        indexing=true
        tokenQueue.async { [weak self] in
            guard let self else {return}
            let value=autoreleasepool {self.index.read(full:full)}
            DispatchQueue.main.async {
                var merged=value
                merged.account=self.book.account
                merged.chat=self.book.chat
                merged.claudeChat=self.book.claudeChat
                let codeChanged=self.book.codeTimes != merged.codeTimes
                let tasksChanged=self.book.gravityHistory != merged.gravityHistory || self.book.codeHistory != merged.codeHistory
                if tasksChanged {
                    let others=self.recent.filter{!$0.job.isGravity && !$0.job.isClaudeCode}
                    self.recent=Array((others+merged.indexedHistory).sorted{$0.at>$1.at}.prefix(32))
                }
                let unchangedHistory=self.indexed && self.page == .tokens && self.span != .today &&
                    self.book.account?.latest != nil && self.book.incomplete==merged.incomplete &&
                    self.book.hours[.gemini]==merged.hours[.gemini] && self.book.hours[.claude]==merged.hours[.claude]
                let changed = !unchangedHistory && (!self.indexed || self.book != merged)
                self.book=merged
                if codeChanged && self.claudeLedger.needsCode {self.recordClaude()}
                self.indexed=true
                self.indexing=false
                if tasksChanged && self.page == .tasks {self.redraw()}
                else if changed {self.canvas.updateTokens()}
                if self.pendingScan {self.pendingScan=false;self.loadTokens()}
            }
        }
    }
    func reload() {
        guard !loading && !testing else {return}
        loading=true
        lastAuto=Date()
        monitor.refresh()
        monitor.requestLive()
        if page == .desk {redraw()}
    }
    private func updateJobs(_ paint:Bool=true) {
        syncAttention()
        if page == .tasks || (page == .mini && foreground == .openAI) {configureTimers()}
        if page == .mini {resetFocus()}
        if paint {redraw()}
    }
    private func receive(_ incoming:Snapshot,_ events:[ResultEvent]) {
        var state=incoming
        state.gemini=data.gemini
        let previous=data
        data=state
        let now=Date()
        let minuteChanged=Int(now.timeIntervalSince1970/60) != Int(previousSync.timeIntervalSince1970/60)
        let previousTime=previousSync
        previousSync=now
        let first = !synced
        synced=true
        if !testing {
            sync.update(state.jobs,events)
            if state.claudeReadings.last != previous.claudeReadings.last || state.claude?.plan != previous.claude?.plan {
                recordClaude()
                if state.claude?.plan==nil && !state.claudeReadings.isEmpty {visible.readClaudePlan()}
            }
            if page.dashboard && (state.jobs != previous.jobs || !events.isEmpty) {loadTokens()}
            handle(events)
            if !first || (state.codex.map{abs($0.date.timeIntervalSinceNow)<300} ?? false) {checkQuota(previous)}
            let old = -(state.codex?.date ?? .distantPast).timeIntervalSinceNow > 900
            let reset = (state.codex?.primary ?? state.codex?.week)?.fresh == false
            if !loading && -lastAuto.timeIntervalSinceNow > 1800 &&
                ((first && (old || reset)) || (reset && (foreground == .openAI || page == .desk))) {
                reload()
            }
        }
        // A log timestamp change must not redraw an unrelated 2x panel.
        let needsPaint:Bool
        switch page {
        case .mini:
            let q1=previous.quota(focus), q2=state.quota(focus)
            needsPaint=first || minuteChanged || q1?.primary != q2?.primary || q1?.week != q2?.week ||
                (focus == .gemini && previous.geminiCount != state.geminiCount) || previous.jobs != state.jobs
        case .desk:
            needsPaint=first || minuteChanged || previous.jobs.isEmpty != state.jobs.isEmpty ||
                Agent.allCases.contains { a in
                    let q=previous.quota(a), next=state.quota(a)
                    return q?.primary != next?.primary || q?.week != next?.week || q?.plan != next?.plan ||
                        previous.timestamp(a).map{Int($0.timeIntervalSince1970/60)} != state.timestamp(a).map{Int($0.timeIntervalSince1970/60)}
                }
        case .tasks:
            needsPaint=previous.jobs != state.jobs || !events.isEmpty ||
                (minuteChanged && !Calendar.current.isDateInToday(previousTime))
        case .tokens:
            needsPaint=previous.jobs.isEmpty != state.jobs.isEmpty ||
                (minuteChanged && !Calendar.current.isDate(previousTime,equalTo:now,toGranularity:.hour))
        case .preferences,.banner:needsPaint=false
        }
        updateJobs(needsPaint)
    }
    private func handle(_ entries:[ResultEvent]) {
        guard !entries.isEmpty else {return}
        let ordinary=entries.filter{$0.job.agent == .claude && !$0.job.isClaudeCode && $0.end != .stop && $0.end != .fail}
        if !ordinary.isEmpty {
            recordClaude(ordinary)
            if !testing {
                visible.readClaudePlan()
                if ClaudeLedger.weekly(membership(.claude)) != nil {loadTokens()}
            }
        }
        if !page.dashboard && entries.contains(where:{$0.job.agent == .openAI && $0.end != .stop}) {loadTokens()}
        dispatched=dispatched.filter{-$0.value.timeIntervalSinceNow<1800}
        for e in entries where dispatched[e.job.id]==nil {
            dispatched[e.job.id]=Date()
            if e.job.agent == .gemini && !e.job.isGravity {
                replies.append(e)
                if replies.count>512 {replies.removeFirst(replies.count-512)}
            }
            recent.removeAll{$0.job.id==e.job.id}
            recent.insert(e,at:0)
            if recent.count>32 {recent.removeLast()}
            if e.end != .stop {
                if e.end == .unknown && e.job.agent == .gemini {continue}
                push(.finished(e))
            }
        }
    }
    private func checkQuota(_ old:Snapshot) {
        for agent in Agent.allCases {
            guard let q=data.quota(agent),-q.date.timeIntervalSinceNow<3600 else {continue}
            for limit in [q.first,q.second].compactMap({$0}) where limit.left<=10 {
                let key="alert-\(agent.rawValue)-\(limit.minutes)"
                let mark="\(Int(limit.reset.timeIntervalSince1970))-\(limit.left==0 ? 0:10)"
                if defaults.string(forKey:key) != mark {
                    defaults.set(mark,forKey:key)
                    push(.low(agent,limit))
                }
            }
        }
        if let n=data.geminiCount,n>0,let previous=old.geminiCount,previous<n {push(.over(n))}
    }
    private func refreshPermissionClients() {
        guard !testing else {return}
        let enabled=visible.enabled
        for agent in Agent.allCases {
            let client=enabled ? NSRunningApplication.runningApplications(withBundleIdentifier:agent.bundle).first:nil
            if permissionObservers[agent]?.pid==client?.processIdentifier {continue}
            permissionObservers[agent]=nil
            permissions[agent]=nil
            guard let pid=client?.processIdentifier else {continue}
            permissionObservers[agent]=PermissionObserver(agent,pid) { [weak self] list in
                guard let self,self.permissionObservers[agent]?.pid==pid else {return}
                self.permissions[agent]=list
                self.syncAttention()
            }
        }
        syncAttention()
    }
    private func syncAttention() {
        let front=foreground==exposed ? foreground:nil
        let live=jobs
        for (agent,observer) in permissionObservers {
            if front==agent {permissions[agent]=nil}
            observer.update(background:front != agent,jobs:live.filter{$0.agent==agent})
        }
        var incoming=Agent.allCases.flatMap{permissions[$0] ?? []}.map(Attention.permission)
        for job in data.jobs where job.agent == .openAI && job.threadID != nil {
            if let key=job.questionID {incoming.append(.question(job,key))}
        }
        acknowledged.removeAll{!incoming.contains($0)}
        incoming.removeAll{$0.agent==front || acknowledged.contains($0)}
        guard incoming != waiting else {return}
        let added=incoming.filter{!waiting.contains($0)}
        waiting=incoming
        queued.removeAll{if case .attention(let item)=$0 {return !incoming.contains(item)};return false}
        let urgent=added.map(Notice.attention)
        queued.insert(contentsOf:urgent,at:0)
        if case .attention(let item)=notice {
            if !waiting.contains(item) {dismissBanner()}
        } else if page == .banner,!urgent.isEmpty {
            if let current=notice {queued.append(current)}
            advance()
        } else if page == .mini {
            if !queued.isEmpty {advance()}
            else {resetFocus();redraw()}
        }
    }
    func openRequest(_ item:Attention) {
        guard waiting.contains(item) else {return}
        acknowledged.append(item)
        syncAttention()
        if !testing {item.reveal()}
    }

    private func push(_ message:Notice) {
        if queued.count<8 {queued.append(message)}
        if page == .mini {advance()}
    }
    private func advance() {
        guard !queued.isEmpty else {return}
        display(queued.removeFirst())
    }
    private func display(_ message:Notice) {
        notice=message
        show(.banner)
        if !testing {
            bannerTimer?.invalidate()
            bannerTimer=Timer.scheduledTimer(withTimeInterval:message.attention == nil ? 6:10,repeats:false){[weak self] _ in self?.dismissBanner()}
        }
    }
    func dismissBanner() {show(.mini)}
}
