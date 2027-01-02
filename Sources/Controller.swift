import AppKit

final class Controller:NSObject,NSApplicationDelegate {
    private lazy var window=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private lazy var canvas=IslandView(self)
    private(set) var pulse:PulseStage?
    lazy var presentation=OrbitPresentation(self,testing:testing)
    private lazy var alertView=IslandView(self,alert:true)
    private var alertPanel:TopPanel?
    private var companion:(TopPanel,IslandView)?
    var nativeConnection:Agent?
    private var layoutDepth=0
    func resetMenuListOffset() {canvas.listOffset=0}
    private func companionRail() {
        let edgeVisible=presentation.mode == .edge && page.expanded && page != .providers
        let orbVisible=presentation.mode == .orb && page.expanded
        guard (edgeVisible || orbVisible),let screen=presentation.screen else {
            if let (host,view)=companion {host.withdraw(view);companion=nil}
            return
        }
        let (host,view)=companion ?? (TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false),IslandView(self,rail:true))
        if companion == nil {host.prepare(view);companion=(host,view)}
        let size=orbVisible ? presentation.orbSize:presentation.edgeSize
        let rect=presentation.frame(for:.mini,size:size,screen:screen)
        if host.frame != rect || view.bounds.size != rect.size || !host.isVisible {
            host.display(view,page:.mini,at:rect,testing:testing)
        }
        let label=orbVisible
            ? DisplayMode.orb.title+" · "+(presentation.orbActiveCard?.name ?? "Orbit")
            : DisplayMode.edge.title+" · "+presentation.edgeCards.map(\.name).joined(separator:" · ")
        view.setAccessibilityLabel(label)
        view.glass.install(in:view)
        view.needsDisplay=true
    }
    private var standalone:Bool {presentation.mode == .window}
    private var standaloneHidden:Bool {
        standalone && (NSApp.isHidden || (pulse?.full != true && (presentation.main?.isMiniaturized == true || presentation.main?.isVisible != true)))
    }
    private var canShowAlert:Bool {page == .mini || (standalone && (page.expanded || standaloneHidden) && notice==nil)}
    private var unreadWhileMinimized=0
    private let tokenQueue=DispatchQueue(label:"local.island.tokens",qos:.utility)
    let usageGuard=UsageGuard()
    let output=OutputMonitor()
    let codeActivity=CodeActivity()
    func liveText(_ item:ServiceCard?=nil)->String? {
        let value:Double?
        switch item {
        case .native(let a):value=output.rate(a)
        case .provider(let id):value=output.rate(provider:id)
        case nil:value=output.rate()
        }
        guard let value,value>0,value.isFinite else {return burnText(item)}
        return Self.speedNumber(value)+" tok/s"
    }
    let providers=ProviderHub()
    let services=ServiceList()
    private let completion=ProviderCompletion()
    private let clientWindows=ProviderWindows()
    private let taskPort=TaskPort()
    private(set) lazy var journal=ProviderJournal(storage:testing ? nil:defaults)
    var pendingTurn:ProviderTask? {journal.pending}
    var runningCount:Int {jobs.count+journal.active.count}
    var recentCount:Int {recent.count+journal.recent.count}
    private var observingSince=[ProviderID:Date]()
    private var detecting=false
    private var lastDetection=Date.distantPast
    private(set) var providerFocus:ProviderID?
    private lazy var index=TokenIndex(archive:testing ? nil:TokenIndex.defaultArchiveURL)
    private var indexing=false
    private var pendingScan=false
    private lazy var accountDue:Date=testing ? .distantFuture:.distantPast
    private var readingAccount=false
    var pendingAccount:Bool {readingAccount && book.account==nil && span != .today}
    // Only the two small summaries shared by dashboard surfaces. A new
    // ledger, provider reading, source selection or local hour expires both.
    private struct SummaryKey:Equatable {
        let calendar:Calendar,native:Set<Agent>,revision:UInt,deepAPI:Bool
    }
    private var summaryKey:SummaryKey?
    private var summaryHour=DateInterval()
    private var summaries=[TokenSpan:TokenSeries]()
    private var dailyAPI:(byCard:[ServiceCard:String],price:String?,tokens:String)?
    private func expireSummaries() {dailyAPI=nil;summaries.removeAll()}
    private(set) var book=TokenBook() {didSet {expireSummaries()}}
    private func checkSummaries(_ now:Date,_ calendar:Calendar) {
        let key=SummaryKey(calendar:calendar,native:services.native,revision:providers.historyRevision,deepAPI:providers.modes[.deepseek] != nil)
        if key==summaryKey && now>=summaryHour.start && now<summaryHour.end {return}
        expireSummaries()
        summaryKey=key
        summaryHour=calendar.dateInterval(of:.hour,for:now) ?? DateInterval()
    }
    func todayAPIValue(_ card:ServiceCard?=nil)->String? {
        let now=Date(),calendar=Calendar.current
        checkSummaries(now,calendar)
        if dailyAPI==nil {
            let ledger=ReviewLedger(book:book,providers:providers.history,available:services.native,
                                    deepAPI:providers.modes[.deepseek] != nil,range:ReviewLedger.period(.today,now:now,calendar:calendar),calendar:calendar)
            let values=ledger.apiValues().filter{$0.value.dollars != nil}
            dailyAPI=(values.compactMapValues{ModelPricing.compact($0.dollars)},
                      ModelPricing.compact(values.isEmpty ? nil:values.values.reduce(0){$0+($1.dollars ?? 0)}),
                      exact(values.isEmpty ? nil:values.values.reduce(0){$0+$1.tokens}))
        }
        if let card {return dailyAPI?.byCard[card]}
        return dailyAPI?.price
    }
    func pulseUsage()->(String,String) {
        let api=todayAPIValue() ?? "—"
        return (dailyAPI?.tokens ?? "—",api)
    }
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
        if a == .antigravity {
            if let plan=data.antigravity?.plan {return plan}
            if let tag=data.antigravity?.googleTag,tag==data.gemini?.googleTag,
               data.antigravity?.valid==true,let plan=data.gemini?.plan {return plan}
            return nil
        }
        return overviewQuota(a)?.plan
    }
    private var back:Page = .desk
    private let monitor=Monitor()
    private let windows=WindowTracker()
    let visible=VisibleStatus()
    let sync=UsageSync()
    private var nativeGemini:Quota?
    private(set) var gravityBusy=false
    private(set) var gravityError:AntigravityUsage.Failure?
    private var gravityAttempt=Date.distantPast
    func overviewQuota(_ agent:Agent)->Quota? {
        if agent == .claude,let claudePlan,let cached=data.claude?.plan,cached != claudePlan {return nil}
        return data.quota(agent)
    }
    private func refreshGravity(manual:Bool=false) {
        let relevant=manual || services.native.contains(.antigravity) || foreground == .antigravity || exposed == .antigravity
        guard !testing,!gravityBusy,relevant,
              manual || -gravityAttempt.timeIntervalSinceNow>=180 else {return}
        let tag=data.gemini?.googleTag
        gravityAttempt=Date()
        gravityBusy=true
        if page == .desk || page == .mini {redraw()}
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result=AntigravityUsage.read(matching:tag)
            DispatchQueue.main.async {
                guard let self else {return}
                self.gravityBusy=false
                let old=self.data
                switch result {
                case let .success(q):
                    self.data.antigravity=q
                    if !self.testing {AntigravityUsage.cache(q)}
                    self.gravityError=nil
                    if !self.services.connectedAntigravity {
                        self.services.connectedAntigravity=true
                        self.updateServices()
                    }
                    self.checkQuota(old)
                case let .failure(problem):
                    if manual || problem == .signIn || problem == .missing {self.data.antigravity=nil}
                    self.gravityError=problem
                }
                if tag != self.data.gemini?.googleTag,self.data.antigravity != nil {
                    self.refreshGravity(manual:true)
                }
                if self.page.dashboard || self.page == .mini {self.redraw()}
            }
        }
    }
    private var rawForeground:Agent?
    private var rawExposed:Agent?
    private var foreground:Agent?
    private var exposed:Agent?
    private(set) var geminiInAntigravity:Bool?
    private func latestAntigravityActivity()->Date? {
        var latest=recent.first(where:{$0.job.agent == .antigravity})?.at
        if let d=services.inventory.nativeActivity[.antigravity] {latest=max(latest ?? .distantPast,d)}
        if !testing {
            let db=home+"/.gemini/antigravity/conversation_summaries.db"
            for path in [db,db+"-wal"] {
                if let mtime=(try? fm.attributesOfItem(atPath:path))?[.modificationDate] as? Date {
                    latest=max(latest ?? .distantPast,mtime)
                }
            }
        }
        return latest
    }
    var activeGeminiAgent:Agent {
        if let inAG=geminiInAntigravity {return inAG ? .antigravity:.gemini}
        if jobs.contains(where:{$0.agent == .antigravity}) || output.rate(.antigravity) != nil {return .antigravity}
        if jobs.contains(where:{$0.agent == .gemini}) || output.rate(.gemini) != nil {return .gemini}
        if let agAt=latestAntigravityActivity(),-agAt.timeIntervalSinceNow<900 {
            let gemAt=recent.first(where:{$0.job.agent == .gemini})?.at ?? .distantPast
            if agAt>=gemAt {return .antigravity}
        }
        return .gemini
    }
    var hasHostedAntigravity:Bool {
        geminiInAntigravity==true || services.native.contains(.antigravity) || data.antigravity != nil
    }
    private func resolveAgent(_ agent:Agent?)->Agent? {
        agent == .gemini ? activeGeminiAgent:agent
    }
    func applyGeminiMode(_ mode:Bool?) {
        let changed=geminiInAntigravity != mode
        geminiInAntigravity=mode
        if mode==true {
            if !services.connectedAntigravity {
                services.connectedAntigravity=true
                updateServices()
            }
            refreshGravity()
        }
        let nextFront=resolveAgent(rawForeground)
        let nextExposed=resolveAgent(rawExposed)
        let focusChanged=nextFront != foreground || nextExposed != exposed
        foreground=nextFront
        exposed=nextExposed
        presentation.syncGeminiHost(active:activeGeminiAgent,hasAntigravity:hasHostedAntigravity,rawFront:rawForeground)
        guard changed || focusChanged else {return}
        if rawForeground == .gemini {services.activated(.native(activeGeminiAgent))}
        refreshServiceOrder()
        idleNotch?.setCards(presentation.edgeCards)
        syncAttention()
        if page == .mini {resetFocus()}
        redraw()
    }
    var visibleAgent:Agent? {exposed}
    var pointerInEdgeSurface:Bool {
        guard presentation.mode == .edge,page == .mini,window.isVisible else {return false}
        let screenPoint=NSEvent.mouseLocation
        guard window.frame.contains(screenPoint) else {return false}
        let local=canvas.convert(window.convertPoint(fromScreen:screenPoint),from:nil)
        return canvas.edgeContains(local)
    }
    var pointerInOrbSurface:Bool {
        guard presentation.mode == .orb,page == .mini,window.isVisible else {return false}
        let screenPoint=NSEvent.mouseLocation
        guard window.frame.contains(screenPoint) else {return false}
        let local=canvas.convert(window.convertPoint(fromScreen:screenPoint),from:nil)
        return canvas.orbContains(local)
    }
    func refreshMemory() {
        memory=MemorySample.read()
    }
    private var suspended=false
    private var activeDashboard:Bool {page.dashboard && !suspended && !canvas.rankingOpen}
    private var needsMemory:Bool {
        !suspended && ((activeDashboard && !canvas.hidesMemory) || (presentation.mode == .edge && presentation.expanded) || (presentation.mode == .orb && presentation.orbRingVisible))
    }
    func updateVisibility() {
        let idle=standalone && (NSApp.isHidden || (pulse?.full != true && presentation.main?.isMiniaturized==true))
        if !idle && unreadWhileMinimized>0 {
            unreadWhileMinimized=0
            syncDockBadge()
        }
        guard idle != suspended else {return}
        suspended=idle
        pulse?.visibilityChanged()
        if !idle,pulse?.full==true {takeGalaxyAlerts();pulse?.refresh()}
        if idle {canvas.rankings.pause();canvas.releaseReview()}
        watchOutput()
        configureTimers()
        syncDockBadge()
        if !idle && page == .pulse && canShowAlert && !queued.isEmpty {advance()}
        if !idle && page.dashboard {
            if activeDashboard {loadTokens()}
            redraw()
        }
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        if standalone && !standaloneHidden && unreadWhileMinimized>0 {
            unreadWhileMinimized=0
            syncDockBadge()
        }
    }
    func applicationDidHide(_ notification:Notification) {updateVisibility()}
    func applicationDidUnhide(_ notification:Notification) {updateVisibility()}
    private var compactVisible=false
    private var idleNotch:IdleNotch?
    private var showPanel:Bool {page != .mini || presentation.mode == .edge || presentation.mode == .orb || (presentation.mode == .notch && compactVisible)}
    private var secondary=[Job]()
    private var outside:Any?
    private var mainTimer:Timer?,deskTimer:Timer?,probeTimer:Timer?,bannerTimer:Timer?,codexResetTimer:Timer?
    private var tick=0
    private var probePeriod:Double=0
    private var lastAccess=false
    private var hasUsageWindow=false
    private var queued=[Notice]()
    private var permissionObservers=[pid_t:PermissionObserver]()
    private var permissions=[Agent:[PermissionRequest]]()
    private var waiting=[Attention]()
    private var acknowledged=[Attention]()
    // Opening the source silences its reminder. Only resolution clears the inbox.
    private var inboxRequests=[Attention]()
    private var deciding=[UUID:Attention]()
    private(set) var interactivePrompts=[InteractivePrompt]()
    var inbox:[InboxItem] {
        let now=Date()
        return inboxRequests.map(InboxItem.desktop)+interactivePrompts.reversed().filter{$0.isPending(at:now)}.map(InboxItem.hook)+journal.pendingItems.map(InboxItem.client)
    }
    var pendingRequest:Attention? {waiting.first}
    var pendingInteractive:InteractivePrompt? {interactivePrompts.first{$0.isPending()}}
    #if VERIFY
    private let testing=true
    #else
    private let testing=false
    #endif
    private var foregroundID:String?
    private var previousSync=Date.distantPast
    private var dispatched=[String:Date]()
    private var codexPolicy=CodexRefreshPolicy()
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
    lazy var orbitProfile=OrbitProfile.local()
    var tokensBusy:Bool {!indexed && indexing}
    var jobs:[Job] {data.jobs+secondary.filter{job in !data.jobs.contains{$0.agent==job.agent}}+codeActivity.jobs}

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
        // Finish setup before restoring any of the five presentation modes.
        if !testing,orbitProfile.current==nil,!orbitProfile.edit() {
            NSApp.terminate(nil);return
        }
        window.prepare(canvas)
        presentation.refreshApps()
        if !testing,let saved=DisplayMode(rawValue:defaults.string(forKey:"orbit.displayMode") ?? "") {
            presentation.configure(saved)
        }
        completion.event={ [weak self] in
            self?.providerTurn($0,source:$0.provider == .kimi && $0.id.hasPrefix("kimi-work:") ? .kimiWork:.log)
        }
        completion.history={ [weak self] in self?.seedProvider($0,source:.kimiWork) }
        providers.harnessHistory={ [weak self] in self?.seedProvider($0,source:.log) }
        clientWindows.plan={ [weak self] id,reading in self?.providers.observePlan(id,reading) }
        clientWindows.event={ [weak self] in self?.providerTurn($0,source:.window) }
        providers.apiTask={ [weak self] in self?.providerTurn($0,source:.request) }
        providers.liveOutput={ [weak self] row in self?.output.request(row) }
        usageGuard.onAlert={ [weak self] alert in self?.push(.guardAlert(alert)) }
        usageGuard.connect(output)
        output.changed={ [weak self] in
            guard let self else {return}
            self.presentation.update()
            guard self.showPanel,!self.suspended else {return}
            if self.page.dashboard {self.canvas.updateRate();self.companion?.1.updateRate()}
            else if self.page == .mini && (self.presentation.mode == .notch || self.presentation.mode == .edge || self.presentation.mode == .orb) {
                if self.presentation.mode == .edge && self.canvas.bounds.size != self.presentation.edgeSize {self.layout()}
                else if self.presentation.mode == .orb && self.canvas.bounds.size != self.presentation.orbSize {self.layout()}
                else if (self.canvas.edgeMini && self.presentation.expanded) || (self.canvas.orbMini && self.presentation.orbRingVisible) {self.canvas.updateRate()}
                else {self.canvas.needsDisplay=true}
            }
        }
        taskPort.browser={ [weak self] event in
            guard let self,self.providers.modes[event.provider] != nil else {return false}
            self.providerTurn(event,source:.browser)
            return true
        }
        taskPort.event={ [weak self] event in
            guard let self,self.providers.modes[event.provider] != nil else {return false}
            let turn=self.providers.deepTasks.correlate(event)
            self.providerTurn(turn,source:.hook)
            return true
        }
        taskPort.interactivePrompt={ [weak self] prompt in
            self?.receiveInteractivePrompt(prompt) ?? false
        }
        taskPort.interactiveCancelled={ [weak self] id in
            self?.cancelInteractivePrompt(id)
        }
        providers.used={ [weak self] id,at in self?.services.used(.provider(id),at:at) }
        providers.sourcesChanged={ [weak self] in self?.configureProviderTasks() }
        providers.changed={ [weak self] in
            guard let self else {return}
            self.updateServices()
            for (id,reading) in self.providers.readings where self.providers.problems[id]==nil {
                if let limit=reading.quotaWindows.first(where:{$0.minutes==300}) {
                    self.usageGuard.quota(.provider(id),left:Int(ceil(limit.left)),reset:limit.reset,at:reading.date)
                }
            }
            if self.page == .mini {self.resetFocus()}
            self.redraw()
        }
        providers.low={ [weak self] id,limit in if limit.minutes != 300 {self?.push(.providerLow(id,limit))} }
        codeActivity.sessionsChanged={ [weak self] live in
            guard let self else {return}
            self.presentation.syncClaudeSessions(active:!live.isEmpty)
            let moved=self.refreshServiceOrder()
            self.idleNotch?.setCards(self.presentation.edgeCards)
            if self.presentation.mode == .menu {self.presentation.update()}
            if moved || (self.presentation.mode == .edge && self.page == .mini) {self.redraw()}
        }
        codeActivity.changed={ [weak self] ended in
            guard let self else {return}
            self.handle(ended)
            self.recent=self.codeActivity.merged(self.recent)
            if self.geminiInAntigravity==nil {
                self.foreground=self.resolveAgent(self.rawForeground)
                self.exposed=self.resolveAgent(self.rawExposed)
                self.presentation.syncGeminiHost(active:self.activeGeminiAgent,hasAntigravity:self.hasHostedAntigravity,rawFront:self.rawForeground)
            }
            self.updateJobs(true)
        }
        monitor.history={ [weak self] previous in self?.seed(previous) }
        monitor.changedRollouts={ [weak self] paths in self?.output.modified(paths) }
        monitor.callback={ [weak self] snap,events in self?.receive(snap,events) }
        monitor.liveDone={ [weak self] ok in
            guard let self=self else {return}
            self.loading=false
            self.codexPolicy.markCompleted(success:ok)
            self.scheduleCodexResetTimer()
            if self.page == .desk || self.page == .mini {self.redraw()}
        }
        visible.result={ [weak self] list,out in
            guard let self=self else {return}
            self.secondary=list
            if !self.testing {for job in list {self.services.used(.native(job.agent),at:job.start)}}
            self.handle(out)
            self.updateJobs()
            self.configureTimers()
        }
        data.gemini=GeminiUsage.cached()
        if !testing {data.antigravity=AntigravityUsage.cached()}
        visible.membership={ [weak self] value in
            guard let self,value != self.claudePlan else {return}
            self.claudePlan=value
            self.recordClaude()
            if self.page == .desk {self.redraw()}
        }
        visible.geminiMode={ [weak self] mode in
            self?.applyGeminiMode(mode)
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
                self.services.connectedGemini=true
                self.updateServices()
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
                self.services.connectedGemini=false
                self.updateServices()
                self.data.gemini?.googleTag=nil
                self.data.antigravity?.googleTag=nil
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
            self.rawExposed=agent
            self.exposed=self.resolveAgent(agent)
            if agent == .gemini && !self.testing {self.visible.readGeminiMode()}
            self.syncAttention()
            if self.page == .mini {
                self.resetFocus()
                if self.presentation.mode == .orb || self.presentation.mode == .edge {self.layout()}
            }
            self.presentation.update()
            self.configureTimers()
        }
        providers.start()
        configureProviderTasks()
        if !testing {detectServices(force:true)}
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
        nc.addObserver(self,selector:#selector(environmentChanged(_:)),name:NSWorkspace.didWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(pauseHover),name:NSWorkspace.screensDidSleepNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged(_:)),name:NSWorkspace.screensDidWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(resetHover),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged(_:)),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(environmentChanged(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        sync.checkConnection()
        visible.readGeminiMode()
        show(standalone ? .desk:.mini,activate:standalone)
        monitor.refresh()
        // Opt-in once during installation. A normal idle launch only pings
        // the local host and makes no usage query.
        if args.contains("--initial-sync") {sync.manual()}
        mainTimer=timer(60,5){[weak self] in
            guard let self=self else {return}
            self.taskPort.pruneInteractive(now:Date())
            self.monitor.refresh()
            self.configureProviderTasks()
            self.providers.refreshVisible(dashboard:self.activeDashboard)
            if self.presentation.mode == .edge && self.page == .mini {
                for case .provider(let id) in self.presentation.edgeCards {self.providers.refresh(id)}
                if self.presentation.expanded {self.loadTokens(full:false)}
                self.redraw()
            }
            self.presentation.update()
            if !self.sync.connected || self.hasUsageWindow {self.visible.readGemini()}
            self.visible.readGeminiMode()
            self.codeActivity.refreshClaudeSessions()
            self.refreshGravity()
            self.checkCodexRefresh()
            if self.activeDashboard {self.loadTokens()}
            if self.activeDashboard && self.page == .desk {
                self.visible.readClaudePlan()
            }
            if self.activeDashboard && self.page == .tokens && self.canvas.review.tab == .trend {self.loadAccount()}
            self.configureTimers()
        }
        #endif
    }
    func applicationWillTerminate(_ notification:Notification) {
        codeActivity.stop()
        output.stop()
        completion.stop()
        clientWindows.stop()
        taskPort.stop()
        providers.flush()
    }
    private func configureProviderTasks() {
        let modes=providers.modes
        observingSince=observingSince.filter{modes[$0.key] != nil}
        for id in modes.keys where observingSince[id]==nil {observingSince[id]=Date()}
        let removed=journal.configure(modes)
        providers.deepTasks.expire(removed)
        func stale(_ item:Notice)->Bool {
            switch item {
            case .providerTask(let task):return modes[task.provider]==nil || removed.contains(task.id)
            case .providerLow(let id,_):return modes[id]==nil
            default:return false
            }
        }
        queued.removeAll(where:stale)
        if let notice,stale(notice) {dismissBanner()}
        if !removed.isEmpty {updateJobs();syncDockBadge()}
        if !testing {
            taskPort.start()
            completion.watch(modes)
            clientWindows.watch(modes)
        }
    }
    private func seedProvider(_ turns:[ProviderTurn],source:ProviderTask.Source) {
        if source == .kimiWork {providers.recordWork(turns)}
        for turn in turns where turn.contextUsed != nil && turn.contextLimit != nil {
            output.seedContext(turn)
        }
        guard let id=turns.first?.provider,let since=observingSince[id],
              journal.seed(Array(turns.sorted{$0.at>$1.at}.prefix(32)),source:source,before:since) else {return}
        providers.taskSources.insert(id)
        if let latest=turns.map(\.at).max() {services.used(.provider(id),at:latest)}
        updateServices()
        if page == .tasks || page == .desk {redraw()}
    }
    private func providerTurn(_ event:ProviderTurn,source:ProviderTask.Source) {
        guard providers.modes[event.provider] != nil else {return}
        if source != .request {output.sample(event)}
        guard let change=journal.apply(event,source:source) else {return}
        let item=change.item
        if item.state != .cleared {
            services.used(.provider(item.provider),at:item.at)
        }
        if item.state != .cleared && providers.taskSources.insert(item.provider).inserted {updateServices()}
        else if page.dashboard {refreshServiceOrder()}
        if source == .kimiWork && item.state.ended {providers.recordWork([event])}
        if (source == .log || source == .kimiWork) && item.state.ended {providers.refreshLocal(item.provider,afterTask:true)}
        // A resolution invalidates both visible and queued copies of a prompt.
        // Count corrections refresh an existing card without restarting its timer.
        let showing=notice?.task?.id==item.id
        if change.notify || change.firstEnd || !item.state.waiting && !item.state.ended {
            queued.removeAll{$0.task?.id==item.id}
            if item.state.waiting {
                queued.insert(.providerTask(item),at:0)
            } else if change.notify && queued.count<8 {
                queued.append(.providerTask(item))
            }
            if showing {dismissBanner()}
            else if item.state.waiting,let old=notice,!old.urgent {
                queued.append(old)
                advance()
            } else if canShowAlert {advance()}
        } else {
            if showing {notice = .providerTask(item)}
            if let i=queued.firstIndex(where:{$0.task?.id==item.id}) {queued[i] = .providerTask(item)}
        }
        if page == .mini {resetFocus()}
        if page == .tasks {configureTimers()}
        syncDockBadge();redraw()
    }
    func openTask(_ task:ProviderTask) {
        journal.acknowledge(task)
        if task.state.waiting {
            if notice?.task?.id==task.id {dismissBanner()}
            syncDockBadge();redraw()
            queued.removeAll{$0.task?.id==task.id}
        }
        if !testing {
            if task.source == .browser {
                guard let id=journal.window(task),let key=UUID(uuidString:id) else {providerSettings(task.provider);return}
                show(.mini)
                DispatchQueue.global(qos:.userInitiated).async {_=UsageSocket().reveal(key)}
                return
            }
            if let id=journal.window(task),clientWindows.reveal(id) {show(.mini);return}
            let names=task.source == .kimiWork ? ["Kimi","Kimi 智能助手","Kimi Work"]:
                task.source == .log ? [task.name]:(task.source == .window ? task.provider.appNames:[])
            if let client=NSWorkspace.shared.runningApplications.first(where:{
                $0.activationPolicy == .regular && names.contains($0.localizedName ?? "") &&
                  names.contains($0.bundleURL?.deletingPathExtension().lastPathComponent ?? "")
            }),client.activate(options:[]) {show(.mini);return}
        }
        // Terminal tasks have no reliably identifiable GUI window.
        if page == .tasks {providerSettings(task.provider)}
        else {show(.tasks)}
    }
    private func detectServices(force:Bool=false) {
        guard !testing,!detecting,force || -lastDetection.timeIntervalSinceNow>30 else {return}
        detecting=true
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let inventory=ServiceInventory.detect()
            DispatchQueue.main.async {
                guard let self else {return}
                self.detecting=false
                self.lastDetection=Date()
                self.services.inventory=inventory
                self.providers.discover(inventory.providers)
                self.updateServices()
                if inventory.native.contains(.antigravity) {self.refreshGravity()}
                if self.page == .mini {self.resetFocus()}
                if self.page.dashboard {self.redraw()}
            }
        }
    }
    func guardChanged() {
        watchOutput()
        redraw()
    }
    private func watchOutput() {
        guard !testing else {return}
        if !suspended && (page == .banner || page == .preferences) && !usageGuard.hasActivityRules {return}
        let visible=(!suspended && page.dashboard) || (page == .mini && (presentation.mode == .menu || presentation.mode == .edge || presentation.mode == .orb || compactVisible))
        let needed=visible || usageGuard.hasActivityRules
        output.watch(needed ? services.native:[],providers:needed ? Set(providers.enabled):[])
    }
    @discardableResult
    private func refreshServiceOrder()->Bool {
        var working=[ServiceCard:Date]()
        for job in jobs {
            let card=ServiceCard.native(job.agent)
            working[card]=max(working[card] ?? .distantPast,job.start)
        }
        for item in journal.active {
            let card=ServiceCard.provider(item.provider)
            // GUI observations expire with their client. CLI, API and web
            // sessions may legitimately still be working without that app.
            if (item.source == .window || item.source == .kimiWork) && !presentation.running.contains(card) {continue}
            working[card]=max(working[card] ?? .distantPast,item.at)
        }
        return services.refresh(providers,running:presentation.running,working:working)
    }
    @discardableResult
    private func registerDiscovered(_ card:ServiceCard)->Bool {
        switch card {
        case .native(let a):
            guard !services.inventory.native.contains(a) else {return false}
            services.inventory.native.insert(a)
            updateServices()
            if !testing {
                detectServices(force:true)
                loadTokens(full:true)
                if a == .antigravity {refreshGravity()}
            }
            return true
        case .provider(let id):
            guard !services.inventory.providers.contains(id) else {return false}
            services.inventory.providers.insert(id)
            providers.discover([id])
            updateServices()
            if !testing {
                detectServices(force:true)
                providers.refreshLocal(id)
            }
            return true
        }
    }
    private func updateServices() {
        presentation.syncGeminiHost(active:activeGeminiAgent,hasAntigravity:hasHostedAntigravity,rawFront:rawForeground)
        refreshServiceOrder()
        if !testing {codeActivity.watch(services.native)}
        watchOutput()
        idleNotch?.setCards(presentation.edgeCards)
        if let a=filter,!services.cards.contains(.native(a)) {filter=nil}
        if let id=providers.chartFilter,!services.cards.contains(.provider(id)) {providers.chartFilter=nil}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show(.desk,activate:true);return true
    }
    @objc private func clientWindowsChanged(_ event:Notification) {
        guard let app=event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {return}
        let exit=event.name==NSWorkspace.didTerminateApplicationNotification
        let launch=event.name==NSWorkspace.didLaunchApplicationNotification
        if launch || exit {
            let card=ServiceInventory.match(app.bundleIdentifier,app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent)
            let previous=presentation.running
            if exit || card != nil {
                presentation.refreshApps(excluding:exit ? app.processIdentifier:nil)
            }
            if launch,let card {
                if app.activationPolicy == .regular {
                    _=registerDiscovered(card)
                } else {
                    // Electron/Chromium apps often emit didLaunch before settling into .regular.
                    let pid=app.processIdentifier
                    DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { [weak self] in
                        guard let self,let live=NSRunningApplication(processIdentifier:pid),
                              !live.isTerminated,live.activationPolicy == .regular else {return}
                        self.presentation.refreshApps()
                        _=self.registerDiscovered(card)
                        if self.refreshServiceOrder() || self.presentation.mode == .edge || self.presentation.mode == .orb {
                            self.redraw()
                        }
                    }
                }
                detectServices(force:true)
            }
            if previous != presentation.running {
                let changed=refreshServiceOrder()
                idleNotch?.setCards(presentation.edgeCards)
                if presentation.mode == .menu {presentation.update()}
                if (page.dashboard && changed) || ((presentation.mode == .edge || presentation.mode == .orb) && (page == .mini || page.dashboard)) {redraw()}
            }
        }
        guard let agent=Agent.find(app) else {return}
        if agent == .gemini {
            if exit {applyGeminiMode(nil)}
            else {visible.readGeminiMode()}
        }
        windows.refresh(accessibility:visible.enabled)
        refreshPermissionClients()
    }
    @objc private func activeChanged() {
        let app=NSWorkspace.shared.frontmostApplication,id=app?.bundleIdentifier
        if id==Bundle.main.bundleIdentifier {if standalone {syncAttention()};return}
        let changed=foregroundID != nil && foregroundID != id
        let lastApp=foreground
        foregroundID=id
        rawForeground=Agent.find(app)
        foreground=resolveAgent(rawForeground)
        if !testing {
            let appName=app?.localizedName ?? app?.bundleURL?.deletingPathExtension().lastPathComponent
            if let app,!app.isTerminated,app.activationPolicy == .regular,
               let rawCard=ServiceInventory.match(id,appName) {
                let card = rawCard == .native(.gemini) ? ServiceCard.native(activeGeminiAgent):rawCard
                presentation.activated(card)
                presentation.syncGeminiHost(active:activeGeminiAgent,hasAntigravity:hasHostedAntigravity,rawFront:rawForeground)
                let added=registerDiscovered(card)
                services.activated(card)
                let reordered=refreshServiceOrder()
                if (added || reordered) && page.dashboard && standalone {redraw()}
                idleNotch?.setCards(presentation.edgeCards)
                if (presentation.mode == .edge || presentation.mode == .orb) && page == .mini {layout()}
            } else {
                presentation.deactivated()
                if (presentation.mode == .edge || presentation.mode == .orb) && page == .mini {layout()}
            }
            if presentation.mode == .menu {presentation.update()}
        }
        if !testing {providers.refreshVisible()}
        if changed && page.expanded && !standalone {show(.mini)}
        if page == .mini {resetFocus()}
        if !testing {
            windows.refresh(accessibility:visible.enabled)
            refreshPermissionClients()
            if lastApp == .claude && foreground != .claude {visible.probe(.claude,hasCodex:true)}
            if rawForeground == .gemini || lastApp == .gemini || lastApp == .antigravity {
                visible.readGemini()
                visible.readGeminiMode()
            }
            if foreground == .antigravity {refreshGravity()}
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
        let priorProvider=providerFocus
        let candidate=providers.active ?? (foreground==nil && jobs.isEmpty ? providers.pinned:nil)
        let current=candidate.flatMap{services.cards.contains(.provider($0)) ? $0:nil}
        let live=target == nil ? journal.active.first?.provider:nil
        providerFocus=pendingRequest == nil ? pendingTurn?.provider ?? live ?? current:nil
        compactVisible=target != nil || providerFocus != nil || pendingInteractive != nil
        if let target=target {focus=target}
        if pendingRequest==nil,let card=pendingInteractive?.card {
            if case .native(let a)=card {focus=a;providerFocus=nil}
        } else if pendingRequest==nil,pendingTurn==nil,(foreground==nil || foreground != exposed) {
            if let active=jobs.first,!jobs.contains(where:{$0.agent==target}),providers.active==nil {
                providerFocus=nil;focus=active.agent
            } else if jobs.isEmpty,let active=journal.active.first {providerFocus=active.provider}
        }
        guard relayout else {return}
        if wasVisible != compactVisible {layout()}
        else if old != focus || priorProvider != providerFocus {redraw()}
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
    @objc private func environmentChanged(_ notification:Notification?=nil) {
        pauseHover()
        activeChanged()
        if standalone {
            // Never activate or yank the standalone window when the user enters another app's fullscreen Space.
            if notification?.name != NSWorkspace.activeSpaceDidChangeNotification && page.expanded {
                layout(activateWindow:false)
            }
        } else if page != .banner {show(.mini)} else {layout()}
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
        let liveClocks=page == .tasks && runningCount>0
        let notch=presentation.mode == .notch
        let active=activeDashboard || needsMemory
        let interval:TimeInterval=liveClocks ? 1:notch ? 3:6
        if !active || deskTimer?.timeInterval != interval {
            deskTimer?.invalidate();deskTimer=nil
        }
        if active && deskTimer==nil {
            deskTimer=timer(interval,0.12){[weak self] in
                guard let self else {return}
                self.tick+=1
                if self.page == .tasks {self.canvas.updateClocks()}
                if interval==1 && self.tick%3 != 0 {return}
                if self.needsMemory {
                    let before=self.memory
                    self.memory=MemorySample.read()
                    let now=self.memory
                    if (self.detail && before?.details != now?.details) || before?.value != now?.value || before?.pressure != now?.pressure {
                        if self.canvas.wide {self.canvas.updateRate()}
                        else if self.presentation.mode == .notch {self.canvas.updateMemory()}
                        else if self.canvas.orbMini && self.presentation.orbRingVisible {self.canvas.updateRate()}
                        else {
                            self.canvas.needsDisplay=true
                            if let orb=self.companion?.1,orb.orbMini {orb.updateRate()}
                        }
                    }
                }
                if self.activeDashboard && !self.jobs.isEmpty {self.loadTokens(full:false)}
            }
        }
        let enabled=visible.enabled
        if enabled != lastAccess {
            lastAccess=enabled
            clientWindows.watch(providers.modes)
            windows.refresh(accessibility:enabled)
            refreshPermissionClients()
            if enabled {
                visible.readGemini()
                visible.readGeminiMode()
                visible.probe(.claude,hasCodex:true)
            } else {hasUsageWindow=false;geminiInAntigravity=nil;visible.clear()}
        }
        let frontVisible=foreground != nil && foreground == exposed
        let geminiVisible=rawForeground == .gemini || rawExposed == .gemini
        let period:Double
        if !enabled {period=0}
        else if (frontVisible && foreground == .claude) || visible.active || geminiVisible {period=1.5}
        else if (frontVisible && foreground == .openAI && !data.jobs.contains(where:{$0.agent == .openAI})) ||
                (!sync.connected && (activeDashboard && page == .desk)) {period=3}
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
            if self.rawForeground == .gemini || self.rawExposed == .gemini {
                self.visible.readGeminiMode()
            }
            if !self.sync.connected && (self.rawForeground == .gemini || (self.activeDashboard && self.page == .desk)) {
                self.visible.readGemini()
            }
            if self.visible.active || self.foreground == .claude || self.foreground == .openAI {
                self.visible.probe(self.foreground,hasCodex:self.data.jobs.contains{$0.agent == .openAI})
            }
        }
    }

    // A logo opens the workspace for one visit. Only Settings changes
    // the mode that survives a close or relaunch.
    private var returnMode:DisplayMode?
    var preferredDisplay:DisplayMode {returnMode ?? presentation.mode}
    func openWorkspace() {
        guard !standalone else {show(.desk,activate:true);return}
        returnMode=presentation.mode
        transition(to:.window)
    }
    func openPulse(fullScreen:Bool=false) {
        let direct = !standalone
        let screen=presentation.screen
        if direct {openWorkspace()}
        guard standalone else {return}
        if page != .pulse {show(.pulse,activate:true)}
        if fullScreen {pulse?.expand(screen:screen,fromCompact:direct)}
    }
    // The embedded galaxy uses the ordinary non-activating notch banner.
    // Only the fullscreen surface owns in-scene interactions.
    func takeGalaxyAlerts() {
        guard let pulse,pulse.full else {return}
        if let current=notice {stopStandaloneAlert();pulse.receive(current)}
        for item in queued {pulse.receive(item)}
        queued.removeAll()
    }
    func restoreGalaxyAlerts(_ requests:[InboxItem]) {
        guard page == .mini || (pulse?.full==false && page == .pulse) else {return}
        let live=inbox
        for item in requests where live.contains(item) {
            switch item {
            case .desktop(let req):
                if waiting.contains(req),notice?.attention != req,!queued.contains(where:{$0.attention==req}) {queued.append(.attention(req))}
            case .hook(let hook):
                if notice?.interactive != hook,!queued.contains(where:{$0.interactive==hook}) {queued.append(.interactive(hook))}
            case .client(let task):
                if notice?.task != task,!queued.contains(where:{$0.task==task}) {queued.append(.providerTask(task))}
            }
        }
        if canShowAlert {advance()}
    }
    private func closePulse() {
        pulse?.stop()
        pulse=nil
    }
    func switchDisplay(_ mode:DisplayMode) {
        returnMode=nil
        presentation.savePreference(mode)
        if presentation.mode==mode {redraw();return}
        transition(to:mode)
    }
    private func transition(to mode:DisplayMode,collapsed:Bool=false) {
        guard presentation.mode != mode else {return}
        closePulse()
        if let old=outside {NSEvent.removeMonitor(old);outside=nil}
        pauseHover()
        stopStandaloneAlert()
        presentation.dismissWindow(canvas)
        window.withdraw(canvas)
        suspended=false
        services.openHome()
        canvas.resetWorkspaceScroll()
        canvas.deskChoice=nil
        presentation.configure(mode)
        let target:Page=collapsed || mode == .menu || mode == .edge || mode == .orb ? .mini:.desk
        show(target,activate:mode == .window && target.expanded)
        syncDockBadge()
    }
    func show(_ next:Page,activate:Bool=false,recap:Bool=false) {
        guard next != .pulse || standalone else {return}
        if next != .pulse {closePulse()}
        if next == .mini,standalone,let previous=returnMode {
            returnMode=nil
            transition(to:previous,collapsed:true)
            return
        }
        let old=page
        if next != .mini || old != .mini {
            if presentation.mode == .orb {presentation.selectOrb(nil)}
            else {presentation.resetEdge()}
        }
        if presentation.mode == .menu {
            if next == .mini {presentation.resetMenuStage()}
            else if next == .tasks || next == .tokens {presentation.ensureMenuExpanded()}
        }
        if presentation.mode == .edge && next.expanded && next != .providers {presentation.pinRail()}
        if next != .desk || presentation.mode != .window {canvas.hideRankings()}
        if next == .mini {stopStandaloneAlert()}
        if old == .banner && next != .banner {
            bannerTimer?.invalidate();bannerTimer=nil
            notice=nil
        }
        if next != .preferences {canvas.guardOpen=false}
        if next == .preferences {back=old.dashboard ? old:.desk}
        if next == .desk && old != .desk {services.openHome()}
        if old != next {canvas.resetWorkspaceScroll();canvas.review.reset();canvas.advisor.reset();canvas.timeline.reset()}
        if next != .desk && next != .tokens {services.frozen=false}
        if next.dashboard {
            if !old.dashboard {updateServices();detectServices()}
            else {refreshServiceOrder()}
        }
        page=next
        if next.dashboard && !testing && !canvas.rankingOpen {providers.refreshVisible(dashboard:true)}
        if next == .tokens {
            if canvas.workspace {canvas.revealChoice()}
            if !recap {loadAccount()}
        }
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
        if !testing && !standalone && page.expanded && outside==nil {
            outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] _ in
                let pt=NSEvent.mouseLocation
                guard let self,!self.window.frame.contains(pt),
                      !(self.companion?.0.frame.contains(pt) ?? false) else {return}
                self.show(.mini)
            }
        }
        layout(activateWindow:activate || (standalone && next.expanded && NSApp.isActive))
        configureTimers()
        if next == .desk && !testing && !canvas.rankingOpen {
            visible.readClaudePlan()
            refreshGravity()
            syncPlanIfNeeded()
        }
        if canShowAlert && !queued.isEmpty {advance()}
    }
    func layout(activateWindow:Bool=false) {
        guard layoutDepth==0 else {return}
        layoutDepth+=1; defer {layoutDepth-=1}
        watchOutput()
        companionRail()
        if presentation.mode != .notch {
            pauseHover()
            top=44;cutout=0
            presentation.update()
            if !showPanel {
                presentation.dismissWindow(canvas)
                window.withdraw(canvas,menuClose:!testing && presentation.mode == .menu)
                return
            }
            guard let screen=presentation.screen else {return}
            let size:NSSize
            switch page {
            case .mini:size=presentation.mode == .orb ? presentation.orbSize:presentation.edgeSize
            case .preferences:size=NSSize(width:528,height:top+(presentation.mode == .menu ? 402:342))
            case .banner:size=NSSize(width:notice?.hasInlineActions == true ? 484:464,height:top+79)
            case .providers:size=NSSize(width:min(810,screen.visibleFrame.width-12),height:top+396)
            default:
                let area=screen.visibleFrame
                if standalone {size=NSSize(width:min(936,area.width-16),height:min(612,area.height-20))}
                else if presentation.mode == .edge {size=NSSize(width:min(406,area.width-12),height:min(594,area.height-14))}
                else if presentation.mode == .orb {size=NSSize(width:min(392,area.width-12),height:min(556,area.height-14))}
                else {size=NSSize(width:min(364,area.width-12),height:presentation.menuHeight)}
            }
            if standalone && page.expanded {
                if window.isVisible {window.withdraw(canvas)}
                presentation.display(canvas,size:size,activate:activateWindow)
            } else {
                let rect=presentation.frame(for:page,size:size,screen:screen)
                window.display(canvas,page:page,at:rect,testing:testing)
            }
            redraw()
            return
        }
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
                idleNotch=IdleNotch(camera:camera,cards:presentation.edgeCards){[weak self] in self?.show(.desk)}
                if !testing {idleNotch?.arm()}
            }
            idleNotch?.setCards(presentation.edgeCards)
            return
        }
        let fromOrbit=idleNotch?.hovering==true && page == .desk ? idleNotch?.expanded:nil
        pauseHover()
        let width:CGFloat,height:CGFloat
        switch page {
        case .mini:width=cutout+180;height=top
        case .desk,.tasks,.tokens,.providers,.pulse:
            width=min(s.frame.width-12,max(796,cutout+560))
            height=top+(page == .providers ? 396:310)
        case .preferences:width=max(528,cutout+210);height=top+342
        case .banner:width=max(notice?.hasInlineActions == true ? 484:464,cutout+202);height=top+79
        }
        let desired=NSRect(x:(center-width/2).rounded(),y:anchor-height,width:width,height:height)
        window.display(canvas,page:page,at:desired,testing:testing,fromOrbit:fromOrbit)
        redraw()
    }
    func redraw() {
        presentation.update()
        if let alertPanel,alertPanel.isVisible {alertView.needsDisplay=true}
        if !window.animatingMenu &&
           ((presentation.mode == .edge && page == .mini && canvas.bounds.size != presentation.edgeSize) ||
            (presentation.mode == .orb && page == .mini && canvas.bounds.size != presentation.orbSize) ||
            (presentation.mode == .menu && page == .desk && canvas.h != presentation.menuHeight)) {
            layout();return
        }
        guard showPanel,!suspended,!window.closing else {return}
        if companion != nil {companionRail()}
        canvas.glass.install(in:canvas)
        if page == .pulse && standalone {
            let frame=r(196,38,canvas.w-210,canvas.h-52)
            if pulse==nil {
                let stage=PulseStage(self,frame:frame)
                pulse=stage
                canvas.addSubview(stage)
            }
            pulse?.sync(frame:frame)
        }
        canvas.prepareLists()
        canvas.needsDisplay=true
        refreshAccessibility()
    }
    func refreshAccessibility() {
        let text:String
        switch page {
        case .mini:
            if presentation.mode == .edge {text=DisplayMode.edge.title+" · "+presentation.edgeCards.map(\.name).joined(separator:" · ")}
            else if presentation.mode == .orb {text=DisplayMode.orb.title+" · "+(presentation.orbActiveCard?.name ?? "Orbit")}
            else if let request=pendingRequest {text=request.name+" · "+request.headline}
            else if let task=pendingTurn {text=task.name+" · "+task.status}
            else if let id=providerFocus {text=id.name+" "+(providers.readings[id]?.quotaWindows.first?.remaining ?? "—")}
            else {text=focus.rawValue+" "+data.overview(focus)+tr("，点按展开工作台",", open dashboard")}
        case .banner where notice?.attention != nil:
            guard let item=notice?.attention else {return}
            text=item.name+" · "+item.headline+" · "+item.caption
        case .banner where notice?.interactive != nil:
            guard let item=notice?.interactive else {return}
            text=item.displayName+" · "+item.headline+" · "+item.caption
        case .providers:text=tr("服务与用量","Connections")+" · "+providers.selected.name
        case .banner:
            if let item=notice?.task {text=item.name+" · "+item.status+(item.tokens.map{" · "+exact($0)+" tokens"} ?? "")}
            else {text=tr("星轨提醒","Agent Orbit notification")}
        case .preferences:text=tr("设置，语言，显示方式，退出插件","Settings, language, display mode, quit")+" · "+presentation.mode.title
        case .tasks:text=tr("进行中","Running")+" \(runningCount)   "+tr("最近结束","Recent")+" \(recentCount)"
        case .pulse:text=tr("脉冲星河","Pulse Galaxy")
        case .tokens:return // The chart sets its label from the already computed series.
        default:
            let shown=canvas.workspace ? (presentation.mode == .edge ? [canvas.inspected].compactMap{$0}:services.cards):Array(services.visible)
            text=shown.map { item in
                if case .provider(let id)=item {return id.name+" "+(providers.readings[id]?.quotaWindows.first?.remaining ?? "—")}
                guard case .native(let a)=item else {return ""}
                if a == .antigravity,let err=gravityError,data.antigravity==nil {
                    return [a.rawValue,membership(a),err.message].compactMap{$0}.joined(separator:" ")
                }
                return a.rawValue+" "+(membership(a) ?? "")+" "+data.overview(a)
            }.joined(separator:", ")
        }
        canvas.setAccessibilityLabel(text)
    }
    func toggle(){show(page == .mini ? .desk:.mini)}
    func closeSettings(){show(back)}
    func toggleMemory(){
        detail.toggle()
        if canvas.wide {canvas.updateRate()}
        else if presentation.mode == .notch {canvas.updateMemory()}
        else {canvas.needsDisplay=true}
    }
    func chooseLanguage(_ english:Bool) {
        Language.english=english
        presentation.buildMenu()
        if !testing {defaults.set(english ? "en":"zh",forKey:"language")}
        redraw()
    }
    func chooseTheme(_ theme:OrbitTheme) {
        guard OrbitTheme.current != theme else {return}
        OrbitTheme.save(theme)
        let appearance=NSAppearance(named:theme.isLight ? .aqua:.darkAqua)
        window.appearance=appearance
        presentation.main?.appearance=appearance
        companion?.0.appearance=appearance
        alertPanel?.appearance=appearance
        layout()
        redraw()
    }
    func selectSpan(_ s:TokenSpan){span=s;loadAccount();redraw()}
    func selectAgent(_ a:Agent?){providers.chartFilter=nil;services.reveal(a.map(ServiceCard.native));filter=a;redraw()}
    func selectProvider(_ id:ProviderID,period:TokenSpan?=nil){
        filter=nil
        providers.chartFilter=id
        services.reveal(.provider(id))
        if let period {span=period}
        if canvas.review.tab == .trend,span != .all,providers.totals[id] != nil,
           usage(span,filtered:true).providers[id]==nil {span = .all}
        redraw()
    }
    func providerSettings(_ id:ProviderID?=nil) {
        nativeConnection=nil
        if let id {providers.selected=id}
        providers.message=nil
        show(.providers)
        if let id,let idx=ProviderID.allCases.firstIndex(of:id) {
            let row=Agent.allCases.count+idx
            if row<canvas.connectionOffset || row>=canvas.connectionOffset+13 {
                canvas.connectionOffset=max(0,row-12)
                canvas.needsDisplay=true
            }
        }
    }
    func usage(_ span:TokenSpan,filtered:Bool=false,daily:Bool=false)->TokenSeries {
        let now=Date(),calendar=Calendar.current
        let shared = !filtered && !daily && (span == .today || span == .week)
        if shared {
            checkSummaries(now,calendar)
            if let cached=summaries[span] {return cached}
        }
        let result=book.series(span,agent:filtered ? filter:nil,now:now,calendar:calendar,
                               providers:providers.history,selected:filtered ? providers.chartFilter:nil,
                               deepAPI:providers.modes[.deepseek] != nil,available:services.native,daily:daily)
        if shared {summaries[span]=result}
        return result
    }
    func openClient(_ card:ServiceCard) {
        guard !testing else {return}
        let apps=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular && !$0.isTerminated}
        let names:[String]
        switch card {
        case .native(.antigravity):names=["Antigravity","Gemini"]
        case .native(let a):names=a.appNames
        case .provider(let id):names=id.appNames
        }
        let match=names.lazy.compactMap{ name in apps.first{$0.localizedName==name || $0.bundleURL?.deletingPathExtension().lastPathComponent==name} }.first
        if let match,match.activate(options:[]) {if !standalone {show(.mini)};return}
        if case .native(let a)=card {
            if !standalone {show(.mini)}
            a.openApp();return
        }
        if case .provider(let id)=card {
            for root in [URL(fileURLWithPath:"/Applications"),fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")] {
                for name in names {
                    let url=root.appendingPathComponent(name+".app")
                    if fm.fileExists(atPath:url.path) {
                        if !standalone {show(.mini)}
                        NSWorkspace.shared.openApplication(at:url,configuration:.init())
                        return
                    }
                }
            }
            if let task=journal.active.first(where:{$0.provider==id && $0.source == .browser}) {openTask(task)}
            else {providerSettings(id)}
        }
    }
    func openProvider(_ id:ProviderID) {
        guard !testing,let url=URL(string:id.site) else {return}
        show(.mini)
        NSWorkspace.shared.open(url)
    }
    private func seed(_ previous:[ResultEvent]) {
        let after=chat.last ?? .distantPast
        replies=previous.filter{$0.at>after && $0.job.agent == .gemini && !$0.job.isGravity}
        recent=codeActivity.merged(previous+book.indexedHistory)
        if !testing {for a in Agent.allCases {
            if let event=recent.first(where:{$0.job.agent==a}) {services.used(.native(a),at:event.at)}
        }}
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
    // Take an immutable index snapshot on its owner queue. Never hold that
    // queue while decoding logs, or start a scan on an ordinary redraw.
    func reviewUsage<Value>(_ range:DateInterval,request:Operation,prepare:@escaping ([UsageFact])->Value,
                            deliver:@escaping (Value)->Void) {
        guard standalone,!suspended,page == .tokens || (page == .tasks && canvas.timeline.open) else {return}
        let deep=providers.modes[.deepseek] != nil
        #if VERIFY
        let ledger=ReviewLedger(book:book,providers:providers.history,available:services.native,deepAPI:deep,range:range)
        deliver(prepare(ledger.reconcile([])))
        #else
        if !indexing {loadTokens(full:!indexed)}
        tokenQueue.async { [weak self] in
            guard let self,!request.isCancelled else {return}
            let read=self.index.nativeFactReader(since:range.start,deepAPI:deep)
            // The serial index queue enqueues the matching book update first.
            // Capture it after that update, including on the very first scan.
            DispatchQueue.main.async { [weak self] in
                guard let self,!request.isCancelled else {return}
                let localBook=self.book,history=self.providers.history,available=self.services.native
                UsageReview.queue.async {
                    guard !request.isCancelled else {return}
                    let ledger=ReviewLedger(book:localBook,providers:history,available:available,deepAPI:deep,range:range)
                    let cancelled={request.isCancelled}
                    var rows=autoreleasepool {read(cancelled)}
                    guard !cancelled() else {return}
                    let local=LocalUsageIndex(root:fm.homeDirectoryForCurrentUser,environment:ProcessInfo.processInfo.environment)
                    rows+=autoreleasepool {local.facts(Set(history.keys),cancelled:cancelled)}
                    guard !cancelled() else {return}
                    let result=prepare(ledger.reconcile(rows))
                    DispatchQueue.main.async {if !request.isCancelled {deliver(result)}}
                }
            }
        }
        #endif
    }
    func taskFiles(_ job:Job,_ deliver:@escaping ([(URL,Int)])->Void) {
        if job.agent == .openAI {
            tokenQueue.async { [weak self] in deliver(self?.index.taskSources(job.id) ?? []) }
        } else if book.taskFiles[job.id]==nil && (job.isGeminiCLI || job.isClaudeCode || job.isGravity) {
            let total=tokens(for:job)
            tokenQueue.async { [weak self] in deliver(self?.index.sessionFiles(for:job,total:total) ?? []) }
        } else {
            deliver(book.taskFiles[job.id].map{[($0,book.tokens(for:job) ?? 0)]} ?? [])
        }
    }
    func tokens(for job:Job)->Int? {codeActivity.tokens(job) ?? book.tokens(for:job)}
    func open(_ a:Agent) {
        show(.mini)
        if !testing {a.openApp()}
    }
    func reviewCompletion(_ job:Job) {
        guard job.agent == .openAI,let thread=job.threadID,
              let url=URL(string:"codex://threads/"+thread.uuidString.lowercased()),
              let client=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.openAI.bundle) else {
            open(job.agent)
            return
        }
        show(.mini)
        if !testing {
            NSWorkspace.shared.open([url],withApplicationAt:client,configuration:NSWorkspace.OpenConfiguration())
        }
    }
    func checkUltra() {
        guard !testing,let q=data.gemini,q.plan?.hasPrefix("Ultra")==true,let week=q.second else {return}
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
        if a == .antigravity {refreshGravity(manual:true);return}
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
        guard page == .tokens,canvas.review.tab == .trend,services.native.contains(.openAI),providers.chartFilter==nil,span != .today,!readingAccount,Date()>=accountDue else {return}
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
    func readEdgeUsage() {
        guard !testing else {return}
        loadTokens(full:!indexed)
        if presentation.edgeCards.contains(.native(.antigravity)) {refreshGravity()}
        for case .provider(let id) in presentation.edgeCards {providers.refresh(id)}
    }
    private func loadTokens(full:Bool=true) {
        guard !testing else {return}
        if indexing {pendingScan=pendingScan || full;return}
        indexing=true
        tokenQueue.async { [weak self] in
            guard let self else {return}
            let before=self.index.revision
            let value=autoreleasepool {self.index.read(full:full)}
            let updated=before != self.index.revision
            DispatchQueue.main.async {
                if !updated && self.indexed {
                    self.indexing=false
                    if self.pendingScan {self.pendingScan=false;self.loadTokens()}
                    return
                }
                var merged=value
                merged.account=self.book.account
                merged.chat=self.book.chat
                merged.claudeChat=self.book.claudeChat
                let codeChanged=self.book.codeTimes != merged.codeTimes
                let tasksChanged=self.book.gravityHistory != merged.gravityHistory || self.book.codeHistory != merged.codeHistory
                if tasksChanged {
                    let others=self.recent.filter{!$0.job.isGravity && !$0.job.isClaudeCode}
                    self.recent=self.codeActivity.merged(others+merged.indexedHistory)
                }
                let unchangedHistory=self.indexed && self.page == .tokens && self.span != .today &&
                    self.book.account?.latest != nil && self.book.incomplete==merged.incomplete &&
                    self.book.hours[.gemini]==merged.hours[.gemini] && self.book.hours[.antigravity]==merged.hours[.antigravity] &&
                    self.book.hours[.claude]==merged.hours[.claude]
                let changed = !unchangedHistory && (!self.indexed || self.book != merged)
                self.book=merged
                if changed {
                    for (a,rows) in merged.hours {
                        if let time=rows.keys.max() {self.services.used(.native(a),at:Date(timeIntervalSince1970:Double(time)))}
                    }
                    self.updateServices()
                }
                self.providers.updateCode(merged.deepCalls)
                if codeChanged && self.claudeLedger.needsCode {self.recordClaude()}
                self.indexed=true
                self.indexing=false
                if (tasksChanged && self.page == .tasks) || (changed && self.presentation.expanded) {self.redraw()}
                else if changed && !self.suspended && !self.canvas.rankingOpen {self.canvas.updateTokens()}
                if self.pendingScan {self.pendingScan=false;self.loadTokens()}
            }
        }
    }
    func reload() {
        guard !loading && !testing else {return}
        loading=true
        codexPolicy.markStarted(for:data.codex)
        monitor.refresh()
        monitor.requestLive()
        if page == .desk {redraw()}
    }
    private func checkCodexRefresh(first:Bool=false) {
        guard !testing,!loading,services.native.contains(.openAI) || data.codex != nil || first else {return}
        let active=jobs.contains{$0.agent == .openAI} || output.rate(.openAI) != nil
        let burn=output.perMinute(.native(.openAI))
        let visible=foreground == .openAI || exposed == .openAI || (activeDashboard && page == .desk)
        if codexPolicy.shouldRefresh(quota:data.codex,first:first,active:active,burnPerMin:burn,foregroundOrDesk:visible) {
            reload()
        }
        scheduleCodexResetTimer()
    }
    private func scheduleCodexResetTimer() {
        guard !testing else {return}
        codexResetTimer?.invalidate()
        codexResetTimer=nil
        guard let due=codexPolicy.nextResetTrigger(for:data.codex) else {return}
        let fire=max(due,Date().addingTimeInterval(2))
        let t=Timer(fire:fire,interval:0,repeats:false) { [weak self] _ in
            self?.checkCodexRefresh()
        }
        t.tolerance=5
        RunLoop.main.add(t,forMode:.common)
        codexResetTimer=t
    }
    private func updateJobs(_ paint:Bool=true,reorder:Bool=true) {
        let moved=reorder && page.dashboard && refreshServiceOrder()
        syncAttention()
        if page == .tasks || (page == .mini && foreground == .openAI) {configureTimers()}
        if page == .mini {resetFocus()}
        if presentation.mode == .menu {presentation.update()}
        if paint || moved {redraw()}
    }
    private func receive(_ incoming:Snapshot,_ events:[ResultEvent]) {
        var state=incoming
        state.gemini=data.gemini
        state.antigravity=data.antigravity
        let previous=data
        data=state
        let now=Date()
        let minuteChanged=Int(now.timeIntervalSince1970/60) != Int(previousSync.timeIntervalSince1970/60)
        let previousTime=previousSync
        previousSync=now
        let first = !synced
        synced=true
        if !testing {
            for job in state.jobs {services.used(.native(job.agent),at:job.start)}
            sync.update(state.jobs,events)
            if state.claudeReadings.last != previous.claudeReadings.last || state.claude?.plan != previous.claude?.plan {
                recordClaude()
                if state.claude?.plan==nil && !state.claudeReadings.isEmpty {visible.readClaudePlan()}
            }
            if activeDashboard && (state.jobs != previous.jobs || !events.isEmpty) {loadTokens()}
            handle(events)
            if !first || (state.codex.map{abs($0.date.timeIntervalSinceNow)<300} ?? false) {checkQuota(previous)}
            checkCodexRefresh(first:first)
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
        case .tasks,.pulse:
            needsPaint=previous.jobs != state.jobs || !events.isEmpty ||
                (minuteChanged && !Calendar.current.isDateInToday(previousTime))
        case .tokens:
            needsPaint=previous.jobs.isEmpty != state.jobs.isEmpty ||
                (minuteChanged && !Calendar.current.isDate(previousTime,equalTo:now,toGranularity:.hour))
        case .providers:needsPaint=minuteChanged
        case .preferences,.banner:needsPaint=false
        }
        updateJobs(needsPaint,reorder:previous.jobs != state.jobs || !events.isEmpty)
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
            if !testing {services.used(.native(e.job.agent),at:e.at)}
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
        for agent in Agent.allCases where services.native.contains(agent) {
            guard let q=data.quota(agent),-q.date.timeIntervalSinceNow<3600 else {continue}
            if let limit=overviewQuota(agent)?.limits(agent).first(where:{$0.minutes==300}) {
                usageGuard.quota(.native(agent),left:limit.left,reset:limit.reset,at:q.date)
            }
            for limit in [q.first,q.second].compactMap({$0}) where limit.minutes != 300 && limit.left<=10 {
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
        var clients=[pid_t:Agent]()
        if visible.enabled {
            for agent in Agent.allCases {
                for app in agent.runningApps() where app.activationPolicy == .regular && !app.isTerminated {
                    clients[app.processIdentifier]=agent
                }
            }
        }
        permissionObservers=permissionObservers.filter{clients[$0.key]==$0.value.agent}
        for agent in Agent.allCases {
            permissions[agent]?.removeAll{clients[$0.pid] != agent}
        }
        for (pid,agent) in clients where permissionObservers[pid]==nil {
            permissionObservers[pid]=PermissionObserver(agent,pid) { [weak self] list in
                guard let self,self.permissionObservers[pid]?.agent==agent else {return}
                self.permissions[agent,default:[]].removeAll{$0.pid==pid}
                self.permissions[agent,default:[]].append(contentsOf:list)
                self.syncAttention()
            }
        }
        syncAttention()
    }
    private func syncAttention() {
        let orbitActive=standalone && !testing && NSWorkspace.shared.frontmostApplication?.processIdentifier==getpid()
        let front=foreground==exposed && !orbitActive ? foreground:nil
        let live=jobs
        let frontPID=front==nil ? nil:NSWorkspace.shared.frontmostApplication?.processIdentifier
        for (pid,observer) in permissionObservers {
            let agent=observer.agent,background=front != agent || frontPID != pid
            if !background {permissions[agent]?.removeAll{$0.pid==pid}}
            observer.update(background:background,jobs:live.filter{$0.agent==agent})
        }
        var incoming=Agent.allCases.flatMap{permissions[$0] ?? []}.map(Attention.permission)
        for job in live where job.isGravity || job.isClaudeCode || (job.agent == .openAI && job.threadID != nil) {
            guard let primary=job.questionID else {continue}
            for key in [primary]+job.otherQuestionIDs {
                let item=Attention.question(job,key)
                if !incoming.contains(item) {incoming.append(item)}
            }
        }
        acknowledged.removeAll{!incoming.contains($0)}
        deciding=deciding.filter{incoming.contains($0.value)}
        let requests=incoming.filter{!deciding.values.contains($0)}
        let inboxChanged=requests != inboxRequests
        inboxRequests=requests
        incoming.removeAll{item in
            if acknowledged.contains(item) {return true}
            if case .permission(let req)=item,!testing {return req.pid==frontPID}
            return item.agent==front
        }
        guard incoming != waiting || inboxChanged else {return}
        let added=incoming.filter{!waiting.contains($0)}
        waiting=incoming
        defer {syncDockBadge();if page == .tasks || page == .mini {resetFocus();redraw()}}
        queued.removeAll{if case .attention(let item)=$0 {return !incoming.contains(item)};return false}
        let urgent=added.map(Notice.attention)
        queued.insert(contentsOf:urgent,at:0)
        if case .attention(let item)=notice {
            if !waiting.contains(item) {dismissBanner()}
        } else if notice != nil,!urgent.isEmpty {
            if let current=notice {queued.append(current)}
            advance()
        } else if canShowAlert {
            if !queued.isEmpty {advance()}
            else {resetFocus();redraw()}
        }
    }
    func openRequest(_ item:Attention) {
        guard inboxRequests.contains(item) else {return}
        if !acknowledged.contains(item) {acknowledged.append(item)}
        syncAttention()
        syncDockBadge()
        if !testing {item.reveal()}
    }

    func decidePermission(_ request:PermissionRequest,approve:Bool,inPlaceFailure:(()->Void)?=nil) {
        let item=Attention.permission(request)
        guard !deciding.values.contains(item),inboxRequests.contains(item),request.canActInPlace,(approve ? request.allowControl:request.denyControl) != nil else {return}
        if !acknowledged.contains(item) {acknowledged.append(item)}
        let ticket=UUID()
        deciding[ticket]=item
        syncAttention()
        if case .attention(let current)=notice,current==item {dismissBanner()}
        syncDockBadge()
        guard !testing else {return}
        request.decide(approve) { [weak self] ok in
            // A successful AX press is not confirmation from the client.
            // Give the observer one fallback scan, then restore a request
            // that is still outstanding. Never press a second time.
            let restore={ [weak self] in
                guard let self,self.deciding.removeValue(forKey:ticket)==item else {return}
                self.acknowledged.removeAll{$0==item}
                self.syncAttention()
                if let inPlaceFailure {inPlaceFailure()} else if !ok {request.reveal()}
            }
            if ok {DispatchQueue.main.asyncAfter(deadline:.now()+4,execute:restore)}
            else {restore()}
        }
    }

    @discardableResult
    func receiveInteractivePrompt(_ prompt:InteractivePrompt)->Bool {
        guard prompt.isPending(),interactivePrompts.count<8,!interactivePrompts.contains(where:{$0.id==prompt.id}) else {return false}
        interactivePrompts.insert(prompt,at:0)
        defer {if page == .tasks {redraw()}}
        queued.insert(.interactive(prompt),at:0)
        if let current=notice,!current.urgent {
            queued.append(current)
            advance()
        } else if canShowAlert {
            advance()
        } else {
            resetFocus();redraw()
        }
        syncDockBadge()
        return true
    }

    func cancelInteractivePrompt(_ id:String) {
        guard interactivePrompts.contains(where:{$0.id==id}) else {return}
        defer {if page == .tasks || page == .mini {resetFocus();redraw()}}
        interactivePrompts.removeAll{$0.id==id}
        queued.removeAll{$0.interactive?.id==id}
        if notice?.interactive?.id==id {dismissBanner()}
        syncDockBadge()
    }

    func resolveInteractive(_ prompt:InteractivePrompt,decision:InteractivePrompt.Decision) {
        guard interactivePrompts.contains(prompt),prompt.accepts(decision) else {return}
        if prompt.isPending() {taskPort.resolveInteractive(prompt.id,decision:decision)}
        cancelInteractivePrompt(prompt.id)
    }

    func replyToInteractive(_ prompt:InteractivePrompt) {
        guard !testing,prompt.isPending(),interactivePrompts.contains(prompt),prompt.kind == .question else {return}
        let paused=notice?.interactive==prompt
        if paused {pauseBannerAutoDismiss(true)}
        defer {if paused,notice?.interactive==prompt {pauseBannerAutoDismiss(false)}}
        let alert=NSAlert()
        alert.messageText=prompt.hookLabel+" · "+prompt.headline
        alert.informativeText=([prompt.caption]+prompt.options).joined(separator:"\n")
        let field=NSTextField(frame:NSRect(x:0,y:0,width:320,height:24))
        field.placeholderString=tr("输入回答后按回车发送…","Type your reply…")
        alert.accessoryView=field
        alert.addButton(withTitle:tr("发送","Send"))
        alert.addButton(withTitle:tr("取消","Cancel"))
        alert.window.initialFirstResponder=field
        NSApp.activate(ignoringOtherApps:true)
        let response=alert.runModal()
        if response == .alertFirstButtonReturn {
            let answer=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            if !answer.isEmpty {resolveInteractive(prompt,decision:.reply(answer));return}
        }
    }

    func showInteractivePrompt() {
        guard let prompt=pendingInteractive else {return}
        queued.removeAll{$0.interactive?.id==prompt.id}
        display(.interactive(prompt))
    }

    func pauseBannerAutoDismiss(_ paused:Bool) {
        guard !testing,let current=notice else {return}
        bannerTimer?.invalidate()
        bannerTimer=nil
        guard !paused else {return}
        let delay:TimeInterval=current.urgent ? 12:2.5
        bannerTimer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false){[weak self] _ in self?.dismissBanner()}
    }

    func syncDockBadge() {
        guard !testing else {return}
        guard standalone else {
            if NSApp.dockTile.badgeLabel != nil {NSApp.dockTile.badgeLabel=nil}
            return
        }
        let urgentCount=inbox.count
        let count=urgentCount+(standaloneHidden ? unreadWhileMinimized:0)
        NSApp.dockTile.badgeLabel=count>0 ? String(count):nil
    }

    private func push(_ message:Notice) {
        if queued.count<8 {queued.append(message)}
        if standaloneHidden {
            unreadWhileMinimized=min(99,unreadWhileMinimized+1)
            syncDockBadge()
        }
        if canShowAlert {advance()}
    }
    private func advance() {
        guard !queued.isEmpty else {return}
        display(queued.removeFirst())
    }
    private func display(_ message:Notice) {
        if let pulse,pulse.full,testing || !standaloneHidden {
            pulse.receive(message)
            takeGalaxyAlerts()
            pulse.refresh()
            return
        }
        notice=message
        let bannerWidth:CGFloat=message.hasInlineActions ? 484:464
        if standalone && (page.expanded || standaloneHidden),let screen=presentation.screen {
            if alertPanel==nil {
                let panel=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                panel.prepare(alertView);alertPanel=panel
            }
            let frame=presentation.frame(for:.banner,size:NSSize(width:bannerWidth,height:alertView.top+79),screen:screen)
            alertPanel?.display(alertView,page:.banner,at:frame,testing:testing)
            if !testing && standaloneHidden && message.urgent {
                NSApp.requestUserAttention(.informationalRequest)
            }
            syncDockBadge()
        } else {show(.banner)}
        if !testing {
            bannerTimer?.invalidate()
            let timeout:TimeInterval=message.urgent ? 30:6
            bannerTimer=Timer.scheduledTimer(withTimeInterval:timeout,repeats:false){[weak self] _ in self?.dismissBanner()}
        }
    }
    private func stopStandaloneAlert() {
        guard let panel=alertPanel else {return}
        bannerTimer?.invalidate();bannerTimer=nil
        panel.withdraw(alertView)
        alertPanel=nil;notice=nil
        syncDockBadge()
    }
    func dismissBanner() {
        guard notice != nil else {return}
        if alertPanel != nil {stopStandaloneAlert();advance()}
        else {show(.mini);syncDockBadge()}
    }
}

extension Controller {
    func recapFees()->[ServiceCard:Double] {
        var fees=[ServiceCard:Double]()
        for card in services.cards {
            #if VERIFY
            fees[card]=suggestedFee(card)?.usd
            #else
            fees[card]=SubscriptionFees.value(card) ?? suggestedFee(card)?.usd
            #endif
        }
        return fees
    }
    func suggestedFee(_ card:ServiceCard)->PlanFee? {
        switch card {
        case .native(let agent):
            let badge=agent == .claude && (-60...900).contains(-visible.claudeTierDate.timeIntervalSinceNow) ? visible.claudeTier:nil
            return PlanFee.native(agent,quota:data.quota(agent),sidebar:badge,gemini:agent == .antigravity ? data.quota(.gemini):nil)
        case .provider(let id):
            guard providers.problems[id]==nil,let reading=providers.readings[id],
                  (-60...900).contains(-reading.date.timeIntervalSinceNow) else {return nil}
            return PlanFee.provider(id,plan:reading.plan)
        }
    }
}
