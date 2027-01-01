import AppKit

enum DisplayMode:String,CaseIterable {
    case notch,edge,menu,window
    var title:String {
        switch self {
        case .notch:return tr("刘海","Notch")
        case .edge:return tr("边缘停靠","Edge Dock")
        case .menu:return tr("菜单栏","Menu Bar")
        case .window:return tr("独立窗口","Window")
        }
    }
    var symbol:String {
        switch self {
        case .notch:return "macbook"
        case .edge:return "sidebar.right"
        case .menu:return "menubar.rectangle"
        case .window:return "macwindow"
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
    private(set) var hovering=false
    private(set) var expanded=false
    private var selected:ServiceCard?
    private var pending:ServiceCard?
    private var preview:Timer?
    private(set) var running=Set<ServiceCard>()
    private var front:ServiceCard?
    private var edgeMonitor:Any?
    private var previousMenu:NSMenu?
    private var anchor:NSPoint?
    private var moved=false
    private var changing=false
    private var menuTitle:String?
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
        }
    }
    var screen:NSScreen? {
        if mode == .menu,let s=status?.button?.window?.screen {return s}
        if mode == .window,let s=main?.screen {return s}
        if mode == .edge,let screenID,let s=NSScreen.screens.first(where: {self.number($0)==screenID}) {return s}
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
        mode=next
        menuTitle=nil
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
            let host=NSWindow(contentRect:NSRect(x:0,y:0,width:796,height:354),
                              styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
            host.title="Agent Orbit"
            host.appearance=NSAppearance(named:.darkAqua)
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
    @objc private func settings(){controller.show(.preferences)}
    @objc private func open(){controller.show(.desk)}
    @objc private func togglePopover() {
        if NSApp.currentEvent?.type == .rightMouseUp {settings()}
        else {controller.show(controller.page.expanded ? .mini:.desk)}
    }
    func windowDidMiniaturize(_ notification:Notification) {controller.updateVisibility()}
    func windowDidDeminiaturize(_ notification:Notification) {controller.updateVisibility()}
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if !changing && sender===main {controller.show(.mini);return false}
        return true
    }
    func display(_ view:IslandView,size:NSSize) {
        guard let main else {return}
        if view.superview !== main.contentView {main.contentView?.addSubview(view)}
        let old=main.frame
        var f=main.frameRect(forContentRect:NSRect(origin:.zero,size:size))
        f.origin=NSPoint(x:(old.midX-f.width/2).rounded(),y:old.maxY-f.height)
        if let screen {f=Self.fit(f,in:screen.visibleFrame)}
        if f != old {main.setFrame(f,display:false)}
        let rect=NSRect(origin:.zero,size:size)
        if view.frame != rect {view.frame=rect}
        guard !testing else {return}
        if main.isMiniaturized {main.deminiaturize(nil)}
        if !main.isVisible || !main.isKeyWindow {
            NSApp.activate(ignoringOtherApps:true)
            main.makeKeyAndOrderFront(nil)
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
    func update() {
        guard let button=status?.button else {return}
        let c=controller
        var title="",hint="Agent Orbit"
        if c.pendingRequest != nil || c.pendingTurn != nil {
            title=" !";hint+=tr(" · 等待处理"," · Needs attention")
        } else {
            var values=[String]()
            for indicator in indicators {
                var value:String?
                if indicator == .auto {value=c.liveText()}
                if indicator == .speed,let live=c.liveText(),live.hasSuffix("tok/s") {value=live}
                if indicator == .burn {value=c.burnText()}
                if indicator == .tasks || (indicator == .auto && value==nil && c.runningCount>0) {
                    value=String(c.runningCount);hint+=tr(" · 进行中"," · Running")
                }
                if value==nil && [.auto,.quota,.reset].contains(indicator) {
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
        for app in workspace.runningApplications where app.activationPolicy == .regular &&
            !app.isTerminated && app.processIdentifier != terminated {
            if let card=ServiceInventory.match(app.bundleIdentifier,app.localizedName) {
                clients.insert(card)
                if app==current {front=card}
            }
        }
        running=clients
        if let front,!running.contains(front) {self.front=nil}
    }
    func activated(_ card:ServiceCard) {
        front=card
        running.insert(card)
    }
    #if VERIFY
    func previewApps(_ apps:[ServiceCard]) {running=Set(apps);front=apps.first}
    #endif
    var edgeCards:[ServiceCard] {
        var list=[ServiceCard]()
        func add(_ card:ServiceCard?) {
            guard let card,!list.contains(card) else {return}
            if case .provider(let id)=card,controller.providers.hidden.contains(id) {return}
            list.append(card)
        }
        let c=controller
        add(c.pendingRequest.map{.native($0.agent)})
        add(c.pendingTurn.map{.provider($0.provider)})
        let active=c.jobs.map{ServiceCard.native($0.agent)}+c.journal.active.map{.provider($0.provider)}
        if let front,active.contains(front) {add(front)}
        active.forEach{add($0)}
        add(front)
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
            controller.readEdgeUsage()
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
        guard expanded,selected != item,item.map(edgeCards.contains) != false else {return}
        selected=item;controller.layout()
    }
    func cancelPreview() {preview?.invalidate();preview=nil;pending=nil}
    func previewEdge(_ item:ServiceCard?) {
        guard controller.page == .mini,expanded,pending != item else {return}
        cancelPreview()
        guard let item,item != selected else {return}
        pending=item
        preview=Timer.scheduledTimer(withTimeInterval:0.14,repeats:false){[weak self] _ in self?.selectEdge(item)}
    }
    var dock:EdgeLayout {
        EdgeLayout(count:edgeCards.count,available:(screen?.visibleFrame.height ?? 800)-12,
                   fraction:fraction,left:left,detail:selection != nil)
    }
    var menuHeight:CGFloat {
        let rows=min(5,max(1,controller.services.cards.count))
        let ideal:CGFloat=controller.page == .desk ? min(536,273+CGFloat(rows)*58):536
        return min(ideal,(screen?.visibleFrame.height ?? 600)-14)
    }
    var edgeSize:NSSize {
        if expanded {return dock.size}
        let active=edgeCards.first.flatMap{controller.liveText($0)} != nil
        return NSSize(width:hovering ? 78:active ? 69:58,height:(hovering ? 124:108)+(active ? 18:0))
    }
    func frame(for page:Page,size:NSSize,screen:NSScreen)->NSRect {
        let v=screen.visibleFrame.insetBy(dx:6,dy:6)
        var x=v.maxX-size.width,y=v.maxY-size.height
        if mode == .edge {
            if page == .mini {x=left ? screen.visibleFrame.minX:screen.visibleFrame.maxX-size.width}
            else if expanded {x=left ? screen.visibleFrame.minX+86:screen.visibleFrame.maxX-size.width-86}
            else if left {x=v.minX}
            y=v.minY+max(0,v.height-size.height)*fraction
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
        cancelPreview();selected=nil
        anchor=nil;hovering=false;moved=false;expanded=false
    }
}

extension IslandView {
    func orbitShortcut(_ box:NSRect) {
        orbitMark(box)
        if controller.presentation.mode != .window {
            tap(box.insetBy(dx:-4,dy:-4)){[unowned self] in controller.openWorkspace()}
        }
    }
    func orbitMark(_ box:NSRect) {
        let im=OrbitGlyph.image(size:box.width)
        im.draw(in:box,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    static func edgePercent(_ left:Double)->String {
        if 0<left && left<1 {return "<1%"}
        if 99<left && left<100 {return ">99%"}
        return String(format:"%.0f%%",left)
    }
}
