import AppKit

extension IslandView {
    func pane(_ box:NSRect) {
        fill(box,rgb(0xFFFFFF,0.065),18,rgb(0xFFFFFF,0.17))
    }
    private func amount(_ day:TokenSeries,_ item:ServiceCard)->Int? {
        switch item {
        case .native(let a):return day.count(a)
        case .provider(let id):return day.providers[id]?.tokens
        }
    }
    private func serviceTitle(_ item:ServiceCard,_ info:EdgeSummary,in box:NSRect) {
        let gravity=item == .native(.gemini) && controller.showingGravity
        edgeIcon(item,in:r(box.minX,box.midY-12,24,24))
        label(gravity ? "Antigravity":item.name,r(box.minX+32,box.minY,box.width-96,21),16,.semibold)
        let updated=info.updated.map{tr("更新于 ","Updated ")+edgeAge($0)}
        let description=[info.plan,controller.contextText(item) ?? updated].compactMap{$0}.joined(separator:"  ·  ")
        label(description.isEmpty ? tr("本机记录","Local activity"):description,
              r(box.minX+32,box.minY+20,box.width-73,17),11,.medium,sub)
        let refresh=r(box.maxX-29,box.midY-14,29,29)
        tap(r(box.minX,box.minY,box.width-68,box.height)){[unowned self] in
            controller.openClient(item)
        }
        if item == .native(.gemini) {
            let swap=refresh.offsetBy(dx:-32,dy:0)
            symbol("arrow.left.arrow.right",swap,sub,13)
            tap(swap){[unowned self] in controller.selectGravity(!controller.showingGravity)}
        }
        symbol("arrow.clockwise",refresh,sub,13)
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
        let head=tr("最近任务","Recent tasks")
        label(head,r(box.minX,box.minY,132,22),13,.semibold)
        label(tr("\(info.active) 个进行中","\(info.active) running")+"  ›",
              r(box.maxX-143,box.minY,143,22),11.5,.medium,info.active==0 ? sub:mint,.right)
        tap(box){[unowned self] in controller.show(.tasks)}
        let row=min(60,(box.height-25)/3)
        if info.sessions.isEmpty {
            label(tr("暂无任务记录","No recorded tasks"),box,12,.medium,muted,.center)
        }
        for (i,s) in info.sessions.enumerated() {
            let y=box.minY+26+row*(CGFloat(i)+0.5)
            if row<33 && i>0 {break}
            if i>0 {fill(r(box.minX+27,y-row/2,box.width-27,0.5),rule)}
            edgeIcon(s.service,in:r(box.minX,y-9,18,18))
            label(s.title,r(box.minX+28,y-18,box.width-109,20),12.5,.medium)
            label(edgeNumber(s.tokens),r(box.maxX-75,y-18,75,20),12.5,.medium,text,.right,true)
            let ink=s.running ? mint:s.symbol=="exclamationmark.circle" ? gold:muted
            symbol(s.symbol,r(box.minX+28,y+1,13,16),ink,10)
            label(s.running ? tr("开始于 ","Started ")+hm(s.time):edgeAge(s.time),
                  r(box.minX+46,y,box.width-154,17),10.5,.regular,ink)
            if let rate=s.rate {
                label(tr("均 ","Avg ")+rate+" tok/s",r(box.maxX-107,y,107,17),10,.medium,muted,.right,true)
            }
        }
    }
    func menuHome() {
        let b=workBody,day=controller.usage(.today),week=controller.usage(.week)
        let x=b.minX,y=b.minY
        let hero=r(x,y+3,b.width,92)
        pane(hero)
        label(tr("今日 Token","Tokens today"),r(x+15,y+16,146,18),11,.medium,sub)
        label(controller.tokensBusy ? "…":edgeNumber(day.count(nil)),r(x+14,y+35,162,43),29,.semibold,text,.left,true)
        let graph=r(hero.maxX-134,y+22,117,34)
        if week.count(nil) != nil {spark(week.values,in:graph,color:mint)}
        label(tr("近 7 天","7 days")+"  ›",r(graph.minX,y+62,graph.width,18),10.5,.medium,sub,.right)
        tap(hero){[unowned self] in choose(nil,span:.today)}
        tap(r(graph.minX-5,hero.minY,graph.width+15,hero.height)){[unowned self] in choose(nil,span:.week)}
        let cards=controller.services.cards
        label(tr("服务","Services")+"  ·  \(cards.count)",r(x+3,y+104,140,26),12,.semibold,sub)
        scrollers(cards.count,list:true,at:.init(x:b.maxX-52,y:y+104))
        if cards.isEmpty {emptyServices(r(x,y+139,b.width,b.height-143))}
        let capacity=max(1,Int((b.height-139)/52))
        let step=min(65,(b.height-133)/CGFloat(max(1,min(capacity,cards.count))))
        for (i,card) in cards.dropFirst(listOffset).prefix(capacity).enumerated() {
            let row=r(x,y+133+CGFloat(i)*step,b.width,step)
            let cy=row.midY,ink=accent(card)
            fill(r(x,row.minY,b.width,0.6),rule)
            edgeIcon(card,in:r(x+3,cy-11,22,22))
            label(card.name,r(x+36,cy-20,b.width-157,20),13.5,.semibold)
            let display=controller.presentation
            let limit=display.fiveHour(card) ?? display.weekly(card) ?? display.otherLimit(card)
            let spec=display.metric(card)
            label(spec.0,r(b.maxX-112,cy-20,110,20),13,.semibold,limit?.left==0 ? gold:ink,.right,true)
            label(spec.1,r(x+36,cy+1,b.width-122,17),10.5,.medium,muted,.left,true)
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
        let day=controller.usage(.today),week=controller.usage(.week)
        let lh=min(213,round(b.height*0.44)),left=floor((b.width-15)*0.55),right=b.width-left-15
        let hero=r(b.minX,b.minY,left,lh)
        pane(hero)
        let x=hero.minX+19,y=hero.minY+15
        label(tr("今日 Token","Tokens today"),r(x,y,165,21),12,.medium,sub)
        let num=controller.tokensBusy ? "…":exact(day.count(nil))
        label(num,r(x-1,y+23,left-37,46),num.count>12 ? 26:32,.medium,text,.left,true)
        let graph=r(x,y+81,left-38,max(30,lh-133))
        if week.count(nil) != nil {spark(week.values,in:graph,color:mint)}
        label(tr("近 7 天","7 days")+"  ·  "+edgeNumber(week.count(nil)),r(x,hero.maxY-31,left-110,20),11,.medium,sub)
        label(tr("趋势","Trends")+"  ›",r(hero.maxX-106,hero.maxY-31,85,20),11,.semibold,mint,.right)
        tap(hero){[unowned self] in choose(nil,span:.week)}
        let limits=r(hero.maxX+15,b.minY,right,lh)
        pane(limits)
        if let item=inspected {
            let info=EdgeSummary(controller,card:item,content:.allowance)
            serviceTitle(item,info,in:r(limits.minX+17,y,right-34,40))
            let area=r(limits.minX+18,y+53,right-36,max(40,lh-105))
            allowanceRings(item,info,in:area)
            tap(area){[unowned self] in choose(item,span:.all)}
            let cost=controller.cost(item)
            let foot=cost.map{tr("今日 ","Today ")+$0} ?? info.cache.map{tr("本月命中率 ","Cache hits ")+$0} ?? tr("今日 Token ","Today ")+edgeNumber(info.today)
            label(foot,r(area.minX,limits.maxY-33,area.width-42,20),11,.medium,sub)
            label("↗",r(limits.maxX-48,limits.maxY-34,30,20),13,.medium,mint,.right)
            tap(r(area.minX,limits.maxY-39,area.width,37)){[unowned self] in
                choose(item,span:info.cache == nil || cost != nil ? .today:.month)
            }
        } else {emptyServices(limits)}
        let recent=r(b.minX,hero.maxY+15,left,b.maxY-hero.maxY-15)
        pane(recent)
        recentRows(EdgeSummary(controller,card:nil,content:.sessions),recent.insetBy(dx:18,dy:17))
        let mix=r(limits.minX,recent.minY,right,recent.height)
        pane(mix)
        label(tr("今日用量分布","Today's activity"),r(mix.minX+18,mix.minY+16,right-35,24),13,.semibold)
        let values=controller.services.cards.compactMap{card in amount(day,card).map{(card,$0)}}.sorted{$0.1>$1.1}
        let total=max(1,day.count(nil) ?? 0)
        if values.isEmpty {label(tr("暂无用量记录","No usage today"),mix,12,.medium,muted,.center)}
        for (i,(card,n)) in values.prefix(max(1,Int((mix.height-52)/43))).enumerated() {
            let row=r(mix.minX+18,mix.minY+45+CGFloat(i)*43,right-36,43)
            edgeIcon(card,in:r(row.minX,row.minY+6,17,17))
            label(card.name,r(row.minX+26,row.minY+4,row.width-108,21),12,.medium)
            label(edgeNumber(n),r(row.maxX-84,row.minY+4,84,21),12,.medium,sub,.right,true)
            let width=row.width-26
            fill(r(row.minX+26,row.minY+29,width,4),wash,2)
            if n>0 {fill(r(row.minX+26,row.minY+29,max(3,width*CGFloat(n)/CGFloat(total)),4),accent(card),2)}
            tap(row){[unowned self] in choose(card,span:.today)}
        }
    }
}
