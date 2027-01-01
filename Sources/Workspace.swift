import AppKit

// The status item opens a vertical summary. The edge dock has a single-service
// inspector. The regular app keeps navigation and service selection on the left.
extension IslandView {
    var menuWorkspace:Bool {controller.presentation.mode == .menu}
    var workBody:NSRect {wide ? r(202,77,w-228,h-103):r(19,61,w-38,h-127)}
    var speedRect:NSRect {wide ? r(w-242,19,214,36):r(w-232,8,121,37)}
    private var nav:[(Page,String,String)] {
        [(.desk,"square.grid.2x2",tr("概览","Overview")),(.tasks,"text.bubble",tr("任务","Tasks")),(.tokens,"chart.xyaxis.line","Token")]
    }
    private var chartChoice:ServiceCard? {
        controller.providers.chartFilter.map(ServiceCard.provider) ?? controller.filter.map(ServiceCard.native)
    }
    var inspected:ServiceCard? {
        if let item=deskChoice,controller.services.cards.contains(item) {return item}
        return controller.services.cards.first
    }
    private var menuCapacity:Int {max(1,Int((workBody.height-139)/52))}
    private var rowCapacity:Int {wide ? max(1,Int((h-377)/34)):menuCapacity}
    private var pickerCapacity:Int {max(1,Int((workBody.width-57)/37))}
    func resetWorkspaceScroll() {listOffset=0;pickerOffset=0;wheelTravel=0}
    func workspaceScroll(_ event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil)
        let list=wide || (menuWorkspace && page == .desk)
        if wide && p.x>174 {return}
        if !wide && page == .tasks {return}
        let delta=abs(event.scrollingDeltaY)>abs(event.scrollingDeltaX) ? event.scrollingDeltaY:event.scrollingDeltaX
        if event.timestamp-wheelTime>0.3 {wheelTravel=0}
        wheelTime=event.timestamp
        guard event.momentumPhase.isEmpty,delta != 0 else {return}
        wheelTravel-=delta
        if event.hasPreciseScrollingDeltas && abs(wheelTravel)<27 {return}
        stepList(list,by:wheelTravel>0 ? 1:-1)
        wheelTravel=0
    }
    private func stepList(_ list:Bool,by d:Int) {
        let maxOffset=max(0,controller.services.cards.count+(list || page != .tokens ? 0:1)-(list ? rowCapacity:pickerCapacity))
        let old=list ? listOffset:pickerOffset,next=max(0,min(maxOffset,old+d))
        guard old != next else {return}
        if list {listOffset=next} else {pickerOffset=next}
        needsDisplay=true
    }
    func choose(_ item:ServiceCard?,span:TokenSpan?=nil) {
        if !wide && !menuWorkspace,let item {deskChoice=item}
        if let span {controller.selectSpan(span)}
        switch item {
        case .native(let a):controller.selectAgent(a)
        case .provider(let id):controller.selectProvider(id,period:span)
        case nil:controller.selectAgent(nil)
        }
        if page != .tokens {controller.show(.tokens)}
        revealChoice()
    }
    func revealChoice() {
        let card=page == .tokens ? chartChoice:inspected
        guard let card,let i=controller.services.cards.firstIndex(of:card) else {pickerOffset=0;return}
        let index=i+(page == .tokens ? 1:0)
        if index<pickerOffset || index>=pickerOffset+pickerCapacity {pickerOffset=max(0,index-pickerCapacity+1)}
        if i<listOffset || i>=listOffset+rowCapacity {listOffset=max(0,i-rowCapacity+1)}
    }
    func speedBadge() {
        let box=speedRect
        let source=page == .tokens ? chartChoice:page == .desk && !wide && !menuWorkspace ? inspected:nil
        guard let live=controller.liveText(source) else {return}
        let cap=live.hasSuffix("min") ? tr("消耗 · 60s","Used · 60s"):tr("输出 · 10s","Output · 10s")
        if wide {
            fill(box,wash,16)
            label(cap,r(box.minX+6,box.minY,77,box.height),10.5,.medium,sub,.center)
            rateLabel(live,r(box.maxX-125,box.minY,112,box.height),12,.right)
        } else {
            label(cap,r(box.minX,box.minY+1,box.width,15),9.5,.medium,muted,.center)
            rateLabel(live,r(box.minX,box.minY+14,box.width,21),12)
        }
    }
    func drawWorkspace() {
        if wide {sidebar()} else {compactNavigation()}
        switch page {
        case .desk:
            if wide && rankingOpen {rankingHome()}
            else if wide {studioHome()}
            else if menuWorkspace {menuHome()}
            else {edgeInspector()}
        case .tasks:workspaceTasks()
        case .tokens:workspaceTokens()
        default:break
        }
    }
    private func toolbarButton(_ name:String,_ box:NSRect,_ action:@escaping ()->Void) {
        symbol(name,box,sub,14,.semibold)
        tap(box,action)
    }
    func connectionsHeader() {
        let x:CGFloat=controller.presentation.mode == .window ? 98:24
        let box=r(x,7,118,32)
        symbol("chevron.left",r(x,7,17,32),sub,11)
        label(tr("返回概览","Overview"),r(x+22,7,96,32),13,.semibold)
        tap(box){[unowned self] in controller.show(.desk)}
        orbitShortcut(r(w/2-12,10,24,24))
        toolbarButton("gearshape",r(w-92,6,36,32)){[unowned self] in controller.show(.preferences)}
        toolbarButton("xmark",r(w-54,6,36,32)){[unowned self] in controller.show(.mini)}
        fill(r(25,top,w-50,0.7),rule)
    }
    private func compactNavigation() {
        orbitShortcut(r(19,14,25,25))
        let title=page == .tasks ? tr("任务","Tasks"):page == .tokens ? "Token":tr("服务","Agents")
        label(menuWorkspace ? "Orbit":title,r(50,9,speedRect.minX-50,34),15,.semibold)
        toolbarButton("plus",addBox){[unowned self] in controller.providerSettings()}
        toolbarButton("gearshape",r(w-80,11,32,30)){[unowned self] in controller.show(.preferences)}
        toolbarButton("xmark",r(w-47,11,30,30)){[unowned self] in controller.show(.mini)}
        fill(r(18,52,w-36,0.7),rule)
        let bar=r(15,h-56,w-30,42),sw=(bar.width-8)/3
        fill(bar,rgb(0x040B12,0.18),21,rule)
        for (i,(dest,icon,name)) in nav.enumerated() {
            let item=r(bar.minX+4+CGFloat(i)*sw,bar.minY+4,sw,34)
            let active=page==dest
            if active {fill(item,rgb(0xFFFFFF,0.16),17,rule)}
            let ink=active ? mint:sub
            let x=item.midX-(Language.english && i==0 ? 39:29)
            symbol(icon,r(x,item.minY,17,34),ink,12)
            label(name,r(x+22,item.minY,item.maxX-x-22,34),12,.semibold,ink)
            tap(item){[unowned self] in
                if !menuWorkspace && dest == .tokens && page == .desk {choose(inspected)}
                else {controller.show(dest);revealChoice()}
            }
        }
    }
    private func sidebar() {
        fill(r(8,38,166,h-46),rgb(0x050C15,0.15),18,rule)
        orbitMark(r(24,56,27,27))
        label("Agent Orbit",r(58,51,108,36),15,.semibold)
        for (i,(dest,icon,name)) in nav.enumerated() {
            let box=r(16,100+CGFloat(i)*38,150,34)
            let selected=page==dest && !rankingOpen
            if selected {fill(box,rgb(0xFFFFFF,0.15),11,rule)}
            symbol(icon,r(25,box.minY,20,34),selected ? mint:sub,13)
            label(name,r(55,box.minY,100,34),13,.medium,selected ? text:sub)
            if dest == .tasks && controller.runningCount>0 {
                label(String(controller.runningCount),r(126,box.minY,30,34),11,.semibold,mint,.center,true)
            }
            tap(box){[unowned self] in
                hideRankings()
                if dest == .tokens {choose(nil)}
                else {if dest == .desk {deskChoice=nil};controller.show(dest);revealChoice()}
            }
        }
        let rank=r(16,214,150,34)
        if rankingOpen {fill(rank,wash,11,rule)}
        symbol("trophy",r(25,214,20,34),rankingOpen ? gold:sub,13)
        label(tr("排行榜","Rankings"),r(55,214,100,34),13,.semibold,rankingOpen ? text:sub)
        tap(rank){[unowned self] in
            guard !rankingOpen else {return}
            rankingOpen=true
            if page != .desk {controller.show(.desk)}
            else {controller.configureTimers();controller.redraw()}
        }
        fill(r(24,254,134,0.7),rule)
        let items=controller.services.cards
        label(tr("我的服务","Services"),r(27,260,86,24),11,.semibold,muted)
        scrollers(items.count,list:true,at:.init(x:108,y:259))
        let selected=page == .tokens ? chartChoice:page == .desk && !rankingOpen ? inspected:nil
        for (i,card) in items.dropFirst(listOffset).prefix(rowCapacity).enumerated() {
            let box=r(16,286+CGFloat(i)*34,150,31)
            if card==selected {fill(box,wash,10)}
            edgeIcon(card,in:r(27,box.midY-8,16,16))
            label(card.name,r(54,box.minY,91,box.height),12,.medium,card==selected ? text:sub)
            if controller.presentation.edgeCards.contains(card) {fill(r(150,box.midY-2.5,5,5),mint,2.5)}
            tap(box){[unowned self] in
                hideRankings()
                if page == .tokens {choose(card)}
                else {deskChoice=card;controller.show(.desk);revealChoice()}
            }
        }
        for i in 0...1 {
            let box=i==0 ? addBox:addBox.offsetBy(dx:0,dy:37)
            symbol(i==0 ? "plus":"gearshape",r(24,box.minY,20,34),sub,13)
            label(i==0 ? addTitle:tr("设置","Settings"),r(53,box.minY,111,34),12,.medium,sub)
            tap(box){[unowned self] in if i==0 {controller.providerSettings()} else {controller.show(.preferences)}}
        }
        let title=rankingOpen ? tr("模型排行榜","Model rankings"):nav.first{$0.0==page}!.2
        label(title,r(202,16,221,41),24,.semibold)
    }
    func scrollers(_ count:Int,list:Bool,at origin:NSPoint) {
        let limit=max(0,count-(list ? rowCapacity:pickerCapacity))
        if list {listOffset=min(limit,listOffset)} else {pickerOffset=min(limit,pickerOffset)}
        guard limit>0 else {return}
        let offset=list ? listOffset:pickerOffset
        for i in 0...1 {
            let box=r(origin.x+CGFloat(i)*26,origin.y,25,26)
            let enabled=i==0 ? offset>0:offset<limit
            let icon=list ? (i==0 ? "chevron.up":"chevron.down"):(i==0 ? "chevron.left":"chevron.right")
            symbol(icon,box,enabled ? sub:rule,10,.semibold)
            if enabled {tap(box){[unowned self] in stepList(list,by:i==0 ? -1:1)}}
        }
    }
    func picker(_ y:CGFloat) {
        let b=workBody
        let items:[ServiceCard?]=(page == .tokens ? [nil]:[])+controller.services.cards.map(Optional.some)
        let chosen=page == .tokens ? chartChoice:inspected
        scrollers(items.count,list:false,at:.init(x:b.maxX-52,y:y+5))
        for (i,item) in items.dropFirst(pickerOffset).prefix(pickerCapacity).enumerated() {
            let rect=r(b.minX+CGFloat(i)*37,y,34,35)
            if chosen==item {fill(rect,mint.withAlphaComponent(0.14),12,mint.withAlphaComponent(0.44))}
            if let item {edgeIcon(item,in:r(rect.midX-9,rect.midY-9,18,18))}
            else {symbol("square.grid.2x2",rect,mint,14)}
            tap(rect){[unowned self] in
                if page == .tokens {choose(item)}
                else {deskChoice=item;controller.redraw()}
            }
        }
    }
}
