import AppKit

// The strip stays under the pointer while the selected service opens beside
// it. Both surfaces share a single window and one backing image.
struct EdgeLayout {
    let size:NSSize,rail:NSRect,step:CGFloat,left:Bool
    let header:CGFloat,footer:CGFloat
    init(count:Int,available:CGFloat,fraction:CGFloat,left:Bool,detail:Bool) {
        self.left=left
        let rows=CGFloat(max(1,count))
        let tight=available<rows*55+227
        header=tight ? 42:58
        footer=tight ? 65:112
        step=min(75,floor((available-header-footer-66)/rows))
        let height=header+rows*step+footer
        let total=height+66
        let width:CGFloat=detail ? 392:70
        let h=detail ? max(total,min(382,available)):total
        size=NSSize(width:width,height:h)
        rail=r(left ? 0:width-70,((h-total)*(1-fraction)).rounded()+17,70,height)
    }
    var arrow:NSRect {r(rail.midX-21,rail.maxY-34,42,26)}
    var button:NSRect {r(rail.midX-18,rail.maxY+10,36,36)}
    func cell(_ i:Int)->NSRect {r(rail.minX,rail.minY+header+CGFloat(i)*step,70,step)}
    func detail(at i:Int,height:CGFloat)->NSRect {
        let y=min(size.height-height,max(0,cell(i).midY-height/2))
        return r(left ? 88:0,y.rounded(),304,height)
    }
}

