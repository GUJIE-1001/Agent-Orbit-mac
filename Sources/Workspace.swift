import AppKit

// The status item opens a vertical summary. The edge dock has a single-service
// inspector. The regular app keeps navigation and service selection on the left.
extension IslandView {
    var menuWorkspace:Bool {controller.presentation.mode == .menu}
    var menuCompact:Bool {controller.presentation.menuCompact}
    var workBody:NSRect {wide ? r(196,84,w-210,h-98):r(19,61,w-38,h-127)}
    var speedRect:NSRect {
        if wide {return r(w-228,38,214,32)}
        if menuCompact {return r(w-206,12,126,28)}
        return r(w-232,8,121,37)
    }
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
    private var rowCapacity:Int {wide ? max(1,Int((h-453)/34)):menuCapacity}
    private var pickerCapacity:Int {max(1,Int((workBody.width-57)/37))}
    func resetWorkspaceScroll() {
        listOffset=0;pickerOffset=0;connectionOffset=0
        wheelTravel=0;menuPullTravel=0;menuGestureLocked=false;menuStartedAtBottom=true
    }
    func workspaceScroll(_ event:NSEvent) {
        let fingerDown:CGFloat=event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY
        if menuWorkspace && (menuCompact || page == .desk) {
            guard event.momentumPhase.isEmpty else {return}
            let p=controller.presentation
            if event.phase == .ended || event.phase == .cancelled {
                if menuCompact && p.menuPullExtra>0 {
                    if p.menuPullExtra>=40 {p.setMenuExpanded(true)}
                    else {p.setMenuPull(0)}
                }
                menuGestureLocked=false
                menuPullTravel=0
                wheelTravel=0
                menuStartedAtBottom=(listOffset==0)
                return
            }
            if event.phase == .began {
                menuGestureLocked=false
                menuPullTravel=0
                wheelTravel=0
                menuStartedAtBottom=(listOffset==0)
            }
            if menuGestureLocked {
                let cooldown:TimeInterval=event.hasPreciseScrollingDeltas ? 0.55:0.42
                if event.timestamp-menuMorphTime>cooldown && event.phase.isEmpty {
                    menuGestureLocked=false
                    menuStartedAtBottom=(listOffset==0)
                } else {
                    return
                }
            }
            if menuCompact {
                if event.timestamp-wheelTime>0.35 && event.phase.isEmpty {menuPullTravel=0}
                wheelTime=event.timestamp
                guard fingerDown != 0 else {return}
                if fingerDown>0 {
                    // Fingers DOWN: continuous stretch pull, then glide open to Stage 2 locked at newest (listOffset = 0).
                    menuPullTravel=max(0,menuPullTravel)+fingerDown
                    if event.hasPreciseScrollingDeltas {
                        p.setMenuPull(menuPullTravel*0.85)
                        if menuPullTravel>=48 {
                            menuPullTravel=0;menuGestureLocked=true;menuMorphTime=event.timestamp
                            p.setMenuExpanded(true)
                        }
                    } else {
                        menuPullTravel=0;menuGestureLocked=true;menuMorphTime=event.timestamp
                        p.setMenuExpanded(true)
                    }
                } else {
                    // Fingers UP on Stage 1: retract pull or glide back up into Menu Bar.
                    if p.menuPullExtra>0 {
                        menuPullTravel=max(0,menuPullTravel+fingerDown)
                        p.setMenuPull(menuPullTravel*0.85)
                        return
                    }
                    menuPullTravel=min(0,menuPullTravel)+fingerDown
                    if !event.hasPreciseScrollingDeltas || menuPullTravel <= -26 {
                        menuPullTravel=0;menuGestureLocked=true;menuMorphTime=event.timestamp
                        controller.show(.mini)
                    }
                }
                return
            }
            // Stage 2 Overview (Dot-style bottom-newest):
            // First glance is ALWAYS newest at bottom (listOffset = 0).
            // Fingers DOWN pulls hidden older services down from the top.
            // Fingers UP scrolls back to newest and stops at 0; a fresh upward swipe folds smoothly to Stage 1.
            if event.timestamp-wheelTime>0.35 {
                wheelTravel=0
                if event.phase.isEmpty {menuStartedAtBottom=(listOffset==0)}
            }
            wheelTime=event.timestamp
            guard fingerDown != 0 else {return}
            if fingerDown>0 {
                menuStartedAtBottom=false
                wheelTravel+=fingerDown
                if event.hasPreciseScrollingDeltas && wheelTravel<24 {return}
                stepList(true,by:1)
                wheelTravel=0
            } else if listOffset>0 {
                wheelTravel+=fingerDown
                if event.hasPreciseScrollingDeltas && wheelTravel > -24 {return}
                stepList(true,by:-1)
                wheelTravel=0
                if listOffset==0 {
                    // Stop cleanly at newest on this swipe; require a fresh upward swipe to fold to Stage 1.
                    menuGestureLocked=true;menuMorphTime=event.timestamp
                }
            } else if menuStartedAtBottom {
                wheelTravel+=fingerDown
                if !event.hasPreciseScrollingDeltas || wheelTravel <= -30 {
                    wheelTravel=0;menuGestureLocked=true;menuMorphTime=event.timestamp
                    p.setMenuExpanded(false)
                }
            }
            return
        }
        let p=convert(event.locationInWindow,from:nil)
        let list=wide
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
        if wide && review.tab == .recap {review.reset()}
        if !wide && !menuWorkspace,let item {deskChoice=item}
        if let span {controller.selectSpan(span)}
        switch item {
        case .native(let a):controller.selectAgent(a)
        case .provider(let id):controller.selectProvider(id,period:span)
        case nil:controller.selectAgent(nil)
        }
        if wide && review.tab != .trend && page == .tokens {
            review.filter=reviewService
            review.select(nil)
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
        if let live=controller.liveText(source) {
            memoryHit=nil
            let cap=live.hasSuffix("min") ? tr("消耗 · 60s","Used · 60s"):tr("输出 · 10s","Output · 10s")
            if wide {
                fill(box,isLightTheme ? pillActive:wash,16,rule)
                fill(r(box.minX+12,box.midY-3,6,6),healthy,3)
                label(cap,r(box.minX+22,box.minY,74,box.height),10.5,.medium,sub,.left)
                rateLabel(live,r(box.maxX-116,box.minY,104,box.height),12,.right)
            } else if menuCompact {
                fill(box,wash,14)
                fill(r(box.minX+9,box.midY-2.5,5,5),healthy,2.5)
                rateLabel(live,r(box.minX+18,box.minY,box.width-26,box.height),11.5,.right)
            } else {
                label(cap,r(box.minX,box.minY+1,box.width,15),9.5,.medium,muted,.center)
                rateLabel(live,r(box.minX,box.minY+14,box.width,21),12)
            }
            return
        }
        if wide,let m=controller.memory {
            let pill=r(box.maxX-148,box.minY,148,box.height)
            fill(pill,isLightTheme ? pillActive:wash,16,rule)
            let dot=m.pressure==4 ? danger:m.pressure==2 ? gold:healthy
            symbol("memorychip",r(pill.minX+11,pill.minY,16,pill.height),dot,11.5,.medium)
            let info=controller.detail ? m.details:m.value
            label(info,r(pill.minX+30,pill.minY,pill.width-40,pill.height),11,.medium,sub,.right,true)
            memoryHit=pill
        } else {memoryHit=nil}
    }
    func drawWorkspace() {
        if menuCompact {menuCompactCard();return}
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
        let titleW=label(menuWorkspace ? "Orbit":title,r(50,9,speedRect.minX-50,34),15,.semibold)
        if menuWorkspace && page == .desk {
            let fold=r(54+titleW,13,26,26)
            fill(fold,wash,13,rule)
            symbol("chevron.up",fold,sub,10.5,.semibold)
            tap(fold){[unowned self] in controller.presentation.setMenuExpanded(false)}
        }
        toolbarButton("plus",addBox){[unowned self] in controller.providerSettings()}
        toolbarButton("gearshape",r(w-80,11,32,30)){[unowned self] in controller.show(.preferences)}
        toolbarButton("xmark",r(w-47,11,30,30)){[unowned self] in controller.show(.mini)}
        fill(r(18,52,w-36,0.7),rule)
        let bar=r(14,h-54,w-28,40),sw=(bar.width-44)/3
        let barRadius=OrbitGlass.concentricRadius(outer:glassRadius,inset:14)
        fill(bar,pillBg,barRadius,rule)
        pulseShortcut(r(bar.maxX-40,bar.minY+3,35,34),ink:mint)
        for (i,(dest,icon,name)) in nav.enumerated() {
            let item=r(bar.minX+4+CGFloat(i)*sw,bar.minY+4,sw,32)
            let active=page==dest
            if active {fill(item,pillActive,max(8,barRadius-4),isLightTheme ? rule:nil)}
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
    // Two sweeping spiral arms and a star core. Draw the same silhouette
    // at sidebar and compact sizes without changing the shortcut hit area.
    private func galaxyGlyph(_ box:NSRect,_ ink:NSColor) {
        guard let c=NSGraphicsContext.current?.cgContext else {return}
        c.saveGState()
        defer {c.restoreGState()}
        c.translateBy(x:box.midX,y:box.midY)
        let scale=min(box.width,box.height,19)/22
        c.scaleBy(x:scale,y:scale)
        c.setFillColor(ink.cgColor)
        for _ in 0..<2 {
            c.move(to:CGPoint(x:-10,y:2))
            c.addCurve(to:CGPoint(x:6,y:-6),control1:CGPoint(x:-8,y:-6),control2:CGPoint(x:2,y:-10))
            c.addCurve(to:CGPoint(x:5,y:2.8),control1:CGPoint(x:9.3,y:-3),control2:CGPoint(x:7.3,y:1))
            c.addCurve(to:CGPoint(x:4.7,y:-4.6),control1:CGPoint(x:6.4,y:0),control2:CGPoint(x:6.9,y:-3))
            c.addCurve(to:CGPoint(x:-10,y:2),control1:CGPoint(x:1,y:-7),control2:CGPoint(x:-6,y:-3))
            c.fillPath()
            c.fillEllipse(in:r(8.2,-6.8,2.4,2.4))
            c.rotate(by:.pi)
        }
        c.move(to:CGPoint(x:0,y:-4.7))
        for _ in 0..<4 {
            c.addCurve(to:CGPoint(x:4.7,y:0),control1:CGPoint(x:0.9,y:-1.3),control2:CGPoint(x:1.3,y:-0.9))
            c.rotate(by:.pi/2)
        }
        c.fillPath()
    }
    func pulseShortcut(_ box:NSRect,ink:NSColor) {
        galaxyGlyph(box,ink)
        tap(box){[unowned self] in controller.openPulse(fullScreen:true)}
    }
    private func sidebar() {
        let sideBox=r(14,38,168,h-52)
        pane(sideBox,radius:OrbitGlass.concentricRadius(outer:glassRadius,inset:12))
        let profile=controller.orbitProfile.current,face=r(27,50,36,36)
        if let avatar=profile?.art.avatar {OrbitProfile.draw(avatar,in:face)}
        else {orbitMark(face.insetBy(dx:4,dy:4))}
        label(profile?.nickname ?? "Agent Orbit",r(73,48,94,22),14,.semibold)
        label(tr("编辑资料","Edit profile"),r(73,70,72,16),11,.medium,sub)
        symbol("pencil",r(151,70,15,16),muted,10)
        tap(r(22,45,152,48)){[unowned self] in
            if controller.orbitProfile.edit() {controller.redraw()}
        }
        let count=controller.runningCount
        for (i,(dest,icon,name)) in nav.enumerated() {
            let box=r(22,100+CGFloat(i)*38,152,34)
            let selected=page==dest && !rankingOpen && review.tab != .recap
            if selected {
                segmentedPill(box,active:true,radius:10)
                fill(r(box.minX+3,box.midY-8,3,16),mint,1.5)
            }
            symbol(icon,r(33,box.minY,20,34),selected ? mint:sub,13)
            label(name,r(60,box.minY,92,34),13,selected ? .semibold:.medium,selected ? text:sub)
            if dest == .tasks && count>0 {
                let badge=r(142,box.midY-9,22,18)
                fill(badge,healthy.withAlphaComponent(isLightTheme ? 0.14:0.18),9)
                label(String(count),badge,10.5,.semibold,healthy,.center,true)
            }
            tap(box){[unowned self] in
                hideRankings()
                if dest == .tokens {review.reset();choose(nil)}
                else {if dest == .desk {deskChoice=nil};controller.show(dest);revealChoice()}
            }
        }
        let rank=r(22,214,152,34)
        if rankingOpen {
            segmentedPill(rank,active:true,radius:10)
            fill(r(rank.minX+3,rank.midY-8,3,16),gold,1.5)
        }
        symbol("trophy",r(33,214,20,34),rankingOpen ? gold:sub,13)
        label(tr("排行榜","Rankings"),r(60,214,96,34),13,rankingOpen ? .semibold:.medium,rankingOpen ? text:sub)
        tap(rank){[unowned self] in
            guard !rankingOpen else {return}
            rankingOpen=true
            if page != .desk {controller.show(.desk)}
            else {controller.configureTimers();controller.redraw()}
        }
        let recap=r(22,252,152,34)
        let active=page == .tokens && review.tab == .recap
        if active {
            segmentedPill(recap,active:true,radius:10)
            fill(r(recap.minX+3,recap.midY-8,3,16),mint,1.5)
        }
        symbol("sparkles",r(33,252,20,34),active ? mint:sub,14)
        label(tr("战报","Recap"),r(60,252,96,34),13,active ? .semibold:.medium,active ? text:sub)
        tap(recap){[unowned self] in
            guard !active else {return}
            hideRankings()
            if page != .tokens {controller.show(.tokens,recap:true)}
            openReview(.recap,period:.month)
        }
        let pulse=r(22,290,152,34)
        if page == .pulse {
            segmentedPill(pulse,active:true,radius:10)
            fill(r(pulse.minX+3,pulse.midY-8,3,16),mint,1.5)
        }
        galaxyGlyph(r(33,290,20,34),page == .pulse ? mint:sub)
        label(tr("脉冲星河","Pulse Galaxy"),r(60,290,110,34),13,page == .pulse ? .semibold:.medium,page == .pulse ? text:sub)
        tap(pulse){[unowned self] in controller.openPulse()}
        fill(r(28,331,140,0.7),rule)
        let items=controller.services.cards,live=controller.presentation.edgeCards
        label(tr("我的服务","Services"),r(31,337,86,24),11,.semibold,muted)
        scrollers(items.count,list:true,at:.init(x:114,y:336))
        let selected=page == .tokens ? (review.tab == .recap ? nil:chartChoice):page == .desk && !rankingOpen ? inspected:nil
        for (i,card) in items.dropFirst(listOffset).prefix(rowCapacity).enumerated() {
            let box=r(22,363+CGFloat(i)*34,152,31)
            if card==selected {fill(box,isLightTheme ? cardWell:wash,10,rule)}
            edgeIcon(card,in:r(32,box.midY-8,16,16))
            label(card.name,r(58,box.minY,92,box.height),12,card==selected ? .semibold:.medium,card==selected ? text:sub)
            if live.contains(card) {fill(r(156,box.midY-2.5,5,5),healthy,2.5)}
            tap(box){[unowned self] in
                hideRankings()
                if page == .tokens {choose(card)}
                else {deskChoice=card;controller.show(.desk);revealChoice()}
            }
        }
        for i in 0...1 {
            let box=i==0 ? addBox:addBox.offsetBy(dx:0,dy:37)
            symbol(i==0 ? "plus":"gearshape",r(30,box.minY,20,34),sub,13)
            label(i==0 ? addTitle:tr("设置","Settings"),r(58,box.minY,111,34),12,.medium,sub)
            tap(box){[unowned self] in if i==0 {controller.providerSettings()} else {controller.show(.preferences)}}
        }
        guard page != .pulse else {return}
        let title=active ? tr("战报","Recap"):rankingOpen ? tr("模型排行榜","Model rankings"):nav.first{$0.0==page}!.2
        crispLabel(title,r(196,38,280,32),23,.semibold)
    }
    func scrollers(_ count:Int,list:Bool,at origin:NSPoint) {
        let limit=max(0,count-(list ? rowCapacity:pickerCapacity))
        if list {listOffset=min(limit,listOffset)} else {pickerOffset=min(limit,pickerOffset)}
        guard limit>0 else {return}
        let offset=list ? listOffset:pickerOffset
        let reversed=list && menuWorkspace && page == .desk
        for i in 0...1 {
            let box=r(origin.x+CGFloat(i)*26,origin.y,25,26)
            let enabled=reversed ? (i==0 ? offset<limit : offset>0) : (i==0 ? offset>0 : offset<limit)
            let icon=list ? (i==0 ? "chevron.up":"chevron.down"):(i==0 ? "chevron.left":"chevron.right")
            symbol(icon,box,enabled ? sub:rule,10,.semibold)
            if enabled {
                let delta=reversed ? (i==0 ? 1 : -1) : (i==0 ? -1 : 1)
                tap(box){[unowned self] in stepList(list,by:delta)}
            }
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
