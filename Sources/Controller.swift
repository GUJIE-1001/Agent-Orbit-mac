import AppKit

final class Controller:NSObject,NSApplicationDelegate {
    private lazy var window=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private lazy var canvas=IslandView(self)
    lazy var presentation=OrbitPresentation(self,testing:testing)
    private lazy var alertView=IslandView(self,alert:true)
    private var alertPanel:TopPanel?
    private var companion:(TopPanel,IslandView)?
    var nativeConnection:Agent?
    private func companionRail() {
        guard presentation.mode == .edge,page.dashboard,page != .providers,let screen=presentation.screen else {
            if let (host,view)=companion {host.withdraw(view);companion=nil}
            return
        }
        let (host,view)=companion ?? (TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false),IslandView(self,rail:true))
        if companion == nil {host.prepare(view);companion=(host,view)}
        let rect=presentation.frame(for:.mini,size:presentation.edgeSize,screen:screen)
        if host.frame != rect || view.bounds.size != rect.size {host.display(view,page:.mini,at:rect,testing:testing)}
        view.setAccessibilityLabel(DisplayMode.edge.title+" · "+presentation.edgeCards.map(\.name).joined(separator:" · "))
        view.glass.install(in:view)
        view.needsDisplay=true
    }
    private var standalone:Bool {presentation.mode == .window}
    private var canShowAlert:Bool {page == .mini || (standalone && page.expanded && notice==nil)}
    private let tokenQueue=DispatchQueue(label:"local.island.tokens",qos:.utility)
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
    private var suspended=false
    private var activeDashboard:Bool {page.dashboard && !suspended && !canvas.rankingOpen}
    func updateVisibility() {
        let idle=standalone && (NSApp.isHidden || presentation.main?.isMiniaturized==true)
        guard idle != suspended else {return}
        suspended=idle
        if idle {canvas.rankings.pause()}
        watchOutput()
        configureTimers()
        if !idle && page.dashboard {
            if activeDashboard {loadTokens()}
            redraw()
        }
    }
    func applicationDidHide(_ notification:Notification) {updateVisibility()}
    func applicationDidUnhide(_ notification:Notification) {updateVisibility()}
    private var compactVisible=false
    private var idleNotch:IdleNotch?
    private var showPanel:Bool {page != .mini || presentation.mode == .edge || (presentation.mode == .notch && compactVisible)}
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
        output.changed={ [weak self] in
            guard let self else {return}
            self.presentation.update()
            guard self.showPanel,!self.suspended else {return}
            if self.page.dashboard {self.canvas.updateRate();self.companion?.1.updateRate()}
            else if self.page == .mini && (self.presentation.mode == .notch || self.presentation.mode == .edge) {
                if self.presentation.mode == .edge && self.canvas.bounds.size != self.presentation.edgeSize {self.layout()}
                else if self.canvas.edgeMini && self.presentation.expanded {self.canvas.updateRate()}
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
        providers.used={ [weak self] id,at in self?.services.used(.provider(id),at:at) }
        providers.sourcesChanged={ [weak self] in self?.configureProviderTasks() }
        providers.changed={ [weak self] in
            guard let self else {return}
            self.updateServices()
            if self.page == .mini {self.resetFocus()}
            self.redraw()
        }
        providers.low={ [weak self] id,limit in self?.push(.providerLow(id,limit)) }
        codeActivity.changed={ [weak self] ended in
            guard let self else {return}
            self.handle(ended)
            self.recent=self.codeActivity.merged(self.recent)
            self.updateJobs(true)
        }
        monitor.history={ [weak self] previous in self?.seed(previous) }
        monitor.changedRollouts={ [weak self] paths in self?.output.modified(paths) }
        monitor.callback={ [weak self] snap,events in self?.receive(snap,events) }
        monitor.liveDone={ [weak self] _ in
            guard let self=self else {return}
            self.loading=false
            if self.page == .desk {self.redraw()}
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
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.didWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(pauseHover),name:NSWorkspace.screensDidSleepNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.screensDidWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(resetHover),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(environmentChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        sync.checkConnection()
        show(standalone ? .desk:.mini)
        monitor.refresh()
        // Opt-in once during installation. A normal idle launch only pings
        // the local host and makes no usage query.
        if args.contains("--initial-sync") {sync.manual()}
        mainTimer=timer(60,5){[weak self] in
            guard let self=self else {return}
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
            if self.activeDashboard {self.loadTokens()}
            if self.activeDashboard && self.page == .desk {
                self.visible.readClaudePlan()
                if self.showingGravity {self.refreshGravity()}
            }
            if self.activeDashboard && self.page == .tokens {self.loadAccount()}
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
        if !removed.isEmpty {updateJobs()}
        if !testing {
            if modes.isEmpty {taskPort.stop()} else {taskPort.start()}
            completion.watch(modes)
            clientWindows.watch(modes)
        }
    }
    private func seedProvider(_ turns:[ProviderTurn],source:ProviderTask.Source) {
        if source == .kimiWork {providers.recordWork(turns)}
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
        redraw()
    }
    func openTask(_ task:ProviderTask) {
        journal.acknowledge(task)
        if task.state.waiting {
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
                if self.page == .mini {self.resetFocus()}
                if self.page.dashboard {self.redraw()}
            }
        }
    }
    private func watchOutput() {
        guard !testing else {return}
        if !suspended && (page == .banner || page == .preferences) {return}
        let visible=(!suspended && page.dashboard) || (page == .mini && (presentation.mode == .menu || presentation.mode == .edge || compactVisible))
        output.watch(visible ? services.native:[],providers:visible ? Set(providers.enabled):[])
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
    private func updateServices() {
        refreshServiceOrder()
        if !testing {codeActivity.watch(services.native)}
        watchOutput()
        idleNotch?.setCards(presentation.edgeCards)
        if let a=filter,!services.cards.contains(.native(a)) {filter=nil}
        if let id=providers.chartFilter,!services.cards.contains(.provider(id)) {providers.chartFilter=nil}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show(.desk);return true
    }
    @objc private func clientWindowsChanged(_ event:Notification) {
        guard let app=event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {return}
        let exit=event.name==NSWorkspace.didTerminateApplicationNotification
        let launch=event.name==NSWorkspace.didLaunchApplicationNotification
        if launch || exit {
            let card=ServiceInventory.match(app.bundleIdentifier,app.localizedName)
            let previous=presentation.running
            if exit || (card != nil && app.activationPolicy == .regular) {
                presentation.refreshApps(excluding:exit ? app.processIdentifier:nil)
            }
            if previous != presentation.running {
                let changed=refreshServiceOrder()
                idleNotch?.setCards(presentation.edgeCards)
                if (page.dashboard && changed) || (presentation.mode == .edge && (page == .mini || page.dashboard)) {redraw()}
            }
            // An exit changes priority, not the installed inventory. Never
            // walk session folders just because an unrelated app quit.
            if launch && card != nil && app.activationPolicy == .regular {detectServices(force:true)}
        }
        guard Agent.find(app.bundleIdentifier) != nil else {return}
        windows.refresh(accessibility:visible.enabled)
        refreshPermissionClients()
    }
    @objc private func activeChanged() {
        let app=NSWorkspace.shared.frontmostApplication,id=app?.bundleIdentifier
        if id==Bundle.main.bundleIdentifier {return}
        let changed=foregroundID != nil && foregroundID != id
        let lastApp=foreground
        foregroundID=id
        foreground=Agent.find(id)
        if !testing,let app,!app.isTerminated,app.activationPolicy == .regular,
           let card=ServiceInventory.match(id,app.localizedName) {
            presentation.activated(card)
            services.activated(card)
            if refreshServiceOrder() && page.dashboard && standalone {redraw()}
            idleNotch?.setCards(presentation.edgeCards)
            if presentation.mode == .edge && page == .mini {redraw()}
        }
        if !testing {providers.refreshVisible()}
        if changed && page.expanded && !standalone {show(.mini)}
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
        let priorProvider=providerFocus
        let candidate=providers.active ?? (foreground==nil && jobs.isEmpty ? providers.pinned:nil)
        let current=candidate.flatMap{services.cards.contains(.provider($0)) ? $0:nil}
        let live=target == nil ? journal.active.first?.provider:nil
        providerFocus=pendingRequest == nil ? pendingTurn?.provider ?? live ?? current:nil
        compactVisible=target != nil || providerFocus != nil
        if let target=target {focus=target}
        if pendingRequest==nil,pendingTurn==nil,(foreground==nil || foreground != exposed) {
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
    @objc private func environmentChanged() {
        pauseHover()
        activeChanged()
        if standalone && page.expanded {layout()}
        else if page != .banner {show(.mini)} else {layout()}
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
        let interval:TimeInterval=liveClocks ? 1:notch ? 3:6
        if !activeDashboard || deskTimer?.timeInterval != interval {
            deskTimer?.invalidate();deskTimer=nil
        }
        if activeDashboard && deskTimer==nil {
            deskTimer=timer(interval,0.12){[weak self] in
                guard let self else {return}
                self.tick+=1
                if self.page == .tasks {self.canvas.updateClocks()}
                if interval==1 && self.tick%3 != 0 {return}
                if self.presentation.mode == .notch {
                    let before=self.memory
                    self.memory=MemorySample.read()
                    let now=self.memory
                    if (self.detail && before?.details != now?.details) || before?.value != now?.value || before?.pressure != now?.pressure {self.canvas.updateMemory()}
                }
                if !self.jobs.isEmpty {self.loadTokens(full:false)}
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
                visible.probe(.claude,hasCodex:true)
            } else {hasUsageWindow=false;visible.clear()}
        }
        let frontVisible=foreground != nil && foreground == exposed
        let period:Double
        if !enabled {period=0}
        else if (frontVisible && foreground == .claude) || visible.active {period=1.5}
        else if (frontVisible && foreground == .openAI && !data.jobs.contains(where:{$0.agent == .openAI})) ||
                (!sync.connected && ((frontVisible && foreground == .gemini) || (activeDashboard && page == .desk))) {period=3}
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
            if !self.sync.connected && (self.foreground == .gemini || (self.activeDashboard && self.page == .desk)) {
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
        guard !standalone else {show(.desk);return}
        returnMode=presentation.mode
        transition(to:.window)
    }
    func switchDisplay(_ mode:DisplayMode) {
        returnMode=nil
        presentation.savePreference(mode)
        if presentation.mode==mode {redraw();return}
        transition(to:mode)
    }
    private func transition(to mode:DisplayMode,collapsed:Bool=false) {
        guard presentation.mode != mode else {return}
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
        show(collapsed || mode == .menu || mode == .edge ? .mini:.desk)
    }
    func show(_ next:Page) {
        if next == .mini,standalone,let previous=returnMode {
            returnMode=nil
            transition(to:previous,collapsed:true)
            return
        }
        let old=page
        if next != .mini || old != .mini {presentation.resetEdge()}
        if presentation.mode == .edge && next.dashboard && next != .providers {presentation.pinRail()}
        if next != .desk || presentation.mode != .window {canvas.hideRankings()}
        if next == .mini {stopStandaloneAlert()}
        if old == .banner && next != .banner {
            bannerTimer?.invalidate();bannerTimer=nil
            notice=nil
        }
        if next == .preferences {back=old.dashboard ? old:.desk}
        if next == .desk && old != .desk {services.openHome()}
        if old != next {canvas.resetWorkspaceScroll()}
        if next != .desk && next != .tokens {services.frozen=false}
        if next.dashboard {
            if !old.dashboard {updateServices();detectServices()}
            else {refreshServiceOrder()}
        }
        page=next
        if next.dashboard && !testing && !canvas.rankingOpen {providers.refreshVisible(dashboard:true)}
        if next == .tokens {
            if canvas.workspace {canvas.revealChoice()}
            loadAccount()
        }
        if next == .mini {
            detail=false
            resetFocus(relayout:false)
        }
        if next.dashboard && !old.dashboard {
            if presentation.mode == .notch {memory=MemorySample.read()}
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
                guard let self,!self.window.frame.contains(NSEvent.mouseLocation) else {return}
                self.show(.mini)
            }
        }
        layout()
        configureTimers()
        if next == .desk && !testing && !canvas.rankingOpen {
            visible.readClaudePlan()
            if showingGravity {refreshGravity()} else {syncPlanIfNeeded()}
        }
        if canShowAlert && !queued.isEmpty {advance()}
    }
    func layout() {
        watchOutput()
        companionRail()
        if presentation.mode != .notch {
            pauseHover()
            top=44;cutout=0
            presentation.update()
            if !showPanel {
                presentation.dismissWindow(canvas)
                window.withdraw(canvas)
                return
            }
            guard let screen=presentation.screen else {return}
            let size:NSSize
            switch page {
            case .mini:size=presentation.edgeSize
            case .preferences:size=NSSize(width:488,height:top+(presentation.mode == .menu ? 312:250))
            case .banner:size=NSSize(width:464,height:top+79)
            case .providers:size=NSSize(width:min(810,screen.visibleFrame.width-12),height:top+396)
            default:
                let area=screen.visibleFrame
                if standalone {size=NSSize(width:min(936,area.width-16),height:min(612,area.height-20))}
                else if presentation.mode == .edge {size=NSSize(width:min(406,area.width-12),height:min(594,area.height-14))}
                else {size=NSSize(width:min(364,area.width-12),height:presentation.menuHeight)}
            }
            if standalone && page.expanded {
                if window.isVisible {window.withdraw(canvas)}
                presentation.display(canvas,size:size)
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
        case .desk,.tasks,.tokens,.providers:
            width=min(s.frame.width-12,max(796,cutout+560))
            height=top+(page == .providers ? 396:310)
        case .preferences:width=max(488,cutout+210);height=top+250
        case .banner:width=max(464,cutout+202);height=top+79
        }
        let desired=NSRect(x:(center-width/2).rounded(),y:anchor-height,width:width,height:height)
        window.display(canvas,page:page,at:desired,testing:testing,fromOrbit:fromOrbit)
        redraw()
    }
    func redraw() {
        presentation.update()
        if let alertPanel,alertPanel.isVisible {alertView.needsDisplay=true}
        if (presentation.mode == .edge && page == .mini && canvas.bounds.size != presentation.edgeSize) ||
           (presentation.mode == .menu && page == .desk && canvas.h != presentation.menuHeight) {
            layout();return
        }
        guard showPanel,!suspended,!window.closing else {return}
        if companion != nil {companionRail()}
        canvas.glass.install(in:canvas)
        canvas.prepareLists()
        canvas.needsDisplay=true
        refreshAccessibility()
    }
    func refreshAccessibility() {
        let text:String
        switch page {
        case .mini:
            if presentation.mode == .edge {text=DisplayMode.edge.title+" · "+presentation.edgeCards.map(\.name).joined(separator:" · ")}
            else if let request=pendingRequest {text=request.name+" · "+request.headline}
            else if let task=pendingTurn {text=task.name+" · "+task.status}
            else if let id=providerFocus {text=id.name+" "+(providers.readings[id]?.quotaWindows.first?.remaining ?? "—")}
            else {text=focus.rawValue+" "+data.overview(focus)+tr("，点按展开工作台",", open dashboard")}
        case .banner where notice?.attention != nil:
            guard let item=notice?.attention else {return}
            text=item.name+" · "+item.headline+" · "+item.caption
        case .providers:text=tr("服务与用量","Connections")+" · "+providers.selected.name
        case .banner:
            if let item=notice?.task {text=item.name+" · "+item.status+(item.tokens.map{" · "+exact($0)+" tokens"} ?? "")}
            else {text=tr("星轨提醒","Agent Orbit notification")}
        case .preferences:text=tr("设置，语言，显示方式，退出插件","Settings, language, display mode, quit")+" · "+presentation.mode.title
        case .tasks:text=tr("进行中","Running")+" \(runningCount)   "+tr("最近结束","Recent")+" \(recentCount)"
        case .tokens:return // The chart sets its label from the already computed series.
        default:
            let shown=canvas.workspace ? (presentation.mode == .edge ? [canvas.inspected].compactMap{$0}:services.cards):Array(services.visible)
            text=shown.map { item in
                if case .provider(let id)=item {return id.name+" "+(providers.readings[id]?.quotaWindows.first?.remaining ?? "—")}
                guard case .native(let a)=item else {return ""}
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
        presentation.buildMenu()
        if !testing {defaults.set(english ? "en":"zh",forKey:"language")}
        redraw()
    }
    func selectSpan(_ s:TokenSpan){span=s;loadAccount();redraw()}
    func selectAgent(_ a:Agent?){providers.chartFilter=nil;services.reveal(a.map(ServiceCard.native));filter=a;redraw()}
    func selectProvider(_ id:ProviderID,period:TokenSpan?=nil){
        filter=nil
        providers.chartFilter=id
        services.reveal(.provider(id))
        if let period {span=period}
        if span != .all,providers.totals[id] != nil,usage(span,filtered:true).providers[id]==nil {span = .all}
        redraw()
    }
    func providerSettings(_ id:ProviderID?=nil) {
        nativeConnection=nil
        if let id {providers.selected=id}
        providers.message=nil
        show(.providers)
    }
    func usage(_ span:TokenSpan,filtered:Bool=false,daily:Bool=false)->TokenSeries {
        book.series(span,agent:filtered ? filter:nil,providers:providers.history,selected:filtered ? providers.chartFilter:nil,
                    deepAPI:providers.modes[.deepseek] != nil,available:services.native,daily:daily)
    }
    func openClient(_ card:ServiceCard) {
        guard !testing else {return}
        let apps=NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular && !$0.isTerminated}
        let names:[String]
        switch card {
        case .native(.openAI):names=["Codex","ChatGPT"]
        case .native(.gemini):names=showingGravity ? ["Antigravity","Gemini"]:["Gemini","Antigravity"]
        case .native(.claude):names=["Claude","Claude Code"]
        case .provider(let id):names=id.appNames
        }
        let match=names.lazy.compactMap{ name in apps.first{$0.localizedName==name || $0.bundleURL?.deletingPathExtension().lastPathComponent==name} }.first
        if let match,match.activate(options:[]) {if !standalone {show(.mini)};return}
        if case .native(let a)=card,NSWorkspace.shared.urlForApplication(withBundleIdentifier:a.bundle) != nil {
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
    func taskFiles(_ job:Job,_ deliver:@escaping ([(URL,Int)])->Void) {
        if job.agent == .openAI {
            tokenQueue.async { [weak self] in deliver(self?.index.taskSources(job.id) ?? []) }
        } else {
            deliver(book.taskFiles[job.id].map{[($0,book.tokens(for:job) ?? 0)]} ?? [])
        }
    }
    func tokens(for job:Job)->Int? {codeActivity.tokens(job) ?? book.tokens(for:job)}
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
        guard page == .tokens,services.native.contains(.openAI),providers.chartFilter==nil,span != .today,!readingAccount,Date()>=accountDue else {return}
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
                    self.book.hours[.gemini]==merged.hours[.gemini] && self.book.hours[.claude]==merged.hours[.claude]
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
        lastAuto=Date()
        monitor.refresh()
        monitor.requestLive()
        if page == .desk {redraw()}
    }
    private func updateJobs(_ paint:Bool=true,reorder:Bool=true) {
        let moved=reorder && page.dashboard && refreshServiceOrder()
        syncAttention()
        if page == .tasks || (page == .mini && foreground == .openAI) {configureTimers()}
        if page == .mini {resetFocus()}
        if paint || moved {redraw()}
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
            for job in state.jobs {services.used(.native(job.agent),at:job.start)}
            sync.update(state.jobs,events)
            if state.claudeReadings.last != previous.claudeReadings.last || state.claude?.plan != previous.claude?.plan {
                recordClaude()
                if state.claude?.plan==nil && !state.claudeReadings.isEmpty {visible.readClaudePlan()}
            }
            if activeDashboard && (state.jobs != previous.jobs || !events.isEmpty) {loadTokens()}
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
        for job in live where job.isGravity || job.isClaudeCode || (job.agent == .openAI && job.threadID != nil) {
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
        } else if notice != nil,!urgent.isEmpty {
            if let current=notice {queued.append(current)}
            advance()
        } else if canShowAlert {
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
        if canShowAlert {advance()}
    }
    private func advance() {
        guard !queued.isEmpty else {return}
        display(queued.removeFirst())
    }
    private func display(_ message:Notice) {
        notice=message
        if standalone && page.expanded,let screen=presentation.screen {
            if alertPanel==nil {
                let panel=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                panel.prepare(alertView);alertPanel=panel
            }
            let frame=presentation.frame(for:.banner,size:NSSize(width:464,height:alertView.top+79),screen:screen)
            alertPanel?.display(alertView,page:.banner,at:frame,testing:testing)
        } else {show(.banner)}
        if !testing {
            bannerTimer?.invalidate()
            bannerTimer=Timer.scheduledTimer(withTimeInterval:message.urgent ? 10:6,repeats:false){[weak self] _ in self?.dismissBanner()}
        }
    }
    private func stopStandaloneAlert() {
        guard let panel=alertPanel else {return}
        bannerTimer?.invalidate();bannerTimer=nil
        panel.withdraw(alertView)
        alertPanel=nil;notice=nil
    }
    func dismissBanner() {
        if alertPanel != nil {stopStandaloneAlert();advance()}
        else {show(.mini)}
    }
}
