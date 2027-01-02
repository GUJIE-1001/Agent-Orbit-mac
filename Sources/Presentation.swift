import AppKit

enum DisplayMode:String,CaseIterable {
    case notch,edge,menu,window,orb
    var title:String {
        switch self {
        case .notch:return tr("刘海","Notch")
        case .edge:return tr("边缘停靠","Edge Dock")
        case .menu:return tr("菜单栏","Menu Bar")
        case .window:return tr("独立窗口","Window")
        case .orb:return tr("悬浮球","Floating Orb")
        }
    }
    var symbol:String {
        switch self {
        case .notch:return "macbook"
        case .edge:return "sidebar.right"
        case .menu:return "menubar.rectangle"
        case .window:return "macwindow"
        case .orb:return "circle.hexagongrid"
        }
    }
}

// One controller and one working surface. Only the active host has an entry
// point. The regular app window can stay open while a separate alert appears.
final class OrbitPresentation:NSObject,NSWindowDelegate {
    unowned let controller:Controller
    private let testing:Bool
    private(set) var mode:DisplayMode = .notch
    private(set) var status:NSStatusItem?
    private(set) var main:NSWindow?
    private(set) var left=false
    private var fraction:CGFloat=0.56
    private var screenID:NSNumber?
    private var orbX:CGFloat=0.88
    private var orbY:CGFloat=0.28
    private var orbScreenID:NSNumber?
    private(set) var orbHovering=false
    private(set) var orbSelected:ServiceCard?
    private var orbPending:ServiceCard?
    private var orbPreviewTimer:Timer?
    private var orbDismissTimer:Timer?
    private var orbDragOrigin:NSPoint?
    private(set) var hovering=false
    private(set) var expanded=false
    private(set) var menuExpanded=false
    private(set) var menuPullExtra:CGFloat=0
    var menuCompact:Bool {mode == .menu && controller.page == .desk && !menuExpanded}
    func resetMenuStage() {menuExpanded=false;menuPullExtra=0}
    func ensureMenuExpanded() {menuExpanded=true;menuPullExtra=0}
    func setMenuPull(_ extra:CGFloat) {
        guard mode == .menu,menuCompact else {return}
        let clamped=max(0,min(96,extra.rounded()))
        guard clamped != menuPullExtra else {return}
        menuPullExtra=clamped
        controller.layout()
    }
    func setMenuExpanded(_ on:Bool) {
        guard mode == .menu else {return}
        let changed=menuExpanded != on || menuPullExtra != 0
        guard changed else {return}
        menuPullExtra=0
        menuExpanded=on
        if on {controller.resetMenuListOffset()}
        controller.layout()
    }
    private var selected:ServiceCard?
    private var pending:ServiceCard?
    private var preview:Timer?
    private var dismissDetailTimer:Timer?
    private var collapseEdgeTimer:Timer?
    private(set) var running=Set<ServiceCard>()
    private var claudeCLIActive=false
    private(set) var front:ServiceCard?
    private var recentFront:ServiceCard?
    private var edgeMonitor:Any?
    private var previousMenu:NSMenu?
    private var anchor:NSPoint?
    private var moved=false
    private var changing=false
    private var menuTitle:String?
    private var menuIconKey:String?
    enum Indicator:Int,CaseIterable {
        case auto,quota,reset,speed,burn,tasks,icon
        var title:String {
            switch self {
            case .auto:return tr("自动","Auto")
            case .quota:return tr("额度","Quota")
            case .reset:return tr("重置","Reset")
            case .speed:return "tok/s"
            case .burn:return "tok/min"
            case .tasks:return tr("任务","Tasks")
            case .icon:return tr("图标","Icon")
            }
        }
    }
    private(set) var indicators:[Indicator]=[.auto]
    func setIndicator(_ value:Indicator) {
        if value == .auto || value == .icon {indicators=[value]}
        else {
            indicators.removeAll{$0 == .auto || $0 == .icon}
            if let i=indicators.firstIndex(of:value) {indicators.remove(at:i)}
            else {
                if indicators.count==3 {indicators.removeFirst()}
                indicators.append(value)
            }
            if indicators.isEmpty {indicators=[.auto]}
        }
        if !testing {defaults.set(indicators.map{$0.rawValue},forKey:"orbit.menu.indicators")}
        controller.redraw()
    }
    init(_ controller:Controller,testing:Bool) {
        self.controller=controller;self.testing=testing
        super.init()
        if !testing {
            if let saved=defaults.array(forKey:"orbit.menu.indicators") as? [Int] {
                let items=saved.compactMap(Indicator.init(rawValue:))
                if (1...3).contains(items.count),Set(items).count==items.count,
                   items.count==1 || (!items.contains(.auto) && !items.contains(.icon)) {indicators=items}
            }
            left=defaults.bool(forKey:"orbit.edgeLeft")
            if let n=defaults.object(forKey:"orbit.edgeHeight") as? NSNumber {
                fraction=min(1,max(0,CGFloat(n.doubleValue)))
            }
            screenID=defaults.object(forKey:"orbit.edgeScreen") as? NSNumber
            if let ox=defaults.object(forKey:"orbit.orbX") as? NSNumber {orbX=min(1,max(0,CGFloat(ox.doubleValue)))}
            if let oy=defaults.object(forKey:"orbit.orbY") as? NSNumber {orbY=min(1,max(0,CGFloat(oy.doubleValue)))}
            orbScreenID=defaults.object(forKey:"orbit.orbScreen") as? NSNumber
        }
    }
    var screen:NSScreen? {
        if mode == .menu,let s=status?.button?.window?.screen {return s}
        if mode == .window,let s=main?.screen {return s}
        if mode == .edge,let screenID,let s=NSScreen.screens.first(where: {self.number($0)==screenID}) {return s}
        if mode == .orb,let orbScreenID,let s=NSScreen.screens.first(where: {self.number($0)==orbScreenID}) {return s}
        return NSScreen.main ?? WindowVisibility.islandScreen
    }
    private func number(_ screen:NSScreen)->NSNumber? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    }
    func configure(_ next:DisplayMode) {
        guard mode != next else {return}
        changing=true
        defer {changing=false}
        if let status {NSStatusBar.system.removeStatusItem(status);self.status=nil}
        if let main {
            main.delegate=nil
            main.orderOut(nil)
            main.contentView=nil
            self.main=nil
            if !testing {NSApp.mainMenu=previousMenu;previousMenu=nil;NSApp.setActivationPolicy(.accessory)}
        }
        resetEdge()
        menuExpanded=false
        mode=next
        menuTitle=nil
        menuIconKey=nil
        refreshApps()
        if mode == .menu && !testing {
            let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
            status=item
            if let button=item.button {
                button.image=OrbitGlyph.image(size:18)
                button.imagePosition = .imageLeading
                button.font=NSFont.monospacedDigitSystemFont(ofSize:12,weight:.medium)
                button.target=self;button.action=#selector(togglePopover)
                button.sendAction(on:[.leftMouseUp,.rightMouseUp])
                button.setAccessibilityLabel("Agent Orbit")
            }
            update()
        }
        if mode == .window {
            let host=OrbitDashboardWindow(contentRect:NSRect(x:0,y:0,width:796,height:354),
                              styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
            host.title="Agent Orbit"
            host.appearance=NSAppearance(named:OrbitTheme.current.isLight ? .aqua:.darkAqua)
            host.titleVisibility = .hidden
            host.titlebarAppearsTransparent=true
            host.isOpaque=false
            host.backgroundColor = .clear
            host.isReleasedWhenClosed=false
            host.isMovableByWindowBackground=false
            host.delegate=self
            host.center()
            main=host
            if !testing {
                previousMenu=NSApp.mainMenu
                NSApp.setActivationPolicy(.regular)
                buildMenu()
            }
        }
    }
    func savePreference(_ next:DisplayMode) {
        if !testing {defaults.set(next.rawValue,forKey:"orbit.displayMode")}
    }
    func buildMenu() {
        guard mode == .window,!testing else {return}
        let bar=NSMenu()
        let top=bar.addItem(withTitle:"Agent Orbit",action:nil,keyEquivalent:"")
        let app=NSMenu(title:"Agent Orbit")
        top.submenu=app
        app.addItem(withTitle:tr("设置…","Settings…"),action:#selector(settings),keyEquivalent:",").target=self
        app.addItem(.separator())
        app.addItem(withTitle:tr("隐藏星轨","Hide Agent Orbit"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:tr("退出星轨","Quit Agent Orbit"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let item=bar.addItem(withTitle:tr("窗口","Window"),action:nil,keyEquivalent:"")
        let menu=NSMenu(title:item.title);item.submenu=menu
        menu.addItem(withTitle:tr("打开工作台","Open Dashboard"),action:#selector(open),keyEquivalent:"1").target=self
        menu.addItem(withTitle:tr("最小化","Minimize"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        menu.addItem(withTitle:tr("关闭","Close"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu=bar
    }
    @objc private func settings(){controller.show(.preferences,activate:true)}
    @objc private func open(){controller.show(.desk,activate:true)}
    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {settings()}
        else if controller.page.expanded {
            menuExpanded=false
            controller.show(.mini)
        } else {
            menuExpanded=false
            controller.show(.desk)
        }
    }
    func windowWillMiniaturize(_ notification:Notification) {
        // Prevent macOS 26 behind-window refraction detach from flashing pure black during Genie capture.
        main?.contentView?.wantsLayer=true
        let backing:NSColor
        switch OrbitTheme.current {
        case .glass:backing=rgb(0x16202E,0.92)
        case .light:backing=rgb(0xF4F6FA)
        case .dark:backing=rgb(0x111214)
        case .warm:backing=rgb(0xF6F5F0)
        }
        main?.contentView?.layer?.backgroundColor=backing.cgColor
        main?.contentView?.layer?.cornerRadius=26
        main?.contentView?.layer?.cornerCurve = .continuous
    }
    func windowDidMiniaturize(_ notification:Notification) {controller.updateVisibility()}
    func windowDidDeminiaturize(_ notification:Notification) {
        main?.contentView?.layer?.backgroundColor=NSColor.clear.cgColor
        controller.updateVisibility()
        main?.contentView?.displayIfNeeded()
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if !changing && sender===main {controller.show(.mini);return false}
        return true
    }
    func display(_ view:IslandView,size:NSSize,activate:Bool=false) {
        guard let main else {return}
        if view.superview !== main.contentView {main.contentView?.addSubview(view)}
        let canResize=testing || activate || (main.isVisible && !main.isMiniaturized && main.isOnActiveSpace)
        if canResize {
            let old=main.frame
            var f=main.frameRect(forContentRect:NSRect(origin:.zero,size:size))
            f.origin=NSPoint(x:(old.midX-f.width/2).rounded(),y:old.maxY-f.height)
            if let screen {f=Self.fit(f,in:screen.visibleFrame)}
            if f != old {main.setFrame(f,display:false)}
            let rect=NSRect(origin:.zero,size:size)
            if view.frame != rect {view.frame=rect}
        }
        guard !testing else {return}
        if activate {
            if main.isMiniaturized {main.deminiaturize(nil)}
            if !main.isVisible || !main.isKeyWindow {
                NSApp.activate(ignoringOtherApps:true)
                main.makeKeyAndOrderFront(nil)
            }
        }
    }
    func dismissWindow(_ view:IslandView) {
        guard let main else {return}
        if main.isVisible || main.isMiniaturized {main.orderOut(nil)}
        if view.superview === main.contentView {view.releaseSurface();view.removeFromSuperview()}
    }
    // Do not mix lifetime consumption into an allowance or cash readout.
    func metric(_ card:ServiceCard)->(String,String) {
        let row=fiveHour(card) ?? weekly(card) ?? otherLimit(card)
        let balance=controller.balance(card)
        if let row {
            let period=fiveHour(card) != nil ? tr("5 小时","5h"):weekly(card) != nil ? tr("每周","Week"):otherPeriod(card)
            let detail=period+(balance==nil ? row.reset.map{" · "+shortRemaining($0)} ?? "":"")
            return (IslandView.edgePercent(row.left),detail+(balance.map{" · "+$0} ?? ""))
        }
        if let balance {return (balance,tr("可用余额","Balance"))}
        return ("—",tr("暂无数据","No data"))
    }
    func otherPeriod(_ card:ServiceCard)->String {
        if case .provider(let id)=card {return controller.providers.readings[id]?.quotaWindows.first?.label ?? ""}
        if case .native(let a)=card {return controller.overviewQuota(a)?.limits(a).first?.label ?? ""}
        return ""
    }
    func otherLimit(_ card:ServiceCard)->(left:Double,reset:Date?)? {
        switch card {
        case .provider(let id):return controller.providers.readings[id]?.quotaWindows.first.map{($0.left,$0.reset)}
        case .native(let a):return controller.overviewQuota(a)?.limits(a).first.map{(Double($0.left),$0.reset)}
        }
    }
    var activeMenuService:ServiceCard? {
        let c=controller
        if let prompt=c.pendingInteractive,let card=prompt.card {return card}
        if let req=c.pendingRequest {return .native(req.agent)}
        if let turn=c.pendingTurn {return .provider(turn.provider)}
        if let front {return front}
        if let job=c.jobs.first {return .native(job.agent)}
        if let task=c.journal.active.first {return .provider(task.provider)}
        for card in c.services.cards where c.liveText(card) != nil {return card}
        if let exposed=c.visibleAgent {return .native(exposed)}
        if let pinned=c.providers.pinned,c.services.cards.contains(.provider(pinned)) {return .provider(pinned)}
        return nil
    }
    func menuIcon(for card:ServiceCard?)->NSImage {
        OrbitGlyph.menuImage(for:card,size:18)
    }
    func update() {
        guard let button=status?.button else {return}
        let c=controller
        let active=activeMenuService
        let menuOpen=c.page.expanded
        let iconKey=menuOpen ? "__open__":(active?.key ?? "__orbit__")
        if iconKey != menuIconKey {
            button.image=menuOpen ? OrbitGlyph.menuCollapseImage(size:18):menuIcon(for:active)
            menuIconKey=iconKey
        }
        var title="",hint=active?.name ?? "Agent Orbit"
        if c.pendingRequest != nil || c.pendingInteractive != nil || c.pendingTurn != nil {
            title=" !";hint+=tr(" · 等待处理"," · Needs attention")
        } else {
            var values=[String]()
            for indicator in indicators {
                var value:String?
                if indicator == .auto {value=active.flatMap{c.liveText($0)} ?? c.liveText()}
                if indicator == .speed,let live=active.flatMap({c.liveText($0)}) ?? c.liveText(),live.hasSuffix("tok/s") {value=live}
                if indicator == .burn {value=active.flatMap{c.burnText($0)} ?? c.burnText()}
                if indicator == .tasks || (indicator == .auto && value==nil && c.runningCount>0) {
                    value=String(c.runningCount);hint+=tr(" · 进行中"," · Running")
                }
                if value==nil && [.auto,.quota,.reset].contains(indicator) {
                    if let active,let row=fiveHour(active) ?? weekly(active) ?? otherLimit(active),
                       indicator != .reset || row.reset != nil {
                        value=indicator == .reset ? row.reset.map(shortRemaining):IslandView.edgePercent(row.left)
                        hint=active.name+" · "+metric(active).1
                    } else if let active,indicator != .reset,let balance=c.balance(active) {
                        value=balance;hint=active.name+" · "+tr("可用余额","Balance")
                    } else {
                        var low=Double.infinity
                        for card in c.services.cards {
                            guard let row=fiveHour(card) ?? weekly(card) ?? otherLimit(card),
                                  row.left<low,indicator != .reset || row.reset != nil else {continue}
                            low=row.left
                            value=indicator == .reset ? row.reset.map(shortRemaining):IslandView.edgePercent(low)
                            hint=card.name+" · "+metric(card).1
                        }
                        if value==nil && indicator != .reset {value=c.services.cards.lazy.compactMap{c.balance($0)}.first}
                    }
                }
                if let value {values.append(value)}
            }
            if !values.isEmpty {title=" "+values.joined(separator:" · ");hint+=title}
        }
        if button.image==nil && title.isEmpty {title="Orbit"}
        if title != menuTitle {button.title=title;menuTitle=title}
        if button.toolTip != hint {button.toolTip=hint}
    }
    static func fit(_ frame:NSRect,in bounds:NSRect)->NSRect {
        var f=frame
        f.origin.x=max(bounds.minX,min(bounds.maxX-frame.width,frame.minX))
        f.origin.y=max(bounds.minY,min(bounds.maxY-frame.height,frame.minY))
        return f
    }
    func refreshApps(excluding terminated:pid_t?=nil) {
        guard !testing else {return}
        let workspace=NSWorkspace.shared,current=workspace.frontmostApplication
        var clients=Set<ServiceCard>()
        var currentCard:ServiceCard?
        for app in workspace.runningApplications where app.activationPolicy == .regular &&
            !app.isTerminated && app.processIdentifier != terminated {
            let name=app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent
            if let card=ServiceInventory.match(app.bundleIdentifier,name) {
                clients.insert(card)
                if card == .native(.gemini) && controller.hasHostedAntigravity {
                    clients.insert(.native(.antigravity))
                }
                if app==current {
                    currentCard = card == .native(.gemini) ? .native(controller.activeGeminiAgent):card
                }
            }
        }
        if claudeCLIActive {clients.insert(.native(.claude))}
        running=clients
        front=currentCard
        if let currentCard {recentFront=currentCard}
        if let recentFront,!running.contains(recentFront) {self.recentFront=nil}
    }
    func syncClaudeSessions(active:Bool) {
        guard claudeCLIActive != active else {return}
        claudeCLIActive=active
        if active {running.insert(.native(.claude))}
        else if !testing {refreshApps()}
    }
    func syncGeminiHost(active:Agent,hasAntigravity:Bool,rawFront:Agent?=nil,standaloneAntigravity:Bool?=nil) {
        guard running.contains(.native(.gemini)) else {return}
        if hasAntigravity && (!testing || controller.geminiInAntigravity != nil) {
            running.insert(.native(.antigravity))
        }
        // Standalone Antigravity.app must never be hijacked back to Gemini when Gemini.app also runs.
        if rawFront == .antigravity {return}
        let standaloneAG=standaloneAntigravity ?? (!testing && !Agent.antigravity.runningApps().filter({
            !$0.isTerminated && $0.activationPolicy == .regular
        }).isEmpty)
        let target=ServiceCard.native(active)
        if rawFront == .gemini {
            front=target
            recentFront=target
        } else if !standaloneAG {
            if front == .native(.gemini) || front == .native(.antigravity) {
                front=target
                recentFront=target
            } else if recentFront == .native(.gemini) || recentFront == .native(.antigravity) {
                recentFront=target
            }
        }
    }
    func activated(_ card:ServiceCard) {
        front=card
        recentFront=card
        running.insert(card)
    }
    func deactivated() {
        front=nil
    }
    #if VERIFY
    func previewApps(_ apps:[ServiceCard],activeFront:ServiceCard?=nil) {
        running=Set(apps)
        recentFront=apps.first
        front=activeFront ?? apps.first
    }
    #endif
    var edgeCards:[ServiceCard] {
        var list=[ServiceCard]()
        func add(_ card:ServiceCard?) {
            guard let card,!list.contains(card) else {return}
            if case .provider(let id)=card,controller.providers.hidden.contains(id) {return}
            list.append(card)
        }
        let c=controller
        add(c.pendingInteractive?.card)
        add(c.pendingRequest.map{.native($0.agent)})
        add(c.pendingTurn.map{.provider($0.provider)})
        let active=c.jobs.map{ServiceCard.native($0.agent)}+c.journal.active.map{.provider($0.provider)}
        let primary=front ?? recentFront
        if let primary,active.contains(primary) {add(primary)}
        active.forEach{add($0)}
        add(primary)
        for item in c.services.cards where running.contains(item) {add(item)}
        for item in running.sorted(by:{$0.key<$1.key}) {add(item)}
        return list
    }
    func fiveHour(_ card:ServiceCard)->(left:Double,reset:Date?)? {limit(card,300)}
    func weekly(_ card:ServiceCard)->(left:Double,reset:Date?)? {limit(card,10080)}
    private func limit(_ card:ServiceCard,_ minutes:Int)->(left:Double,reset:Date?)? {
        switch card {
        case .native(let a):
            guard let q=controller.overviewQuota(a)?.limits(a).first(where:{$0.minutes==minutes}) else {return nil}
            return (Double(q.left),q.reset)
        case .provider(let id):
            guard let q=controller.providers.readings[id]?.quotaWindows.first(where:{$0.minutes==minutes}) else {return nil}
            return (q.left,q.reset)
        }
    }
    func pinRail() {expanded=true;hovering=false;selected=nil}
    func toggleList() {
        if mode == .edge && controller.page.dashboard {controller.show(.mini);return}
        guard mode == .edge,controller.page == .mini else {return}
        if expanded {resetEdge()}
        else {
            hovering=false;expanded=true
            controller.refreshMemory()
            controller.readEdgeUsage()
            controller.configureTimers()
            if !testing {
                edgeMonitor=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]){[weak self] _ in
                    guard let self,self.expanded else {return}
                    self.resetEdge();self.controller.layout()
                }
            }
        }
        controller.layout()
    }
    var selection:ServiceCard? {
        guard expanded,let selected else {return nil}
        guard edgeCards.contains(selected) else {self.selected=nil;return nil}
        return selected
    }
    func selectEdge(_ item:ServiceCard?) {
        cancelPreview()
        dismissDetailTimer?.invalidate();dismissDetailTimer=nil
        guard expanded,selected != item,item.map(edgeCards.contains) != false else {return}
        selected=item;controller.layout()
    }
    func cancelPreview() {preview?.invalidate();preview=nil;pending=nil}
    func cancelEdgeDismiss() {
        dismissDetailTimer?.invalidate();dismissDetailTimer=nil
        collapseEdgeTimer?.invalidate();collapseEdgeTimer=nil
    }
    func scheduleDetailDismiss(delay:TimeInterval=0.16) {
        guard controller.page == .mini,expanded,selected != nil,dismissDetailTimer==nil else {return}
        dismissDetailTimer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false){[weak self] _ in
            guard let self else {return}
            self.dismissDetailTimer=nil
            self.selectEdge(nil)
        }
    }
    func scheduleEdgeCollapse(delay:TimeInterval=0.26) {
        guard mode == .edge,controller.page == .mini,expanded,anchor==nil else {return}
        collapseEdgeTimer?.invalidate()
        collapseEdgeTimer=Timer.scheduledTimer(withTimeInterval:delay,repeats:false){[weak self] _ in
            guard let self else {return}
            self.collapseEdgeTimer=nil
            guard self.mode == .edge,self.controller.page == .mini,self.expanded,self.anchor==nil else {return}
            if !self.testing && self.controller.pointerInEdgeSurface {return}
            self.resetEdge()
            self.controller.layout()
        }
    }
    func previewEdge(_ item:ServiceCard?) {
        guard controller.page == .mini,expanded else {return}
        if let item {
            cancelEdgeDismiss()
            guard pending != item else {return}
            cancelPreview()
            guard item != selected else {return}
            pending=item
            preview=Timer.scheduledTimer(withTimeInterval:0.10,repeats:false){[weak self] _ in self?.selectEdge(item)}
        } else {
            cancelPreview()
            scheduleDetailDismiss()
        }
    }
    func pointerEnteredEdge(railOnly:Bool) {
        guard !railOnly else {return}
        cancelEdgeDismiss()
        if !expanded {hover(true)}
    }
    func pointerMovedInEdge(_ point:NSPoint,in view:IslandView) {
        guard view.edgeMini,expanded,!view.companionRail else {return}
        if let cell=view.edgeCells.first(where:{$0.0.contains(point)}) {
            previewEdge(cell.1)
            return
        }
        cancelPreview()
        if selection != nil && (view.edgeDetailRect.contains(point) || view.edgeBridgeRect.contains(point)) {
            cancelEdgeDismiss()
            return
        }
        if dock.rail.contains(point) || dock.button.contains(point) {
            collapseEdgeTimer?.invalidate();collapseEdgeTimer=nil
            scheduleDetailDismiss(delay:0.16)
            return
        }
        scheduleDetailDismiss(delay:0.16)
        scheduleEdgeCollapse(delay:0.34)
    }
    func pointerExitedEdge(railOnly:Bool) {
        guard !railOnly else {return}
        cancelPreview()
        if expanded {
            scheduleDetailDismiss(delay:0.14)
            scheduleEdgeCollapse(delay:0.26)
        } else {
            hover(false)
        }
    }
    var dock:EdgeLayout {dock(count:edgeCards.count)}
    func dock(count:Int)->EdgeLayout {
        EdgeLayout(count:count,available:(screen?.visibleFrame.height ?? 800)-12,
                   fraction:fraction,left:left,detail:selection != nil)
    }
    var menuHeight:CGFloat {
        if menuCompact {return 176+menuPullExtra}
        let rows=min(5,max(1,controller.services.cards.count))
        let ideal:CGFloat=controller.page == .desk ? min(544,276+CGFloat(rows)*58):544
        return min(ideal,(screen?.visibleFrame.height ?? 600)-14)
    }
    var edgeWorking:Bool {
        controller.runningCount>0 || controller.pendingRequest != nil || controller.pendingInteractive != nil || controller.pendingTurn != nil ||
        edgeCards.contains(where:{controller.liveText($0) != nil})
    }
    var edgeActive:Bool {
        edgeWorking || !running.isEmpty || controller.visibleAgent != nil
    }
    var edgeRetracted:Bool {mode == .edge && controller.page == .mini && !expanded && !hovering && !edgeActive}
    var edgePeek:Bool {mode == .edge && controller.page == .mini && !expanded && hovering && !edgeActive}
    var edgeSize:NSSize {
        if expanded {return dock.size}
        if !edgeActive {
            return hovering ? NSSize(width:120,height:156):NSSize(width:22,height:104)
        }
        let active=edgeCards.first.flatMap{controller.liveText($0)} != nil
        return NSSize(width:hovering ? 80:active ? 72:64,height:(hovering ? 146:132)+(active ? 30:0))
    }
    var orbWorking:Bool {
        controller.runningCount>0 || controller.pendingRequest != nil || controller.pendingInteractive != nil ||
        controller.pendingTurn != nil || edgeCards.contains(where:{
            switch $0 {
            case .native(let a):return controller.output.rate(a) != nil
            case .provider(let id):return controller.output.rate(provider:id) != nil
            }
        })
    }
    var orbDesktopVisible:Bool {
        if controller.visibleAgent != nil {return true}
        if case .provider = front {return testing || WindowVisibility.hasVisibleFrontWindow()}
        return false
    }
    var orbActive:Bool {orbWorking || orbDesktopVisible}
    var orbRingVisible:Bool {
        guard mode == .orb else {return false}
        if controller.page.expanded {return true}
        return controller.page == .mini && (orbHovering || orbActive || orbSelected != nil)
    }
    var orbDetailLeft:Bool {orbX>=0.5}
    var orbSelection:ServiceCard? {
        guard mode == .orb,controller.page == .mini,orbRingVisible,let orbSelected,edgeCards.contains(orbSelected) else {return nil}
        return orbSelected
    }
    var orbActiveCard:ServiceCard? {
        if let orbSelection {return orbSelection}
        if let exposed=controller.visibleAgent {
            let card=ServiceCard.native(exposed)
            if front == nil || front == card {return card}
        }
        if let front,orbDesktopVisible {return front}
        return edgeCards.first ?? activeMenuService ?? controller.services.cards.first
    }
    var orbSize:NSSize {
        if !orbRingVisible {return NSSize(width:74,height:74)}
        if orbSelection != nil {return NSSize(width:482,height:256)}
        return NSSize(width:186,height:174)
    }
    // Core orb center inside orbSize (in flipped IslandView coordinates).
    func orbCoreCenter(in size:NSSize)->NSPoint {
        if !orbRingVisible {return NSPoint(x:size.width/2,y:size.height/2)}
        if orbSelection != nil {
            let cx:CGFloat=orbDetailLeft ? size.width-94:92
            return NSPoint(x:cx,y:118)
        }
        return NSPoint(x:92,y:87)
    }
    func orbScreenCenter(on screen:NSScreen)->NSPoint {
        let v=screen.visibleFrame.insetBy(dx:44,dy:44)
        return NSPoint(x:v.minX+v.width*orbX,y:v.minY+v.height*orbY)
    }
    func hoverOrb(_ on:Bool) {
        guard mode == .orb,controller.page == .mini,anchor==nil else {return}
        orbDismissTimer?.invalidate();orbDismissTimer=nil
        if on {
            guard !orbHovering else {return}
            orbHovering=true
            controller.refreshMemory()
            controller.readEdgeUsage()
            controller.configureTimers()
            controller.layout()
        } else {
            orbPreviewTimer?.invalidate();orbPreviewTimer=nil;orbPending=nil
            orbDismissTimer=Timer.scheduledTimer(withTimeInterval:0.22,repeats:false){[weak self] _ in
                guard let self else {return}
                self.orbDismissTimer=nil
                if !self.testing && self.controller.pointerInOrbSurface {return}
                self.orbHovering=false
                self.orbSelected=nil
                self.controller.configureTimers()
                self.controller.layout()
            }
        }
    }
    func previewOrb(_ item:ServiceCard?) {
        guard mode == .orb,controller.page == .mini,orbRingVisible else {return}
        orbDismissTimer?.invalidate();orbDismissTimer=nil
        if let item {
            guard orbPending != item else {return}
            orbPreviewTimer?.invalidate();orbPreviewTimer=nil
            guard item != orbSelected else {return}
            orbPending=item
            orbPreviewTimer=Timer.scheduledTimer(withTimeInterval:0.09,repeats:false){[weak self] _ in
                self?.selectOrb(item)
            }
        } else {
            orbPreviewTimer?.invalidate();orbPreviewTimer=nil;orbPending=nil
            guard orbSelected != nil else {return}
            orbDismissTimer=Timer.scheduledTimer(withTimeInterval:0.18,repeats:false){[weak self] _ in
                guard let self else {return}
                self.orbDismissTimer=nil
                self.selectOrb(nil)
            }
        }
    }
    func selectOrb(_ item:ServiceCard?) {
        orbPreviewTimer?.invalidate();orbPreviewTimer=nil;orbPending=nil
        orbDismissTimer?.invalidate();orbDismissTimer=nil
        guard mode == .orb,orbSelected != item else {return}
        if let item,!edgeCards.contains(item) {return}
        orbSelected=item
        if item != nil {controller.readEdgeUsage()}
        controller.layout()
    }
    func beginOrbDrag() {
        anchor=NSEvent.mouseLocation
        orbDragOrigin=screen.map(orbScreenCenter)
        moved=false
    }
    func dragOrb() {
        guard let anchor,let origin=orbDragOrigin else {return}
        let p=NSEvent.mouseLocation
        let dx=p.x-anchor.x,dy=p.y-anchor.y
        guard moved || hypot(dx,dy)>4,
              let s=NSScreen.screens.first(where:{$0.frame.contains(p)}) ?? screen else {return}
        moved=true
        orbSelected=nil
        let v=s.visibleFrame.insetBy(dx:44,dy:44)
        let cx=min(v.maxX,max(v.minX,origin.x+dx))
        let cy=min(v.maxY,max(v.minY,origin.y+dy))
        orbX=(cx-v.minX)/max(1,v.width)
        orbY=(cy-v.minY)/max(1,v.height)
        orbScreenID=number(s)
        controller.layout()
    }
    func endOrbDrag() {
        guard anchor != nil else {return}
        anchor=nil;orbDragOrigin=nil
        if moved {
            if !testing {
                defaults.set(Double(orbX),forKey:"orbit.orbX")
                defaults.set(Double(orbY),forKey:"orbit.orbY")
                defaults.set(orbScreenID,forKey:"orbit.orbScreen")
            }
        } else {
            controller.show(controller.page.expanded ? .mini:.desk)
        }
        moved=false
    }
    func frame(for page:Page,size:NSSize,screen:NSScreen)->NSRect {
        let v=screen.visibleFrame.insetBy(dx:6,dy:6)
        var x=v.maxX-size.width,y=v.maxY-size.height
        if mode == .edge {
            if page == .mini {x=left ? screen.visibleFrame.minX:screen.visibleFrame.maxX-size.width}
            else if expanded {x=left ? screen.visibleFrame.minX+88:screen.visibleFrame.maxX-size.width-88}
            else if left {x=v.minX}
            y=v.minY+max(0,v.height-size.height)*fraction
        } else if mode == .orb {
            let center=orbScreenCenter(on:screen)
            if page == .mini {
                let local=orbCoreCenter(in:size)
                // Anchor window so the center Black Hole sphere stays locked in screen space.
                x=center.x-local.x
                y=center.y-(size.height-local.y)
            } else {
                // Keep the persistent Floating Orb completely unobstructed beside its Command Deck.
                let orbRect=frame(for:.mini,size:orbSize,screen:screen)
                let leftX=orbRect.minX-size.width-14
                let rightX=orbRect.maxX+14
                if orbDetailLeft {
                    x = leftX>=v.minX ? leftX : (rightX+size.width<=v.maxX ? rightX : leftX)
                } else {
                    x = rightX+size.width<=v.maxX ? rightX : (leftX>=v.minX ? leftX : rightX)
                }
                y=center.y-size.height/2
            }
        } else if mode == .menu,let frame=status?.button?.window?.frame {
            x=frame.midX-size.width/2
        }
        return Self.fit(NSRect(x:x.rounded(),y:y.rounded(),width:size.width,height:size.height),
                        in:mode == .edge && page == .mini ? screen.visibleFrame:v)
    }
    func hover(_ on:Bool) {
        guard mode == .edge,controller.page == .mini,!expanded,anchor==nil,hovering != on else {return}
        hovering=on;controller.layout()
    }
    func beginDrag() {anchor=NSEvent.mouseLocation;moved=false}
    func drag() {
        guard let anchor else {return}
        let p=NSEvent.mouseLocation
        guard moved || hypot(anchor.x-p.x,anchor.y-p.y)>4,
              let s=NSScreen.screens.first(where:{$0.frame.contains(p)}) else {return}
        moved=true;hovering=false;left=p.x<s.frame.midX;screenID=number(s)
        let v=s.visibleFrame.insetBy(dx:6,dy:6)
        fraction=min(1,max(0,(p.y-v.minY-edgeSize.height/2)/max(1,v.height-edgeSize.height)))
        controller.layout()
    }
    func endDrag() {
        guard anchor != nil else {return}
        anchor=nil
        if moved {
            if !testing {
                defaults.set(left,forKey:"orbit.edgeLeft")
                defaults.set(Double(fraction),forKey:"orbit.edgeHeight")
                defaults.set(screenID,forKey:"orbit.edgeScreen")
            }
        } else {toggleList()}
        moved=false
    }
    func resetEdge(){
        if let edgeMonitor {NSEvent.removeMonitor(edgeMonitor);self.edgeMonitor=nil}
        cancelPreview();cancelEdgeDismiss();selected=nil
        orbPreviewTimer?.invalidate();orbPreviewTimer=nil
        orbDismissTimer?.invalidate();orbDismissTimer=nil
        orbPending=nil;orbSelected=nil;orbHovering=false;orbDragOrigin=nil
        anchor=nil;hovering=false;moved=false;expanded=false
    }
}

extension IslandView {
    func orbitShortcut(_ box:NSRect,darkSurface:Bool=false) {
        orbitMark(box,darkSurface:darkSurface)
        if controller.presentation.mode != .window {
            tap(box.insetBy(dx:-4,dy:-4)){[unowned self] in controller.openWorkspace()}
        }
    }
    func orbitMark(_ box:NSRect,darkSurface:Bool=false) {
        let im=OrbitGlyph.image(size:box.width,color:(!darkSurface && isLightTheme) ? rgb(0x0F172A):.white)
        im.draw(in:box,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    static func edgePercent(_ left:Double)->String {
        if 0<left && left<1 {return "<1%"}
        if 99<left && left<100 {return ">99%"}
        return String(format:"%.0f%%",left)
    }
}
