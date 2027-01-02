import AppKit

extension IslandView {
    func pane(_ box:NSRect,radius:CGFloat?=nil,windowFrost:Bool=false) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let rad=radius ?? OrbitGlass.concentricRadius(outer:glassRadius,inset:wide ? 10:14)
        let path=OrbitGlass.continuousPath(box,radius:rad)
        let theme=OrbitTheme.current
        let solid=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

        if theme.isLight {
            // Crisp elevated card (Metricable / Agri Farm / Wattbank): clean pure white with whisper elevation & hairline.
            let shadowAlpha:CGFloat = theme == .warm ? 0.038:0.042
            let shadowTint=theme == .warm ? rgb(0x1C1917,shadowAlpha):rgb(0x111827,shadowAlpha)
            let borderColor=theme == .warm ? rgb(0xE8E6DF):rgb(0xE6EBF2)
            cg.saveGState()
            cg.setShadow(offset:CGSize(width:0,height:-1.5),blur:6,color:shadowTint.cgColor)
            cg.addPath(path)
            cg.setFillColor(rgb(0xFFFFFF).cgColor)
            cg.fillPath()
            cg.restoreGState()
            cg.saveGState()
            cg.addPath(path);cg.setLineWidth(0.95);cg.replacePathWithStrokedPath();cg.clip()
            cg.setFillColor(borderColor.cgColor)
            cg.fill(box)
            cg.restoreGState()
            return
        }

        cg.saveGState()
        cg.addPath(path);cg.clip()
        switch theme {
        case .glass:
            if (wide || windowFrost) && !solid {
                // Silky smooth, natural light frosted glass blending seamlessly with the acrylic shell (zero coarse grain).
                cg.setFillColor(rgb(0x0A1322,0.14).cgColor)
                cg.fill(box)
                gradient(cg,[rgb(0xFFFFFF,0.045),rgb(0xFFFFFF,0.012),rgb(0x030812,0.045)],
                         [0,0.42,1],CGPoint(x:box.minX,y:box.minY),CGPoint(x:box.minX,y:box.maxY))
            } else {
                cg.setFillColor(rgb(0x06101E,solid ? 0.36:0.15).cgColor)
                cg.fill(box)
            }
        case .dark:
            // Refined matte charcoal-slate card (SUBLY / Zigma).
            cg.setFillColor(rgb(0x1A1C20).cgColor)
            cg.fill(box)
            gradient(cg,[rgb(0x23262C,0.28),rgb(0x1A1C20,0.02),rgb(0x141619,0.16)],
                     [0,0.45,1],CGPoint(x:box.minX,y:box.minY),CGPoint(x:box.minX,y:box.maxY))
        case .light,.warm:break
        }
        cg.restoreGState()