extension IslandView {
    var edgeArrow:NSRect {
        let p=controller.presentation
        if p.expanded {return p.dock.arrow}
        return .zero
    }
    func accent(_ item:ServiceCard?)->NSColor {
        switch item {
        case .native(.openAI):return rgb(0x71D8CB)
        case .native(.claude):return rgb(0xFFA779)
        case .native(.gemini),.provider(.deepseek),.provider(.doubao):return rgb(0x78ABFF)
        case .provider(.minimax):return rgb(0xFF91A9)
        case .provider(.qwen),.provider(.glm):return rgb(0xB09AFF)
        case .provider(.kimi),.provider(.grok):return rgb(0xE2EFFF)
        default:return mint
        }
    }
    func edgeIcon(_ card:ServiceCard?,in box:NSRect) {
        switch card {
        case .native(let a):logo(a,box.minX,box.minY,box.width)
        case .provider(let id):providerLogo(id,box.minX,box.minY,box.width)
        case nil:orbitMark(box)
        }
    }
    private func edgeGlass(_ box:NSRect,_ radius:CGFloat,tail:CGFloat?=nil,attached:Bool=false) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let left=controller.presentation.left
        let path=CGMutablePath()
        if attached {
            // A thin curved join at the screen boundary leaves the inner
            // corners rounded. Mirror it when dragged to the other edge.
            let outer=left ? box.minX-1:box.maxX+1
            let dir:CGFloat=left ? 1:-1
            let near=left ? box.maxX-0.5:box.minX+0.5
            let t=box.minY,b=box.maxY,k=radius*0.55
            path.move(to:.init(x:outer,y:t-17))
            path.addQuadCurve(to:.init(x:outer+dir*17,y:t),control:.init(x:outer,y:t))
            path.addLine(to:.init(x:near-dir*radius,y:t))
            path.addCurve(to:.init(x:near,y:t+radius),control1:.init(x:near-dir*(radius-k),y:t),control2:.init(x:near,y:t+radius-k))
            path.addLine(to:.init(x:near,y:b-radius))
            path.addCurve(to:.init(x:near-dir*radius,y:b),control1:.init(x:near,y:b-radius+k),control2:.init(x:near-dir*(radius-k),y:b))
            path.addLine(to:.init(x:outer+dir*17,y:b))
            path.addQuadCurve(to:.init(x:outer,y:b+17),control:.init(x:outer,y:b))
            path.closeSubpath()
        } else if let tail {
            // Trace the inward edge with a small curved pointer to the ring.
            let k:CGFloat=0.5523*radius
            let a=left ? box.maxX:box.minX,b=left ? box.minX:box.maxX
            let t=box.minY+0.5,d=box.maxY-0.5
            let dir:CGFloat=left ? -1:1,rr=dir*radius,kk=dir*k
            let y=max(t+radius+13,min(d-radius-13,tail))
            path.move(to:.init(x:a+rr,y:t))
            func line(_ x:CGFloat,_ y:CGFloat){path.addLine(to:.init(x:x,y:y))}
            func curve(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat,_ e:CGFloat,_ f:CGFloat) {
                path.addCurve(to:.init(x:e,y:f),control1:.init(x:x,y:y),control2:.init(x:u,y:v))
            }
            line(b-rr,t);curve(b-rr+kk,t,b,t+radius-k,b,t+radius)
            line(b,y-13);curve(b,y-5,b+dir*6,y-2,b+dir*10,y)
            curve(b+dir*6,y+2,b,y+5,b,y+13);line(b,d-radius)
            curve(b,d-radius+k,b-rr+kk,d,b-rr,d)
            line(a+rr,d);curve(a+rr-kk,d,a,d-radius+k,a,d-radius)
            line(a,t+radius);curve(a,t+radius-k,a+rr-kk,t,a+rr,t)
            path.closeSubpath()
        } else {
            path.addRoundedRect(in:box.insetBy(dx:0.5,dy:0.5),cornerWidth:radius,cornerHeight:radius)
        }
        cg.saveGState();cg.addPath(path);cg.clip()
        cg.setFillColor(glassInk.cgColor);cg.fill(bounds)
        cg.addPath(path);cg.setLineWidth(1.3);cg.setStrokeColor(rgb(0xFFFFFF,0.28).cgColor);cg.strokePath()
        cg.restoreGState()
    }
    private func edgeRing(_ item:ServiceCard?,center:NSPoint,radius:CGFloat,remaining:Double?) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let ink=remaining.map{$0==0 ? rgb(0xFF6978):$0<=10 ? gold:accent(item)} ?? muted
        cg.saveGState()
        cg.setLineWidth(radius>=18 ? 3.6:2.6);cg.setLineCap(.round)
        cg.setStrokeColor(rgb(0xFFFFFF,0.14).cgColor)
        cg.strokeEllipse(in:r(center.x-radius,center.y-radius,radius*2,radius*2))
        if let remaining {
            cg.setStrokeColor(ink.cgColor)
            let ratio=remaining==0 ? 1:max(0.01,min(1,remaining/100))
            cg.addArc(center:center,radius:radius,startAngle: -.pi/2,
                      endAngle: -.pi/2+CGFloat(ratio)*2 * .pi,clockwise:false)
            cg.strokePath()
        }
        cg.restoreGState()
        let size=(radius*1.1).rounded()
        let box=r(center.x-size/2,center.y-size/2,size,size)
        if remaining==0 {symbol("exclamationmark",box,ink,size*0.79,.bold)}
        else {edgeIcon(item,in:box)}
    }
    func edgeNumber(_ n:Int?)->String {
        guard let n else {return "—"}
        for (limit,unit) in [(1_000_000_000,"B"),(1_000_000,"M"),(1_000,"K")] where n>=limit {
            return String(format:"%.1f",Double(n)/Double(limit))+unit
        }
        return String(n)
    }
    private func edgeCaption(_ value:(left:Double,reset:Date?)?)->String {
        guard let value else {return "—"}
        if value.left==0 {return value.reset.map(shortRemaining) ?? tr("已用完","Limit")}
        return Self.edgePercent(value.left)
    }
    func edgeDock() {
        let p=controller.presentation
        let cards=p.edgeCards,arrow=edgeArrow
        if p.expanded {
            drawRail(p.dock,cards)
        } else {
            let box=bounds.insetBy(dx:0,dy:16)
            edgeGlass(box,20,attached:true)
            let item=cards.first,rate=item.flatMap{controller.liveText($0)}
            let limit=item.flatMap{p.fiveHour($0) ?? p.weekly($0) ?? p.otherLimit($0)}
            let x=w/2,ringY=box.midY-(rate==nil ? 9:18)
            edgeRing(item,center:.init(x:x,y:ringY),radius:p.hovering ? 21:18,remaining:limit?.left)
            let caption=limit==nil ? item.flatMap{controller.balance($0)} ?? "—":edgeCaption(limit)
            label(item==nil ? "Orbit":caption,r(2,ringY+(p.hovering ? 23:20),w-4,17),10.5,.semibold,
                  limit?.left==0 ? rgb(0xFF8894):sub,.center,true)
            if let rate {rateLabel(rate,r(2,box.maxY-20,w-4,16),9.5)}
            tap(bounds){[unowned self] in controller.presentation.toggleList()}
        }
        if !arrow.isEmpty {
            fill(arrow,wash,12,rule)
            let inward=p.left != companionRail
            symbol(inward ? "chevron.right":"chevron.left",arrow,mint,11,.semibold)
            tap(arrow){[unowned self] in
                if companionRail {controller.show(.mini);controller.presentation.toggleList();return}
                deskChoice=controller.presentation.selection ?? controller.presentation.edgeCards.first
                controller.show(.desk)
                revealChoice()
            }
        }
    }
    func paintRailRate(_ box:NSRect) {
        let rate=controller.liveText()
        let tall=box.height>42
        if tall || rate==nil {
            let name=tr("进行中","Active")+"  "+String(controller.runningCount)
            let y=rate == nil ? box.midY-9:box.minY+5
            label(name,r(box.minX,y,box.width,18),10,.semibold,sub,.center)
        }
        guard let rate else {return}
        if tall {
            let value=rate.components(separatedBy:" ")
            label(value.last ?? "tok/s",r(box.minX,box.minY+28,box.width,14),9.5,.semibold,muted,.center)
            label(value.first ?? "",r(box.minX,box.minY+42,box.width,19),13,.bold,mint,.center,true)
        } else {rateLabel(rate,box,9)}
    }
    private func drawRail(_ dock:EdgeLayout,_ cards:[ServiceCard]) {
        let p=controller.presentation,rail=dock.rail
        let today=controller.usage(.today).count(nil)
        let x=rail.minX
        edgeGlass(rail,22,attached:true)
        func stat(_ name:String,_ value:String,_ y:CGFloat) {
            label(name,r(x+2,y,66,14),9.5,.semibold,muted,.center)
            label(value,r(x+2,y+14,66,18),13,.bold,text,.center,true)
        }
        stat(tr("今日","TODAY"),edgeNumber(today),rail.minY+(dock.header-31)/2)
        tap(r(x,rail.minY,70,dock.header)){[unowned self] in controller.presentation.toggleList()}
        let selected=p.selection
        if cards.isEmpty {
            orbitMark(r(x+23,dock.cell(0).midY-20,24,24))
            label(tr("待机","Idle"),r(x,dock.cell(0).midY+6,70,18),11,.medium,muted,.center)
        }
        for (index,item) in cards.enumerated() {
            let row=dock.cell(index)
            let isSelected=selected==item
            if isSelected {fill(row.insetBy(dx:5,dy:1),accent(item).withAlphaComponent(0.12),15)}
            let session=p.fiveHour(item)
            let limit=session ?? p.weekly(item) ?? p.otherLimit(item)
            let tiny=dock.step<47
            let radius=min(19,floor((dock.step-(tiny ? 9:26))/2))
            edgeRing(item,center:.init(x:rail.midX,y:row.midY-(tiny ? 0:9)),radius:radius,remaining:limit?.left)
            if !tiny {
                let weekly=session==nil && p.weekly(item) != nil
                let caption=controller.balance(item).flatMap{limit==nil ? $0:nil} ?? ((weekly && limit?.left != 0 ? tr("周 ","W "):"")+edgeCaption(limit))
                label(caption,r(x+2,row.midY+radius-5,66,17),caption.count>5 ? 10.5:12.5,.bold,
                      limit?.left==0 ? rgb(0xFF8995):isSelected ? accent(item):text,.center,true)
            }
            edgeCells.append((row,item))
            tap(row){[unowned self] in controller.openClient(item)}
        }
        let bottom=rail.maxY-dock.footer
        fill(r(x+14,bottom+3,42,0.6),rule)
        railRateBox=r(x+2,bottom+4,66,dock.footer-40)
        edgeGlass(dock.button,18)
        orbitShortcut(dock.button.insetBy(dx:6,dy:6))
        if let selected,let idx=cards.firstIndex(of:selected) {edgeDetail(selected,dock,idx)}
    }
}

