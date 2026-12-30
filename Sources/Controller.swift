import AppKit

final class TopPanel:NSPanel {
    override var canBecomeMain:Bool {false}
    override var canBecomeKey:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
}
final class Controller:NSObject,NSApplicationDelegate {
    private lazy var window=TopPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private lazy var canvas=IslandView(self)
    private var blur:NSVisualEffectView?
    private let holder=NSView()
    private let monitor=Monitor()
    private let windows=WindowTracker()
    let visible=VisibleStatus()
    let sync=UsageSync()
    private var nativeGemini:Quota?
    private var foreground:Agent?
    private var exposed:Agent?
    private var compactVisible=false
    private var showPanel:Bool {page != .mini || compactVisible}
    private var secondary=[Job]()
    private var outside:Any?
    private var mainTimer:Timer?,deskTimer:Timer?,probeTimer:Timer?,bannerTimer:Timer?,resetTimer:Timer?
    private var tick=0
    private var probePeriod:Double=0
    private var lastAccess=false
    private(set) var hasUsageWindow=false
    private(set) var geminiHint:String?
    private var hintTimer:Timer?
    private var queued=[Notice]()
    private var testing=false
    private var wasDemo=false
    private var foregroundID:String?
    private var previousSync=Date.distantPast
    private var dispatched=[String:Date]()
    private var lastAuto:Date = .distantPast
    private var screen:NSScreen?
    private(set) var top:CGFloat=38, cutout:CGFloat=221
    private(set) var page=Page.mini
    private(set) var notice:Notice?
    private(set) var data=Snapshot()
    private(set) var focus:Agent = .openAI
    private(set) var memory:MemorySample?
    private(set) var recent=[ResultEvent]()
    private(set) var offset=0
    private(set) var recentPage=false
    private(set) var synced=false
    private(set) var glass=defaults.bool(forKey:"glass")
    private(set) var loading=false
    private(set) var refreshError=false
    var detail=false
    var hideTitles:Bool {defaults.bool(forKey:"private")}
    var notifyTasks:Bool {!defaults.bool(forKey:"muteJobs")}
    var notifyQuota:Bool {!defaults.bool(forKey:"muteQuota")}
    var jobs:[Job] {data.jobs+secondary.filter{job in !data.jobs.contains{$0.agent==job.agent}}}
    var totalRows:Int {recentPage ? recent.count:jobs.count}

