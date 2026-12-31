import AppKit

struct Plot {
    let box:NSRect, series:TokenSeries, color:NSColor
    let ceiling:Int, shown:Int
    func point(_ i:Int)->CGPoint {
        let n=series.values.count
        let x=n>1 ? box.minX+box.width*CGFloat(i)/CGFloat(n-1):box.midX
        return CGPoint(x:x,y:box.maxY-box.height*CGFloat(series.values[i])/CGFloat(ceiling))
    }
    func time(_ i:Int,year:Bool=false)->String {
        let d=Calendar.current.dateComponents([.hour,.day,.month,.year],from:series.dates[i])
        switch series.unit {
        case .hour:return String(format:"%02d:00",d.hour!)
        case .month:return year || series.dates.count>12 ? "\(d.year!)/\(d.month!)":tr("\(d.month!) 月","\(d.month!)/\(String(d.year!).suffix(2))")
        default:return "\(d.month!)/\(d.day!)"
        }
    }
}

// Hover redraws a small transparent overlay only when the nearest sample changes.
final class ChartProbe:NSView {
    unowned let canvas:IslandView
    private var selected:Int?
    private var highlight:CALayer?
    override var isFlipped:Bool {true}
    init(_ view:IslandView) {
        canvas=view
        super.init(frame:.zero)
        wantsLayer=true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self))
    }
    required init?(coder:NSCoder){fatalError()}
    func reset(){selected=nil;needsDisplay=true}
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseExited(with event:NSEvent) {reset()}
    override func mouseMoved(with event:NSEvent) {
        guard let plot=canvas.chart else {return}
        let x=canvas.convert(event.locationInWindow,from:nil).x
        let u=max(0,min(1,(x-plot.box.minX)/plot.box.width))
        let i=Int((u*CGFloat(plot.series.values.count-1)).rounded())
        if i>=plot.shown {if selected != nil {reset()};return}
        if i != selected {selected=i;needsDisplay=true}
    }
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {
        guard let plot=canvas.chart,let i=selected,i<plot.shown else {
            highlight?.removeFromSuperlayer();highlight=nil
            return
        }
        let point=convert(plot.point(i),from:canvas)
        let strip=r(min(max(0,point.x-83),bounds.width-166),0,166,bounds.height)
        highlight=canvas.patch(highlight,strip,in:self) {self.drawSelection(plot,i,point)}
    }
    private func drawSelection(_ plot:Plot,_ i:Int,_ point:CGPoint) {
        canvas.fill(r(point.x-0.5,12,1,plot.box.height),rgb(0xFFFFFF,0.42))
        canvas.marker(point,plot.color)
        let y=point.y<52 ? point.y+16:point.y-40
        let box=r(min(max(0,point.x-81),bounds.width-162),y,162,28)
        canvas.fill(box,rgb(0x10151F,0.96),8,canvas.rule)
        canvas.label(plot.time(i,year:true)+"  ·  "+exact(plot.series.values[i]),box,11.5,.medium,.white,.center,true)
    }
}