extension IslandView {
    func edgeAge(_ date:Date)->String {
        let mins=Int(max(0,-date.timeIntervalSinceNow)/60)
        if mins<1 {return tr("刚刚","Just now")}
        if mins<60 {return tr("\(mins) 分钟前","\(mins)m ago")}
        if mins<1440 {return tr("\(mins/60) 小时前","\(mins/60)h ago")}
        return tr("\(mins/1440) 天前","\(mins/1440)d ago")
    }
    func edgeDetail(_ item:ServiceCard,_ dock:EdgeLayout,_ index:Int) {
        let data=EdgeSummary(controller,card:item,extras:true)
        let ink=accent(item)
        let count=max(1,data.sessions.count)
        let quotas:CGFloat=data.limits.isEmpty ? 0:65
        let box=dock.detail(at:index,height:data.cardHeight)
        let x=box.minX+16,b=box.width-32
        var y=box.minY+14
        edgeGlass(box.insetBy(dx:0.5,dy:0),19,tail:dock.cell(index).midY-9)
        edgeIcon(item,in:r(x,y,21,21))
        label(item.name,r(x+29,y-1,b-141,23),15,.semibold)
        tap(r(x-3,y-3,130,27)){[unowned self] in controller.openClient(item)}
        if let plan=controller.balance(item) ?? data.plan {label(plan,r(x+b-111,y,84,21),11,.semibold,ink,.right)}
        let close=r(x+b-21,y,22,22)
        symbol("xmark",close,muted,10,.semibold)
        tap(close.insetBy(dx:-4,dy:-4)){[unowned self] in controller.presentation.selectEdge(nil)}
        let subtitle=controller.contextText(item) ?? data.updated.map{tr("更新于 ","Updated ")+edgeAge($0)} ?? tr("本机记录","Local activity")
        label(subtitle,r(x,y+24,b-95,16),11,.medium,muted)
        if let speed=controller.liveText(item) {
            rateLabel(speed,r(x+b-94,y+24,94,16),11,.right)
        }
        y=box.minY+65
        if !data.limits.isEmpty {
            let width=data.limits.count>1 ? (b-14)/2:b
            for (i,q) in data.limits.prefix(2).enumerated() {
                let xx=x+CGFloat(i)*(width+14)
                let color=q.left==0 ? rgb(0xFF8495):q.left<=10 ? gold:ink
                label(q.title,r(xx,y,width-48,17),11.5,.medium,sub)
                label(Self.edgePercent(q.left),r(xx+width-49,y,49,17),12,.semibold,
                      q.left<=10 ? color:text,.right,true)
                fill(r(xx,y+23,width,5),rgb(0xB4D3E5,0.12),2.5)
                if q.left>0 {fill(r(xx,y+23,max(3,width*CGFloat(min(100,q.left)/100)),5),color,2.5)}
                if let reset=q.reset {
                    label(tr("重置 ","Reset ")+shortRemaining(reset),r(xx,y+32,width,18),10.5,.medium,muted,.left,true)
                }
            }
            y+=quotas
        }
        fill(r(x,y,b,0.7),rule)
        label(tr("最近任务","Recent tasks"),r(x,y+7,134,21),12,.semibold)
        label(tr("\(data.active) 个进行中","\(data.active) running"),r(x+136,y+7,b-136,21),11,.medium,data.active>0 ? ink:muted,.right,true)
        tap(r(x,y,b,34+CGFloat(count)*40)){[unowned self] in controller.show(.tasks)}
        y+=34
        if data.sessions.isEmpty {
            label(tr("尚无可读取的任务","No recorded tasks"),r(x,y,b,30),12,.medium,muted)
            y+=40
        }
        for task in data.sessions {
            symbol(task.symbol,r(x,y+1,14,15),task.symbol=="exclamationmark.circle" ? gold:task.running ? ink:muted,11)
            label(task.title,r(x+20,y,b-95,17),12,.medium)
            label(edgeNumber(task.tokens),r(x+b-73,y,73,17),12,.semibold,sub,.right,true)
            let when=task.running ? tr("开始于 ","Started ")+hm(task.time):edgeAge(task.time)
            label(when,r(x+20,y+17,b-130,15),10.5,.regular,muted)
            if let speed=task.rate {label(speed+" tok/s",r(x+b-108,y+17,108,15),10.5,.medium,muted,.right,true)}
            y+=40
        }
        if let cache=data.cache {
            label(tr("本月缓存命中率","Cache hits this month"),r(x,y,b-110,20),11,.medium,sub)
            label(cache,r(x+b-110,y,110,20),11,.semibold,ink,.right,true)
            y+=23
        }
        for (i,n) in [data.today,data.month].enumerated() {
            let cell=r(x+CGFloat(i)*(b+8)/2,y+5,(b-8)/2,56)
            fill(cell,rgb(0xD5EAFF,0.08),11)
            label(i==0 ? tr("今日 Token","Today"):tr("本月 Token","This month"),
                  r(cell.minX+12,cell.minY+7,cell.width-20,16),10.5,.medium,sub)
            label(edgeNumber(n),r(cell.minX+12,cell.minY+23,cell.width-20,24),17,.semibold,text,.left,true)
            tap(cell){[unowned self] in
                controller.selectSpan(i==0 ? .today:.month)
                controller.show(.tokens)
                switch item {
                case .native(let a):controller.selectAgent(a)
                case .provider(let id):controller.selectProvider(id)
                }
            }
        }
    }
}