        if theme != .glass || !solid {
            cg.saveGState()
            cg.addPath(path);cg.setLineWidth(0.9);cg.replacePathWithStrokedPath();cg.clip()
            switch theme {
            case .glass:
                gradient(cg,[rgb(0xFFFFFF,0.22),rgb(0xE8F4FF,0.07),.clear,rgb(0x000000,0.07)],
                         [0,0.26,0.58,1],CGPoint(x:box.minX,y:box.minY),CGPoint(x:box.maxX,y:box.maxY))
            case .dark:
                gradient(cg,[rgb(0xFFFFFF,0.10),rgb(0xFFFFFF,0.04),rgb(0x000000,0.14)],
                         [0,0.38,1],CGPoint(x:box.minX,y:box.minY),CGPoint(x:box.maxX,y:box.maxY))
            case .light,.warm:break
            }
            cg.restoreGState()
        }
    }
    private func amount(_ day:TokenSeries,_ item:ServiceCard)->Int? {
        switch item {
        case .native(let a):return day.count(a)
        case .provider(let id):return day.providers[id]?.tokens
        }
    }
    private func serviceTitle(_ item:ServiceCard,_ info:EdgeSummary,in box:NSRect) {
        let chip=r(box.minX,box.midY-16,32,32)
        fill(chip,cardWell,9,rule)
        edgeIcon(item,in:r(chip.midX-10,chip.midY-10,20,20))
        let nameW=label(item.name,r(box.minX+41,box.minY,box.width-110,20),15,.semibold)
        if let plan=info.plan {
            let pw=min(74,ceil((plan as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:10,weight:.semibold)]).width)+12)
            let pill=r(box.minX+47+nameW,box.minY+2,pw,17)
            if pill.maxX<=box.maxX-36 {
                fill(pill,accent(item).withAlphaComponent(isLightTheme ? 0.12:0.16),6)
                label(plan,pill,10,.semibold,accent(item),.center)
            }
        }
        let updated=info.updated.map{tr("更新于 ","Updated ")+edgeAge($0)}
        let description=controller.contextText(item) ?? updated ?? tr("本机记录","Local activity")
        label(description,r(box.minX+41,box.minY+21,box.width-78,16),11,.medium,muted)
        let refresh=r(box.maxX-28,box.midY-14,28,28)
        fill(refresh,wash,14)
        tap(r(box.minX,box.minY,box.width-34,box.height)){[unowned self] in
            controller.openClient(item)
        }
        symbol("arrow.clockwise",refresh,sub,12,.medium)
        tap(refresh){[unowned self] in
            switch item {
            case .native(let a):controller.refresh(a)
            case .provider(let id):controller.providers.refresh(id,force:true)
            }
        }
    }
    private func emptyServices(_ box:NSRect) {
        orbitMark(r(box.midX-18,box.midY-34,36,36))
        label(tr("添加服务","Add a service")+"  ›",r(box.minX,box.midY+9,box.width,24),13,.semibold,mint,.center)
        tap(box){[unowned self] in controller.providerSettings()}
    }
    private func recentRows(_ info:EdgeSummary,_ box:NSRect) {
        symbol("checklist",r(box.minX,box.minY+2,15,18),sub,12,.medium)
        let head=tr("最近任务","Recent tasks")
        label(head,r(box.minX+21,box.minY,124,22),13,.semibold)
        let badgeText=tr("\(info.active) 个进行中","\(info.active) running")
        let badgeW=min(108,ceil((badgeText as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:10.5,weight:.semibold)]).width)+18)
        let badge=r(box.maxX-badgeW,box.minY+1,badgeW,20)
        fill(badge,info.active>0 ? healthy.withAlphaComponent(isLightTheme ? 0.13:0.16):wash,10)
        label(badgeText,badge,10.5,.semibold,info.active>0 ? healthy:muted,.center)
        tap(box){[unowned self] in controller.show(.tasks)}
        let row=min(62,(box.height-30)/3)
        if info.sessions.isEmpty {
            label(tr("暂无任务记录","No recorded tasks"),box,12,.medium,muted,.center)
        }
        for (i,s) in info.sessions.enumerated() {
            if row<33 && i>0 {break}
            let rowRect=r(box.minX,box.minY+29+row*CGFloat(i),box.width,row-4)
            let y=rowRect.midY
            if s.running {
                // Agri Farm soft semantic-tinted task card well + compact status pill
                fill(rowRect,healthy.withAlphaComponent(isLightTheme ? 0.09:0.11),11)
                fill(r(rowRect.minX+3,rowRect.minY+8,3,max(12,rowRect.height-16)),healthy,1.5)
            } else if i>0 && !info.sessions[i-1].running {
                fill(r(box.minX+32,rowRect.minY-2,box.width-32,0.5),rule)
            }
            let insetX:CGFloat=s.running ? 13:4
            edgeIcon(s.service,in:r(box.minX+insetX,y-9,18,18))
            let titleRight:CGFloat=s.running ? 116:84
            label(s.title,r(box.minX+insetX+26,y-17,box.width-insetX-titleRight-26,19),12.5,.medium)
            if s.running {
                let tagW:CGFloat=Language.english ? 62:48
                let tag=r(rowRect.maxX-tagW-9,y-15,tagW,17)
                fill(tag,healthy.withAlphaComponent(isLightTheme ? 0.16:0.22),6)
                label(tr("进行中","ACTIVE"),tag,9.5,.semibold,healthy,.center)
                if s.tokens != nil {
                    label(edgeNumber(s.tokens),r(rowRect.maxX-tagW-64,y-16,50,18),11.5,.semibold,text,.right,true)
                }
            } else {
                label(edgeNumber(s.tokens),r(box.maxX-76,y-17,74,19),12.5,.semibold,text,.right,true)
            }
            let ink=s.running ? healthy:s.symbol=="exclamationmark.circle" ? gold:muted
            symbol(s.symbol,r(box.minX+insetX+26,y+2,12,15),ink,9.5)
            label(s.running ? tr("开始于 ","Started ")+hm(s.time):edgeAge(s.time),
                  r(box.minX+insetX+42,y+1,box.width-insetX-152,16),10.5,.regular,ink)
            if let rate=s.rate {
                label(tr("均 ","Avg ")+rate+" tok/s",r(box.maxX-109,y+1,105,16),10,.medium,muted,.right,true)
            }
        }
    }
    func menuCompactCard() {
        let p=controller.presentation
        let day=controller.usage(.today)
        orbitShortcut(r(16,15,22,22))
        label("Orbit",r(44,12,84,28),14.5,.semibold)
        let gear=r(w-74,11,28,28)
        let close=r(w-44,11,28,28)
        symbol("gearshape",gear,sub,13.5,.semibold)
        symbol("xmark",close,sub,13.5,.semibold)
        tap(gear){[unowned self] in controller.show(.preferences)}
        tap(close){[unowned self] in controller.show(.mini)}

        let hero=r(14,45,w-28,74)
        pane(hero)
        let card=p.activeMenuService ?? controller.services.cards.first
        if let card {
            let limit=p.fiveHour(card) ?? p.weekly(card) ?? p.otherLimit(card)
            let ringCenter=NSPoint(x:hero.minX+33,y:hero.midY)
            edgeRing(card,center:ringCenter,radius:19.5,remaining:limit?.left)
            let textX=hero.minX+64,textW=hero.width-154
            label(card.name,r(textX,hero.minY+10,textW,19),14,.semibold)
            let spec=p.metric(card)
            let ink=limit?.left==0 ? gold:accent(card)
            label(spec.0,r(textX,hero.minY+29,textW,19),13.5,.semibold,ink,.left,true)
            let foot=controller.runningCount>0
                ? tr("\(controller.runningCount) 个任务进行中","\(controller.runningCount) running")
                : (controller.contextText(card) ?? spec.1)
            label(foot,r(textX,hero.minY+48,textW,16),10.5,.medium,muted,.left,true)
            tap(r(hero.minX,hero.minY,hero.width-90,hero.height)){[unowned self] in controller.openClient(card)}

            let statX=hero.maxX-86
            fill(r(statX,hero.minY+15,0.6,hero.height-30),rule)
            label(tr("今日 Token","Today"),r(statX+8,hero.minY+14,70,15),10,.medium,muted,.right)
            label(controller.tokensBusy ? "…":edgeNumber(day.count(nil)),r(statX+6,hero.minY+33,72,26),17,.semibold,text,.right,true)
            tap(r(statX,hero.minY,86,hero.height)){[unowned self] in controller.presentation.setMenuExpanded(true)}
        } else {
            orbitMark(r(hero.minX+20,hero.midY-14,28,28))
            label(tr("添加服务以开始监控","Add a service to monitor")+"  ›",r(hero.minX+58,hero.minY,hero.width-74,hero.height),13,.semibold,mint)
            tap(hero){[unowned self] in controller.providerSettings()}
        }

        // Memory + status strip in stage-1 compact panel
        let stripY:CGFloat=124
        if let m=controller.memory {
            let tint=m.pressure==4 ? rgb(0xFF908C):m.pressure==2 ? gold:sub
            let info=controller.detail ? m.details:m.value
            let memBox=r(16,stripY,w-116,20)
            symbol("memorychip",r(16,stripY+1,16,18),tint,11.5)
            label(info,r(36,stripY,memBox.width-20,20),11,.medium,sub,.left,true)
            tap(memBox){[unowned self] in controller.toggleMemory()}
        }
        let countText=tr("\(controller.services.cards.count) 个服务","\(controller.services.cards.count) services")
        label(countText,r(w-102,stripY,86,20),10.5,.medium,muted,.right,true)

        let extra=p.menuPullExtra
        if extra>12 {
            // Live rubber-band preview while pulling downward into the full dashboard
            let peek=r(14,148,w-28,max(0,h-182))
            if peek.height>=22 {
                pane(peek,radius:12)
                let previewText=extra>=40 ? tr("松手展开主面板","Release to expand dashboard") : tr("继续下拉展开主面板","Keep pulling to expand")
                label(previewText,peek,11,.medium,extra>=40 ? mint:sub,.center)
            }
        }
        let handleY=h-32
        let handle=r(14,handleY,w-28,30)
        let gripColor=isLightTheme ? rgb(0x0F172A,extra>=40 ? 0.38:0.18):rgb(0xFFFFFF,extra>=40 ? 0.50:0.26)
        fill(r(w/2-16,handleY+5,32,3),gripColor,1.5)
        let hint=extra>=40 ? tr("松手展开主面板","Release to expand") : tr("下滑展开主面板","Scroll down for dashboard")
        let hw=label(hint,r(w/2-96,handleY+10,176,18),10.5,.medium,extra>=40 ? mint:muted,.center)
        symbol("chevron.down",r(w/2-8+hw/2+3,handleY+10,13,18),extra>=40 ? mint:muted,9.5,.semibold)
        tap(handle){[unowned self] in controller.presentation.setMenuExpanded(true)}
    }
    func menuHome() {
        let b=workBody,day=controller.usage(.today),week=controller.usage(.week)
        let x=b.minX,y=b.minY
        let hero=r(x,y+3,b.width,90)
        pane(hero)
        label(tr("今日 Token","Tokens today"),r(x+14,y+13,126,17),11,.medium,sub)
        if let m=controller.memory {
            let tint=m.pressure==4 ? rgb(0xFF908C):m.pressure==2 ? gold:sub
            let memTap=r(hero.maxX-148,y+10,134,20)
            let mw=label(m.value,memTap,10.5,.medium,sub,.right,true)
            symbol("memorychip",r(memTap.maxX-mw-17,y+11,14,18),tint,10.5)
            tap(memTap){[unowned self] in controller.toggleMemory()}
        }
        label(controller.tokensBusy ? "…":edgeNumber(day.count(nil)),r(x+13,y+32,162,43),28,.semibold,text,.left,true)
        let graph=r(hero.maxX-132,y+34,116,30)
        if week.count(nil) != nil {spark(week.values,in:graph,color:mint)}
        label(tr("近 7 天","7 days")+"  ›",r(graph.minX,y+67,graph.width,16),10,.medium,sub,.right)
        tap(r(hero.minX,hero.minY+28,hero.width-140,hero.height-28)){[unowned self] in choose(nil,span:.today)}
        tap(r(graph.minX-5,hero.minY+28,graph.width+15,hero.height-28)){[unowned self] in choose(nil,span:.week)}
        let cards=controller.services.cards
        label(tr("服务","Services")+"  ·  \(cards.count)",r(x+3,y+101,140,25),12,.semibold,sub)
        scrollers(cards.count,list:true,at:.init(x:b.maxX-52,y:y+101))
        if cards.isEmpty {emptyServices(r(x,y+136,b.width,b.height-140))}
        let capacity=max(1,Int((b.height-136)/52))
        // Dot-style bottom-newest order: newest/highest-priority service sits at the bottom of the list;
        // swiping fingers downward pulls older hidden services down from above.
        let visible=Array(cards.dropFirst(listOffset).prefix(capacity).reversed())
        let step=min(65,(b.height-130)/CGFloat(max(1,visible.count)))
        for (i,card) in visible.enumerated() {
            let row=r(x,y+130+CGFloat(i)*step,b.width,step)
            let cy=row.midY,ink=accent(card)
            fill(r(x,row.minY,b.width,0.6),rule)
            edgeIcon(card,in:r(x+3,cy-11,22,22))
            label(card.name,r(x+36,cy-20,b.width-157,20),13.5,.semibold)
            let display=controller.presentation
            let limit=display.fiveHour(card) ?? display.weekly(card) ?? display.otherLimit(card)
            let spec=display.metric(card)
            let detail=controller.contextText(card).map{spec.1+" · "+$0} ?? spec.1
            label(spec.0,r(b.maxX-112,cy-20,110,20),13,.semibold,limit?.left==0 ? gold:ink,.right,true)
            label(detail,r(x+36,cy+1,b.width-122,17),10.5,.medium,muted,.left,true)
            if let limit {
                fill(r(b.maxX-78,cy+7,76,4),wash,2)
                if limit.left>0 {fill(r(b.maxX-78,cy+7,76*CGFloat(min(100,limit.left)/100),4),ink,2)}
            }
            tap(row){[unowned self] in choose(card,span:.today)}
        }
    }

    // Edge inspector: keep the selected logo and its rolling allowances in
    // one column. The regular desktop app uses a separate master/detail grid.
    func edgeInspector() {
        let b=workBody
        guard let item=inspected else {emptyServices(b);return}
        let info=EdgeSummary(controller,card:item)
        picker(b.minY)
        let quota=r(b.minX,b.minY+47,b.width,155)
        pane(quota)
        serviceTitle(item,info,in:r(quota.minX+15,quota.minY+11,quota.width-30,39))
        let area=r(b.minX+13,quota.minY+53,b.width-26,92)
        allowanceRings(item,info,in:area)
        tap(area){[unowned self] in choose(item,span:.all)}
        let link=r(b.minX,quota.maxY+11,b.width,67)
        let metrics=[(tr("今日 Token","Today"),edgeNumber(info.today)),(tr("本月 Token","This month"),edgeNumber(info.month)),(tr("本月命中","Cache hits"),info.cache ?? "—")]
        pane(link)
        for (i,spec) in metrics.enumerated() {
            let side=link.width/3,x=link.minX+CGFloat(i)*side
            if i>0 {fill(r(x,link.minY+15,0.6,37),rule)}
            let cost=i==0 ? controller.cost(item):nil
            let offset:CGFloat=cost==nil ? 0:-7
            label(spec.0,r(x,link.minY+10+offset,side,18),11,.medium,sub,.center)
            label(spec.1,r(x+3,link.minY+29+offset,side-6,25),spec.1.count>8 ? 12:16,.semibold,i==2 ? mint:text,.center,true)
            if let cost {label(cost,r(x,link.minY+45,side,18),11,.semibold,mint,.center,true)}
            tap(r(x,link.minY,side,link.height)){[unowned self] in choose(item,span:i==0 ? .today:.month)}
        }
        recentRows(info,r(b.minX+5,link.maxY+14,b.width-10,max(58,b.maxY-link.maxY-14)))
    }

    func studioHome() {
        let b=workBody
        let gap:CGFloat=14
        let day=controller.usage(.today),week=controller.usage(.week)
        let lh=min(212,round(b.height*0.44)),left=floor((b.width-gap)*0.55),right=b.width-left-gap
        let hero=r(b.minX,b.minY,left,lh)
        pane(hero)
        let x=hero.minX+18,y=hero.minY+15
        symbol("chart.line.uptrend.xyaxis",r(x,y+2,15,17),sub,12,.medium)
        label(tr("今日 Token","Tokens today"),r(x+21,y,150,21),12.5,.semibold,sub)
        let trendPill=r(hero.maxX-82,y,64,20)
        fill(trendPill,mint.withAlphaComponent(isLightTheme ? 0.11:0.15),10)
        label(tr("趋势 ›","Trends ›"),trendPill,10.5,.semibold,mint,.center)
        let num=controller.tokensBusy ? "…":exact(day.count(nil))
        label(num,r(x-1,y+24,left-36,44),num.count>12 ? 26:33,.bold,text,.left,true)
        let graph=r(x,y+80,left-36,max(30,lh-130))
        if week.count(nil) != nil {spark(week.values,in:graph,color:mint)}
        label(tr("近 7 天","7 days")+"  ·  "+edgeNumber(week.count(nil)),r(x,hero.maxY-30,left-36,19),11,.medium,muted,.left,true)
        tap(hero){[unowned self] in choose(nil,span:.week)}
        let limits=r(hero.maxX+gap,b.minY,right,lh)
        pane(limits)
        if let item=inspected {
            let info=EdgeSummary(controller,card:item,content:.allowance)
            serviceTitle(item,info,in:r(limits.minX+18,y,right-36,40))
            let area=r(limits.minX+18,y+54,right-36,max(40,lh-106))
            allowanceRings(item,info,in:area)
            tap(area){[unowned self] in choose(item,span:.all)}
            let cost=controller.cost(item)
            let foot=cost.map{tr("今日 ","Today ")+$0} ?? info.cache.map{tr("本月命中率 ","Cache hits ")+$0} ?? tr("今日 Token ","Today ")+edgeNumber(info.today)
            label(foot,r(area.minX,limits.maxY-31,area.width-42,20),11,.medium,muted)
            label("↗",r(limits.maxX-48,limits.maxY-32,30,20),13,.medium,mint,.right)
            tap(r(area.minX,limits.maxY-38,area.width,36)){[unowned self] in
                choose(item,span:info.cache == nil || cost != nil ? .today:.month)
            }
        } else {emptyServices(limits)}
        let recent=r(b.minX,hero.maxY+gap,left,b.maxY-hero.maxY-gap)
        pane(recent)
        recentRows(EdgeSummary(controller,card:nil,content:.sessions),recent.insetBy(dx:18,dy:15))
        let mix=r(limits.minX,recent.minY,right,recent.height)
        pane(mix)
        symbol("chart.bar.xaxis",r(mix.minX+18,mix.minY+17,15,18),sub,12,.medium)
        label(tr("今日用量分布","Today's activity"),r(mix.minX+39,mix.minY+15,right-120,22),13,.semibold)
        let values=controller.services.cards.compactMap{card in amount(day,card).map{(card,$0)}}.sorted{$0.1>$1.1}
        let total=max(1,day.count(nil) ?? 0)
        if day.count(nil) != nil {
            label(edgeNumber(day.count(nil)),r(mix.maxX-82,mix.minY+15,64,22),11.5,.semibold,muted,.right,true)
        }
        if values.isEmpty {label(tr("暂无用量记录","No usage today"),mix,12,.medium,muted,.center)}
        else {
            // Agri Farm Crop-Distribution inspired proportional multi-segment stacked summary bar
            let barW=right-36,barY=mix.minY+45
            let positive=values.filter{$0.1>0}
            if !positive.isEmpty {
                let segGap:CGFloat=2.5
                let usableW=max(10,barW-segGap*CGFloat(max(0,positive.count-1)))
                var cursor=mix.minX+18
                for (idx,(card,n)) in positive.enumerated() {
                    let share=CGFloat(n)/CGFloat(total)
                    let segW=idx==positive.count-1 ? max(4,mix.minX+18+barW-cursor):max(4,(usableW*share).rounded())
                    fill(r(cursor,barY,min(segW,mix.minX+18+barW-cursor),8),accent(card),4)
                    cursor+=segW+segGap
                    if cursor>=mix.minX+18+barW {break}
                }
            } else {
                fill(r(mix.minX+18,barY,barW,8),wash,4)
            }
            let listY=barY+18
            let maxRows=max(1,Int((mix.maxY-listY-10)/38))
            let rowStep=min(41,(mix.maxY-listY-10)/CGFloat(min(values.count,maxRows)))
            for (i,(card,n)) in values.prefix(maxRows).enumerated() {
                let row=r(mix.minX+18,listY+CGFloat(i)*rowStep,right-36,rowStep)
                if i>0 {fill(r(row.minX+24,row.minY,row.width-24,0.5),rule)}
                edgeIcon(card,in:r(row.minX,row.midY-8.5,17,17))
                label(card.name,r(row.minX+25,row.minY,row.width-126,row.height),12,.medium)
                let pct=Int((Double(n)*100/Double(total)).rounded())
                label("\(pct)%",r(row.maxX-104,row.minY,40,row.height),11,.medium,muted,.right,true)
                label(edgeNumber(n),r(row.maxX-62,row.minY,62,row.height),12,.semibold,text,.right,true)
                tap(row){[unowned self] in choose(card,span:.today)}
            }
        }
    }
}