    func applicationDidFinishLaunching(_ notification:Notification) {
        let args=CommandLine.arguments
        testing=args.contains("--verify")
        if !testing,let bundle=Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier:bundle).contains(where:{$0.processIdentifier != getpid()}) {
            NSApp.terminate(nil);return
        }
        window.isOpaque=false
        window.backgroundColor = .clear
        window.hidesOnDeactivate=false
        window.isMovable=false
        window.isReleasedWhenClosed=false
        window.becomesKeyOnlyIfNeeded=true
        window.isFloatingPanel=true
        window.level=NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+2)
        window.collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        window.animationBehavior = .none
        window.contentView=holder
        holder.wantsLayer=true
        canvas.wantsLayer=true
        canvas.layerContentsRedrawPolicy = .onSetNeedsDisplay
        holder.addSubview(canvas)
        monitor.callback={ [weak self] snap,events in self?.receive(snap,events) }
        monitor.liveDone={ [weak self] success in
            guard let self=self else {return}
            self.loading=false
            self.refreshError = !success
            self.redraw()
        }
        visible.result={ [weak self] list,out in
            guard let self=self else {return}
            self.secondary=list
            self.handle(out)
            self.updateJobs()
            self.configureTimers()
        }
        data.gemini=GeminiUsage.cached()
        // Retain a known weekly boundary across restarts. A different default
        // Google account in Chrome must not silently replace the desktop meter.
        nativeGemini=data.gemini
        sync.reference={ [weak self] in self?.nativeGemini }
        sync.onState={ [weak self] in
            self?.configureTimers()
            self?.redraw()
        }
        sync.report={ [weak self] q,err,reason in
            guard let self=self else {return}
            if let q=q {
                let old=self.data
                self.data.gemini=q
                GeminiUsage.cache(q)
                self.checkQuota(old)
            } else if err == .offline && reason == .manual && self.hasUsageWindow && self.visible.enabled {
                self.nativeRefresh()
            }
            self.configureTimers()
            self.redraw()
        }
        visible.usage={ [weak self] quota,window in
            guard let self=self else {return}
            let changed=self.hasUsageWindow != window
            self.hasUsageWindow=window
            guard let reading=quota,reading.valid else {
                if changed {self.redraw()}
                return
            }
            let old=self.data
            self.nativeGemini=reading
            // A stale settings page must never revert a newer Chrome measurement.
            if let current=old.gemini,current.live,current.valid,
               reading.date.timeIntervalSince(current.date)<45,
               UsageSocket.consistent(current,with:reading) {
                if changed {self.redraw()}
                return
            }
            if let prev=old.gemini,prev.primary == reading.primary,prev.week == reading.week,
               abs(reading.date.timeIntervalSince(prev.date))<60 {
                if changed {self.redraw()}
                return
            }
            self.data.gemini=reading
            GeminiUsage.cache(reading)
            self.checkQuota(old)
            self.redraw()
        }
        windows.changed={ [weak self] agent in
            guard let self=self else {return}
            self.exposed=agent
            if self.page == .mini {self.resetFocus()}
            self.configureTimers()
        }
        activeChanged()
        if testing {
            guard let arg=args.firstIndex(of:"--verify"),arg+1<args.count else {exit(2)}
            runVerification(args[arg+1])
            return
        }
        let nc=NSWorkspace.shared.notificationCenter
        nc.addObserver(self,selector:#selector(activeChanged),name:NSWorkspace.didActivateApplicationNotification,object:nil)
        for event in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didHideApplicationNotification,NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(self,selector:#selector(clientWindowsChanged(_:)),name:event,object:nil)
        }
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.didWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(environmentChanged),name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(environmentChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        sync.checkConnection()
        show(.mini)
        monitor.refresh()
        // Opt-in once during installation. A normal idle launch only pings
        // the local host and makes no usage query.
        if args.contains("--initial-sync") {sync.manual()}
        if args.contains("--exercise") {exercise()}
        mainTimer=timer(60,5){[weak self] in
            guard let self=self else {return}
            self.monitor.refresh()
            if !self.sync.connected || self.hasUsageWindow {self.visible.readGemini()}
            self.fireReminders()
            self.configureTimers()
        }
        startReminderTimer()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        show(.desk);return true
    }
    @objc private func clientWindowsChanged(_ event:Notification) {
        guard let app=event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              Agent.find(app.bundleIdentifier) != nil else {return}
        windows.refresh(accessibility:visible.enabled)
    }
    @objc private func activeChanged() {
        let id=NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if id==Bundle.main.bundleIdentifier {return}
        let changed=foregroundID != nil && foregroundID != id
        let lastApp=foreground
        foregroundID=id
        foreground=Agent.find(id)
        if changed && (page == .desk || page == .preferences) {show(.mini)}
        if page == .mini {resetFocus()}
        if !testing {
            windows.refresh(accessibility:visible.enabled)
            if lastApp == .claude && foreground != .claude {visible.probe(.claude,hasCodex:true)}
            if foreground == .gemini || lastApp == .gemini {visible.readGemini()}
            if foreground == .claude {visible.probe(.claude,hasCodex:true)}
            configureTimers()
        }
    }
    private func resetFocus(relayout:Bool=true) {
        let target=WindowVisibility.target(front:foreground,exposed:exposed,running:jobs.first?.agent)
        let wasVisible=compactVisible,old=focus
        compactVisible=target != nil
        if let target=target {focus=target}
        guard relayout else {return}
        if wasVisible != compactVisible {layout()}
        else if old != focus {redraw()}
    }
    @objc private func environmentChanged() {
        activeChanged()
        if page != .banner {show(.mini)} else {layout()}
        fireReminders()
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
        if page == .desk {
            if deskTimer == nil {
                deskTimer=timer(1,0.12){[weak self] in
                    guard let self=self else {return}
                    self.tick+=1
                    if self.tick%3 == 0 {
                        let before=self.memory
                        let now=MemorySample.read()
                        self.memory=now
                        if self.detail || before?.value != now?.value || before?.pressure != now?.pressure {
                            self.redraw()
                            return
                        }
                    }
                    if !self.recentPage && !self.jobs.isEmpty {self.canvas.updateClocks()}
                }
            }
        } else {
            deskTimer?.invalidate()
            deskTimer=nil
        }
        let enabled=visible.enabled
        if enabled != lastAccess {
            lastAccess=enabled
            windows.refresh(accessibility:enabled)
            if enabled {
                visible.readGemini()
                visible.probe(.claude,hasCodex:true)
            } else {hasUsageWindow=false}
            redraw()
        }
        let frontVisible=foreground != nil && foreground == exposed
        let period:Double
        if !enabled {period=visible.wantsAccess ? 6:0}
        else if (frontVisible && foreground == .claude) || visible.active {period=1.5}
        else if (frontVisible && ((foreground == .gemini && !sync.connected) || foreground == .openAI)) || page == .desk {period=3}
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
            if !self.sync.connected && (self.foreground == .gemini || (self.page == .desk && self.focus == .gemini)) {
                self.visible.readGemini()
            }
            if self.visible.active || self.foreground == .claude || self.foreground == .openAI {
                self.visible.probe(self.foreground,hasCodex:self.data.jobs.contains{$0.agent == .openAI})
            }
        }
    }
    func show(_ next:Page) {
        if page == .banner && next != .banner {
            bannerTimer?.invalidate();bannerTimer=nil
            notice=nil
        }
        page=next
        if !testing && (next == .preferences || next == .desk) {sync.checkConnection()}
        if next == .mini {
            recentPage=false
            offset=0
            resetFocus(relayout:false)
        }
        if next == .desk {
            memory=MemorySample.read()
            if !testing {visible.readGemini()}
            if !testing && -previousSync.timeIntervalSinceNow > 5 {monitor.refresh()}
        }
        if let old=outside {NSEvent.removeMonitor(old);outside=nil}
        if !testing && (page == .desk || page == .preferences) {
            outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] _ in
                guard let self=self,!self.window.frame.contains(NSEvent.mouseLocation) else {return}
                self.show(.mini)
            }
        }
        layout()
        configureTimers()
        if next == .mini && !queued.isEmpty {advance()}
    }
    func layout() {
        guard showPanel else {
            // Withdraw the NSPanel entirely. Neither a glass blur nor an
            // invisible hit target should remain over the user's menu bar.
            if window.isVisible {window.orderOut(nil)}
            return
        }
        guard let s=WindowVisibility.islandScreen else {return}
        screen=s
        var center=s.frame.midX
        var anchor=s.frame.maxY
        if let a=s.auxiliaryTopLeftArea,let b=s.auxiliaryTopRightArea,s.safeAreaInsets.top>0 {
            cutout=ceil(b.minX-a.maxX)
            center=(a.maxX+b.minX)*0.5
            top=ceil(s.safeAreaInsets.top)
        } else {
            cutout=0;top=34;anchor=s.visibleFrame.maxY
        }
        let width:CGFloat,height:CGFloat
        switch page {
        case .mini: width=cutout+148;height=top
        case .desk:
            width=max(421,cutout+200)
            height=top+(glass ? 510:496)+(detail ? 17:0)
        case .preferences:width=max(421,cutout+200);height=top+530
        case .banner:
            width=max(399,cutout+178)
            if case .low?=notice {height=top+83}
            else {height=top+72}
        }
        let desired=NSRect(x:(center-width/2).rounded(),y:anchor-height,width:width,height:height)
        let rect=NSRect(origin:.zero,size:desired.size)
        window.setFrame(desired,display:false)
        holder.frame=rect
        if glass {
            if blur==nil {
                let effect=NSVisualEffectView(frame:rect)
                effect.blendingMode = .behindWindow
                effect.material = .underWindowBackground
                effect.appearance = NSAppearance(named:.aqua)
                effect.state = .active
                effect.wantsLayer=true
                effect.layer?.masksToBounds=true
                effect.layer?.maskedCorners=[.layerMinXMinYCorner,.layerMaxXMinYCorner]
                holder.addSubview(effect,positioned:.below,relativeTo:canvas)
                blur=effect
            }
            blur?.frame=rect
            blur?.layer?.cornerRadius=canvas.radius
        } else {
            blur?.removeFromSuperview()
            blur=nil
        }
        canvas.frame=rect
        window.hasShadow = page != .mini
        window.invalidateShadow()
        if !testing {window.orderFrontRegardless()}
        redraw()
    }
    func redraw() {
        guard showPanel else {return}
        canvas.needsDisplay=true
        let access=lastAccess ? "辅助功能已启用":"辅助功能未启用"
        let overview=Agent.allCases.map{$0.rawValue+" "+data.overview($0)}.joined(separator:"，")
        let text=page == .mini ? "\(focus.rawValue) \(data.overview(focus))，点按展开工作台":"Agent Island，\(jobs.count) 个任务，系统内存 \(memory?.value ?? "")，\(overview)，\(access)"
        canvas.setAccessibilityLabel(text)
        window.invalidateCursorRects(for:canvas)
    }

    // Test only our own NSPanel, through the actual AppKit event dispatch path.
    // No synthetic input is posted to other applications or to the WindowServer.
    private func exercise() {
        func check(_ ok:Bool,_ what:String) {
            print(ok ? "PASS":"FAIL",what)
            fflush(stdout)
            if !ok {exit(3)}
        }
        func click(_ x:CGFloat,_ y:CGFloat) {
            print("click",x,y,"on",self.page)
            let point=self.canvas.convert(NSPoint(x:x,y:y),to:nil)
            check(self.holder.hitTest(point) === self.canvas,"view hit")
            for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                if let event=NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:self.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {
                    self.window.sendEvent(event)
                }
            }
        }
        func usage(_ phase:String) {
            var info=rusage_info_v2()
            let result=withUnsafeMutablePointer(to:&info) {
                $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {proc_pid_rusage(getpid(),RUSAGE_INFO_V2,$0)}
            }
            if result==0 {
                var tb=mach_timebase_info_data_t()
                mach_timebase_info(&tb)
                print(phase,"uptime",ProcessInfo.processInfo.systemUptime,"cpu_ns",(info.ri_user_time+info.ri_system_time)*UInt64(tb.numer)/UInt64(tb.denom),"footprint_bytes",info.ri_phys_footprint,"timers",self.tick,"page",self.page)
                fflush(stdout)
            }
        }
        func later(_ seconds:Double,_ block:@escaping()->Void) {DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:block)}
        later(1.5) {
            check(self.synced && self.window.isVisible && self.page == .mini,"monitor and notch visible")
            print("window",self.window.frame,"level",self.window.level.rawValue,"Codex",self.data.codex?.first?.left ?? -1,"jobs",self.data.jobs.count)
            usage("compact")
            click(36,self.top/2)
        }
        later(2.1) {
            check(self.page == .desk && self.memory != nil,"open dashboard from left wing")
            usage("expanded_start")
        }
        later(12.1) {
            usage("expanded_end")
            check(self.tick>=3 && self.page == .desk,"live panel updates")
            click(self.window.frame.width-31,self.top/2)
        }
        later(12.6) {
            check(self.page == .preferences,"settings button")
            click(72,self.window.frame.height-36)
        }
        later(13.1) {
            check(self.page == .banner,"completion alert")
            self.dismissBanner()
        }
        later(13.5) {click(185,self.window.frame.height-36)}
        later(14.1) {
            check(self.page == .banner && self.window.frame.height==self.top+83,"low usage alert")
            self.dismissBanner()
        }
        later(14.6) {self.show(.mini)}
        later(15.1) {click(self.window.frame.width-34,self.top/2)}
        later(15.5) {
            check(self.page == .desk,"open dashboard from right wing")
            self.show(.mini)
        }
        later(16.0) {
            check(self.deskTimer==nil && self.outside==nil,"sampling stopped on collapse")
            usage("after_collapse")
        }
        later(21.0) {
            usage("compact_again")
            exit(0)
        }
    }
    func toggle(){show(page == .mini ? .desk:.mini)}
    func move(_ step:Int){offset=min(max(0,totalRows-2),max(0,offset+step));redraw()}
    func switchList(){recentPage.toggle();offset=0;redraw()}
    func changeFocus(_ a:Agent){focus=a;show(.desk)}
    func setGlass(_ value:Bool) {
        glass=value
        if !testing {defaults.set(value,forKey:"glass")}
        layout()
    }
    func pref(_ key:String){
        defaults.set(!defaults.bool(forKey:key),forKey:key)
        redraw()
    }
    func open(_ a:Agent) {
        show(.mini)
        if !testing {a.openApp()}
    }
    func refreshFocus() {
        guard !testing else {return}
        if focus == .openAI {reload();return}
        monitor.refresh()
        if focus == .gemini {
            if sync.enabled {sync.manual()}
            else if visible.enabled {nativeRefresh()}
            else {show(.preferences)}
        } else {visible.probe(.claude,hasCodex:true)}
    }
    func toggleSync() {
        guard !testing else {return}
        sync.toggle()
        sync.update(data.jobs,[])
        configureTimers()
        redraw()
    }
    private func nativeRefresh() {
        visible.readGemini(refresh:true)
        geminiHint=hasUsageWindow ? "正在同步…":"请打开「用量限额」"
        hintTimer?.invalidate()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.85){[weak self] in self?.visible.readGemini()}
        hintTimer=Timer.scheduledTimer(withTimeInterval:3.5,repeats:false){[weak self] _ in
            self?.geminiHint=nil
            self?.redraw()
        }
        redraw()
    }
    func reload() {
        guard !loading && !testing else {return}
        loading=true
        refreshError=false
        lastAuto=Date()
        monitor.refresh()
        monitor.requestLive()
        redraw()
    }
    private func updateJobs(_ paint:Bool=true) {
        offset=min(offset,max(0,totalRows-2))
        if page == .mini {resetFocus()}
        if paint {redraw()}
    }
    private func receive(_ incoming:Snapshot,_ events:[ResultEvent]) {
        var state=incoming
        state.gemini=data.gemini
        let previous=data
        data=state
        let minuteChanged=Int(Date().timeIntervalSince1970/60) != Int(previousSync.timeIntervalSince1970/60)
        previousSync=Date()
        let first = !synced
        synced=true
        if !testing {
            sync.update(state.jobs,events)
            if !refreshError || state.codex?.date != previous.codex?.date {refreshError=false}
            handle(events)
            if !first || (state.codex.map{abs($0.date.timeIntervalSinceNow)<300} ?? false) {checkQuota(previous)}
            let old = -(state.codex?.date ?? .distantPast).timeIntervalSinceNow > 900
            let reset = state.codex?.primary?.fresh == false
            if !loading && -lastAuto.timeIntervalSinceNow > 1800 &&
                ((first && (old || reset)) || (reset && (foreground == .openAI || page == .desk))) {
                reload()
            }
        }
        let needsPaint:Bool
        if page == .mini {
            let q1=previous.quota(focus), q2=state.quota(focus)
            needsPaint=first || minuteChanged || q1?.primary != q2?.primary || q1?.week != q2?.week ||
                previous.geminiCount != state.geminiCount || previous.jobs.count != state.jobs.count
        } else {
            var old=previous
            if let x=old.codex?.date,let y=state.codex?.date,hm(x)==hm(y) {
                old.codex?.date=y
                old.codex?.live=state.codex?.live ?? false
            }
            needsPaint=first || minuteChanged || old != state || !events.isEmpty
        }
        updateJobs(needsPaint)
    }
    private func handle(_ entries:[ResultEvent]) {
        dispatched=dispatched.filter{-$0.value.timeIntervalSinceNow<1800}
        for e in entries where dispatched[e.job.id]==nil {
            dispatched[e.job.id]=Date()
            recent.insert(e,at:0)
            if recent.count>12 {recent.removeLast()}
            if notifyTasks && (e.end == .done || e.end == .unknown || e.end == .fail) {
                if e.end == .unknown && e.job.agent == .gemini {continue}
                push(.finished(e))
            }
        }
    }
    private func checkQuota(_ old:Snapshot) {
        guard notifyQuota else {return}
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
    func remind(_ a:Agent,_ limit:WindowLimit) {
        if !wasDemo && !testing {
            defaults.set(limit.reset,forKey:"reset-\(a.rawValue)-\(limit.minutes)")
            startReminderTimer()
        }
        dismissBanner()
    }
    private func reminders() -> [(Agent,String,Date)] {
        var result=[(Agent,String,Date)]()
        for (k,v) in defaults.dictionaryRepresentation() where k.hasPrefix("reset-") {
            if let d=v as? Date,let a=Agent.allCases.first(where:{k.hasPrefix("reset-"+$0.rawValue+"-")}) {
                result.append((a,k,d))
            }
        }
        return result
    }
    private func startReminderTimer() {
        resetTimer?.invalidate()
        guard let d=reminders().map({$0.2}).min() else {return}
        resetTimer=Timer.scheduledTimer(withTimeInterval:max(0.5,d.timeIntervalSinceNow),repeats:false){[weak self] _ in self?.fireReminders()}
    }
    private func fireReminders() {
        for (a,key,when) in reminders() where when<=Date() {
            defaults.removeObject(forKey:key)
            if -when.timeIntervalSinceNow<3600 {
                push(.ready(a,a.rawValue+" 已到重置时间"))
                if a == .openAI {reload()}
            }
        }
        startReminderTimer()
    }
    private func push(_ message:Notice) {
        if queued.count<8 {queued.append(message)}
        if page == .mini {advance()}
    }
    private func advance() {
        guard !queued.isEmpty else {return}
        display(queued.removeFirst(),demo:false)
    }
    private func display(_ message:Notice,demo:Bool) {
        wasDemo=demo
        notice=message
        show(.banner)
        if !testing {
            bannerTimer?.invalidate()
            bannerTimer=Timer.scheduledTimer(withTimeInterval:6,repeats:false){[weak self] _ in self?.dismissBanner()}
        }
    }
    func dismissBanner() {
        if wasDemo {wasDemo=false;show(.preferences)}
        else {show(.mini)}
    }
    func demo(_ low:Bool) {
        if low {
            display(.low(.openAI,WindowLimit(left:5,reset:Date().addingTimeInterval(4319),minutes:300)),demo:true)
        } else {
            let j=Job(id:"test",agent:.openAI,title:"测试任务已完成",start:Date().addingTimeInterval(-512),isCodex:true)
            display(.finished(ResultEvent(job:j,end:.done,at:Date())),demo:true)
        }
    }
    // Verification runs on an offscreen panel. No screen recording or preference writes.
    private func runVerification(_ folder:String) {
        let c=CodexReader(),l=ClientLogs()
        var sample=Snapshot()
        sample.codex=c.update()
        sample.sqlAvailable=c.available
        sample.jobs=c.current
        l.update(&sample)
        sample.jobs=sample.jobs.map{Job(id:$0.id,agent:$0.agent,title:$0.isCodex ? "开发刘海工作台":$0.agent.rawValue+" 回复",start:$0.start,isCodex:$0.isCodex)}
        receive(sample,[])
        foreground = .openAI
        exposed = .openAI
        setGlass(false)
        let dir=URL(fileURLWithPath:folder)
        var passed=true
        func check(_ test:Bool,_ name:String) {
            print(test ? "PASS":"FAIL", name)
            if !test {passed=false}
        }
        func shot(_ file:String) {
            guard let rep=canvas.surface() else {passed=false;return}
            do {try rep.representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(file+".png"))} catch {passed=false;print(error)}
            print(file,Int(canvas.bounds.width),Int(canvas.bounds.height),rep.pixelsWide,rep.pixelsHigh)
        }
        show(.mini)
        shot("01-收起")
        if let s=screen {
            print("screen",s.frame,"notch",cutout,top,"frame",window.frame)
            check(abs(window.frame.maxY-s.frame.maxY)<1 || cutout==0,"top edge")
            if let a=s.auxiliaryTopLeftArea,let b=s.auxiliaryTopRightArea {
                check(abs(a.maxX-window.frame.minX-74)<=1 && abs(window.frame.maxX-b.minX-74)<=1,"notch clearance")
            }
        }
        canvas.click(NSPoint(x:34,y:19))
        check(page == .desk && memory != nil,"click to open and read physical memory")
        shot("02-工作台")
        canvas.click(NSPoint(x:112,y:top+320))
        check(detail,"memory drill-down")
        shot("03-内存明细")
        detail=false
        canvas.click(NSPoint(x:390,y:18))
        check(page == .preferences,"settings")
        shot("04-设置")
        canvas.click(NSPoint(x:314,y:160))
        check(glass,"glass switch")
        canvas.click(NSPoint(x:373,y:18))
        check(page == .desk,"back from settings")
        shot("05-液态玻璃")
        setGlass(false)
        changeFocus(.claude)
        shot("06-Claude")
        changeFocus(.gemini)
        shot("07-Gemini")
        demo(false)
        check(page == .banner,"task completion preview")
        shot("08-完成测试")
        dismissBanner()
        demo(true)
        shot("09-额度测试")
        canvas.click(NSPoint(x:325,y:top+26))
        check(page == .preferences,"demo reminder has no side effects")
        show(.mini)
        let job=Job(id:"fixture",agent:.gemini,title:"测试",start:Date().addingTimeInterval(-12))
        let event=ResultEvent(job:job,end:.done,at:Date())
        handle([ResultEvent(job:job,end:.stop,at:Date())])
        check(page == .mini,"no banner for cancellation")
        dispatched.removeAll()
        handle([event,event])
        check((!notifyTasks || page == .banner) && queued.isEmpty && recent.count==2,"completion only once")
        // Replay window, job and alert transitions on the offscreen panel.
        // No real client is minimized, activated or sent an input event.
        if page == .banner {dismissBanner()}
        exposed=nil
        foreground = .openAI
        data.jobs=[]
        secondary=[]
        updateJobs()
        check(page == .mini && !showPanel && !window.isVisible,"no residual quota with a minimized front app")
        foreground=nil
        exposed = .claude
        resetFocus()
        check(showPanel && focus == .claude,"idle split-screen client is visible")
        exposed=nil
        resetFocus()
        check(!showPanel,"no recent focus fallback")
        var fake=Snapshot()
        fake.jobs=[job]
        receive(fake,[])
        check(showPanel && focus == .gemini,"task on a different Space wakes the notch")
        exposed = .openAI
        foreground = .openAI
        resetFocus()
        check(showPanel && focus == .openAI,"visible focused client has priority")
        exposed=nil
        resetFocus()
        check(showPanel && focus == .gemini,"minimizing switches to running client")
        receive(Snapshot(),[])
        check(!showPanel,"last task ends while clients are minimized")
        display(.finished(event),demo:false)
        check(showPanel && page == .banner,"completion appears even when idle")
        dismissBanner()
        check(!showPanel && page == .mini,"completion returns to hidden")
        secondary=[job]
        updateJobs()
        check(showPanel && focus == job.agent,"accessibility task keeps notch visible")
        secondary=[]
        updateJobs()
        setGlass(true)
        check(!showPanel,"glass mode leaves no overlay")
        show(.desk)
        check(showPanel && page == .desk,"manual workbench remains accessible")
        show(.mini)
        check(!showPanel && outside==nil && deskTimer==nil,"manual collapse returns to hidden")
        print("memory",memory?.value ?? "-",memory?.state ?? "-")
        exit(passed ? 0:1)
    }
}