extension IslandView {
    private func tint(_ a:Agent?)->NSColor {
        switch a {
        case .gemini:return rgb(0x99BCFF)
        case .claude:return rgb(0xFFB88C)
        default:return mint
        }
    }
    func marker(_ p:CGPoint,_ color:NSColor) {
        fill(r(p.x-7,p.y-7,14,14),color.withAlphaComponent(0.15),7)
        fill(r(p.x-3.5,p.y-3.5,7,7),color,3.5)
        fill(r(p.x-1.8,p.y-1.8,3.6,3.6),.white,1.8)
    }
    private func curve(_ data:[CGPoint],_ color:NSColor,baseline:CGFloat,small:Bool) {
        guard let first=data.first,let last=data.last,let cg=NSGraphicsContext.current?.cgContext else {return}
        guard data.count>1 else {marker(first,color);return}
        let path=CGMutablePath()
        path.move(to:first)
        for i in 1..<data.count {
            let a=data[i-1],b=data[i],dx=(b.x-a.x)*0.4
            path.addCurve(to:b,control1:CGPoint(x:a.x+dx,y:a.y),control2:CGPoint(x:b.x-dx,y:b.y))
        }
        let area=CGMutablePath()
        area.addPath(path);area.addLine(to:CGPoint(x:last.x,y:baseline));area.addLine(to:CGPoint(x:first.x,y:baseline));area.closeSubpath()
        cg.saveGState()
        cg.addPath(area);cg.clip()
        let upper=data.map(\.y).min() ?? baseline
        if upper<baseline {
            gradient(cg,[color.withAlphaComponent(0.24),color.withAlphaComponent(0.08),.clear],
                     [0,0.6,1],CGPoint(x:first.x,y:upper),CGPoint(x:first.x,y:baseline))
        }
        cg.restoreGState()
        cg.saveGState()
        cg.setLineWidth(small ? 1.3:1.75)
        cg.setLineJoin(.round);cg.setLineCap(.round)
        cg.setShadow(offset:.zero,blur:small ? 4:7,color:color.withAlphaComponent(0.68).cgColor)
        cg.addPath(path);cg.setStrokeColor(color.cgColor);cg.strokePath()
        cg.restoreGState()
        cg.saveGState()
        cg.addPath(path);cg.setLineWidth(small ? 0.6:0.85);cg.replacePathWithStrokedPath();cg.clip()
        gradient(cg,[.clear,rgb(0xFFFFFF,0.78),.clear,rgb(0xFFFFFF,0.73)],[0,0.35,0.63,1],first,last)
        cg.restoreGState()
        if small {fill(r(last.x-2,last.y-2,4,4),color,2)}
        else {marker(last,color)}
    }
    func spark(_ values:[Int],in rect:NSRect,color:NSColor) {
        let cap=CGFloat(max(1,values.max() ?? 1))
        let data=values.enumerated().map { i,n in
            CGPoint(x:rect.minX+rect.width*CGFloat(i)/CGFloat(max(1,values.count-1)),y:rect.maxY-rect.height*CGFloat(n)/cap)
        }
        curve(data,color,baseline:rect.maxY,small:true)
    }
    private func scaleName(_ n:Int)->String {
        if n==0 {return "0"}
        for (limit,unit) in [(1_000_000_000,"B"),(1_000_000,"M"),(1_000,"K")] where n>=limit {
            return String(format:n%limit==0 ? "%.0f":"%.1f",Double(n)/Double(limit))+unit
        }
        return "\(n)"
    }
    func tokens() {
        let a=controller.filter,span=controller.span
        let series=controller.book.series(span,agent:a)
        let value=series.count(a)
        let y=top+17
        let waiting=controller.pendingAccount && (a==nil || a == .openAI)
        let busy=waiting || (controller.tokensBusy && !(a == .openAI && series.profile != nil))
        var source=tr("本机记录","Local records")
        if a == .gemini {source=controller.basis.rawValue}
        else if waiting {source=tr("正在同步 Codex","Syncing Codex")}
        else if let profile=series.profile {
            source=a==nil ? tr("含 Codex 账户","Includes Codex profile"):tr("Codex 账户","Codex profile")
            if let date=profile.latest {
                let d=Calendar.current.dateComponents([.month,.day],from:date)
                source+=tr(" · 最近记录 "," · Last record ")+"\(d.month!)/\(d.day!)"
            }
        }
        let caption=(a?.rawValue ?? tr("全部 Agent","All agents"))+"  ·  "+source
        setAccessibilityLabel(span.label+" · "+caption+" · "+(busy ? "…":exact(value))+" tokens")
        if a == .gemini {
            label("Gemini",r(49,y,58,21),12,.medium,sub)
            let picker=r(106,y-2,210,25)
            fill(picker,wash,9)
            for (i,b) in GeminiBasis.allCases.enumerated() {
                let box=r(picker.minX+2+CGFloat(i)*69,picker.minY+2,68,21)
                let selected=b==controller.basis
                if selected {fill(box,tint(.gemini).withAlphaComponent(0.18),7,rule)}
                label(b.rawValue,box,11.5,.medium,selected ? text:sub,.center)
                tap(box){[unowned self] in controller.selectBasis(b)}
            }
        } else {label(caption,r(49,y,w-450,21),12,.medium,sub)}
        label(busy ? "…":exact(value),r(47,y+17,w-443,53),36,.medium,text,.left,true)
        let tabs=r(w-393,y+13,345,33)
        fill(tabs,wash,12)
        for (i,s) in TokenSpan.allCases.enumerated() {
            let box=r(tabs.minX+3+CGFloat(i)*67.8,tabs.minY+3,67.8,27)
            if s==span {fill(box,rgb(0xFFFFFF,0.145),9,rule)}
            label(s.label,box,12,.medium,s==span ? text:sub,.center)
            tap(box){[unowned self] in controller.selectSpan(s)}
        }
        let divide=w-269
        fill(r(divide,y+82,0.75,176),rule)
        let plotBox=r(96,y+96,divide-130,138)
        if !busy,value != nil,series.shown>0 {
            let peak=max(1,series.values.max() ?? 0)
            let magnitude=pow(10.0,floor(log10(Double(peak))))
            let ceiling=max(2,Int(ceil(Double(peak)/magnitude*2)*magnitude/2))
            let shown=series.shown
            let plot=Plot(box:plotBox,series:series,color:tint(a),ceiling:ceiling,shown:shown)
            chart=plot
            for i in 0...2 {
                let cy=plotBox.maxY-CGFloat(i)*plotBox.height/2
                label(scaleName(ceiling*i/2),r(38,cy-10,46,20),10.5,.medium,muted,.right,true)
                fill(r(plotBox.minX,cy,plotBox.width,0.65),i==0 ? rule:wash)
            }
            let n=series.values.count,steps=min(n-1,span == .week ? 6:4)
            for i in 0...steps {
                let idx=Int((Double(n-1)*Double(i)/Double(max(steps,1))).rounded())
                label(plot.time(idx),r(plot.point(idx).x-30,plotBox.maxY+10,60,21),10.5,.regular,muted,.center,true)
            }
            curve((0..<shown).map(plot.point),plot.color,baseline:plotBox.maxY,small:false)
        } else {
            symbol("chart.xyaxis.line",r((divide+39)/2-14,plotBox.midY-24,28,25),muted,20)
            let missing=value==nil ? tr("暂未读到 Token 记录","No token counts available"):tr("暂无分日记录","No daily records in this range")
            label(busy ? tr("正在读取用量…","Reading usage…"):missing,r(47,plotBox.midY+9,divide-55,28),13,.medium,sub,.center)
        }
        let x=divide+18,width=w-x-39
        let agents:[Agent?]=[nil]+Agent.allCases
        for (i,item) in agents.enumerated() {
            let row=r(x,y+78+CGFloat(i)*43,width,38)
            let selected=a==item
            if selected {fill(row,wash,11,rule)}
            if let item {logo(item,x+11,row.midY-8,16)}
            else {symbol("square.grid.2x2",r(x+9,row.midY-10,20,20),mint,13)}
            label(item?.rawValue ?? tr("全部","All"),r(x+35,row.minY,78,38),13,selected ? .semibold:.medium,selected ? text:sub)
            let n=series.count(item)
            let reading=controller.pendingAccount && (item==nil || item == .openAI)
            label(reading ? "…":million(n),r(row.maxX-106,row.minY,94,38),13,.medium,n==nil ? muted:selected ? tint(item):text,.right,true)
            tap(row){[unowned self] in controller.selectAgent(item)}
        }
        let note:String
        if series.profile?.partial==true {note=tr("账户分日记录不完整","Partial daily records")}
        else if controller.book.incomplete {note=tr("部分记录未能读取","Some files unavailable")}
        else if series.totals.count<Agent.allCases.count {note=tr("—  表示没有可读记录","—  No readable counts")}
        else {return}
        label(note,r(x+11,y+249,width,20),10.5,.regular,muted)
    }
}
