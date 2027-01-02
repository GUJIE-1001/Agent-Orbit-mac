import AppKit

// Calendar cells run Monday through Sunday. Leave unused slots blank
// before the first day and after the last so each hover maps to one date.
struct HeatGrid {
    let area:NSRect,step:CGFloat,gap:CGFloat
    let rows:Int,columns:Int,offset:Int
    let weekly:Bool,key:Bool
    init(_ series:TokenSeries,in box:NSRect) {
        let n=series.dates.count
        weekly=series.unit == .day && n>31
        rows=weekly ? 7:max(1,(n+34)/35)
        offset=weekly ? (Calendar.current.component(.weekday,from:series.dates[0])+5)%7:0
        columns=max(1,(n+offset+rows-1)/rows)
        let left:CGFloat=weekly && box.height>=75 ? 28:0
        let width=(box.width-left)/CGFloat(columns)
        let height=(box.height-19)/CGFloat(rows)
        step=max(1,min(weekly ? 17:26,width,height))
        gap=min(3,step*0.19)
        let w=step*CGFloat(columns),h=step*CGFloat(rows)
        key=box.height-h>=46
        area=r(box.midX+(left-w)/2,box.midY-h/2-(key ? 22:9),w,h)
    }
    func cell(_ i:Int)->NSRect {
        let slot=offset+i
        return r(area.minX+CGFloat(slot/rows)*step+gap/2,area.minY+CGFloat(slot%rows)*step+gap/2,step-gap,step-gap)
    }
    func column(for i:Int)->Int {(offset+i)/rows}
    func index(_ p:CGPoint)->Int? {
        guard area.contains(p) else {return nil}
        let column=Int((p.x-area.minX)/step),row=Int((p.y-area.minY)/step)
        return column*rows+row-offset
    }
}

// 3D Isometric Voxel Tower Grid for Skyline mode (inspired by oblique architectural token skylines).
// Supports 7-row weekly calendar cities (>28 days), 2-row compact blocks, and single-row skylines.
struct SkylineGrid {
    let area:NSRect
    let rows:Int,columns:Int,offset:Int,weekly:Bool
    let origin:CGPoint
    let ux:CGFloat,uy:CGFloat // column step (sweeping down-right)
    let vx:CGFloat,vy:CGFloat // row step (projecting toward front-left viewer)
    let maxHeight:CGFloat
    let peak:Int
    private let values:[Int]

    init(_ series:TokenSeries,in box:NSRect) {
        area=box
        values=series.values
        peak=max(1,series.values.max() ?? 1)
        let n=max(1,series.values.count)
        weekly=series.unit == .day && n>28
        if weekly {
            rows=7
            offset=(Calendar.current.component(.weekday,from:series.dates[0])+5)%7
            columns=max(1,(n+offset+rows-1)/rows)
        } else if n>12 {
            rows=2;offset=0;columns=(n+1)/2
        } else {
            rows=1;offset=0;columns=n
        }
        // Oblique isometric camera basis matching an elevated front-3/4 architectural perspective.
        let labelBand:CGFloat=20
        let usableW=max(40,box.width-14)
        let usableH=max(40,box.height-labelBand-8)
        let towerFraction:CGFloat=weekly ? 0.44:0.56
        let baseHBudget=max(24,usableH*(1-towerFraction))
        // Relative basis ratios: col vector (1, 0.145), row depth vector (-0.82 * depthRatio, 0.48 * depthRatio)
        let depthRatio:CGFloat=weekly ? 1.12:rows==2 ? 1.4:0.9
        let normW=CGFloat(columns)+CGFloat(rows)*0.82*depthRatio+0.6
        let normBaseH=CGFloat(columns)*0.145+CGFloat(rows)*0.48*depthRatio+0.6
        let unit=min(usableW/max(1,normW),baseHBudget/max(0.5,normBaseH),weekly ? 16:42)
        ux=unit
        uy=unit*0.145
        vx = -unit*0.82*depthRatio
        vy=unit*0.48*depthRatio
        let baseW=CGFloat(columns)*ux+CGFloat(rows)*abs(vx)
        let baseH=CGFloat(columns)*uy+CGFloat(rows)*vy
        maxHeight=max(18,usableH-baseH-6)
        // Center horizontally and sit baseplate comfortably above bottom labels.
        let leftMost=CGFloat(rows)*vx // negative
        let x0=box.midX-baseW/2-leftMost
        let y0=box.maxY-labelBand-baseH-2
        origin=CGPoint(x:x0,y:y0)
    }

    func coords(_ i:Int)->(col:Int,row:Int) {
        let slot=offset+i
        return (slot/rows,slot%rows)
    }
    func baseCenter(col:Int,row:Int)->CGPoint {
        CGPoint(x:origin.x+(CGFloat(col)+0.5)*ux+(CGFloat(row)+0.5)*vx,
                y:origin.y+(CGFloat(col)+0.5)*uy+(CGFloat(row)+0.5)*vy)
    }
    func height(for i:Int)->CGFloat {
        guard values.indices.contains(i) else {return 2}
        let v=values[i]
        guard v>0 else {return 2.0}
        let ratio=min(1.0,Double(v)/Double(peak))
        return max(4.0,CGFloat(pow(ratio,0.78))*maxHeight)
    }
    func ratio(for i:Int)->Double {
        guard values.indices.contains(i),values[i]>0 else {return 0}
        return min(1.0,Double(values[i])/Double(peak))
    }
    func topDiamond(_ i:Int)->[CGPoint] {
        let (c,r)=coords(i)
        let base=baseCenter(col:c,row:r)
        let h=height(for:i)
        let duX=ux*0.41,duY=uy*0.41
        let dvX=vx*0.41,dvY=vy*0.41
        let tx=base.x,ty=base.y-h
        // Top-back, top-right, bottom-front, top-left
        return [
            CGPoint(x:tx-duX-dvX,y:ty-duY-dvY),
            CGPoint(x:tx+duX-dvX,y:ty+duY-dvY),
            CGPoint(x:tx+duX+dvX,y:ty+duY+dvY),
            CGPoint(x:tx-duX+dvX,y:ty-duY+dvY)
        ]
    }
    func topCenter(_ i:Int)->CGPoint {
        let (c,r)=coords(i)
        let base=baseCenter(col:c,row:r)
        return CGPoint(x:base.x,y:base.y-height(for:i))
    }
    // Back-to-front painter's order (ascending row, then ascending column)
    func drawOrder(shown:Int)->[Int] {
        let count=min(shown,values.count)
        return (0..<count).sorted { a,b in
            let ca=coords(a),cb=coords(b)
            if ca.row != cb.row {return ca.row<cb.row}
            return ca.col<cb.col
        }
    }
    func index(_ p:CGPoint,shown:Int)->Int? {
        guard area.contains(p) else {return nil}
        let order=drawOrder(shown:shown)
        for i in order.reversed() {
            let top=topDiamond(i)
            let h=height(for:i)
            // Bounding box of the 3D tower silhouette (top diamond + extruded front faces)
            let minX=min(top[0].x,top[3].x)-1.5
            let maxX=max(top[1].x,top[2].x)+1.5
            let minY=min(top[0].y,top[1].y)-1.5
            let maxY=max(top[2].y,top[3].y)+h+1.5
            if p.x>=minX && p.x<=maxX && p.y>=minY && p.y<=maxY {
                return i
            }
        }
        return nil
    }
}

struct Plot {
    let box:NSRect, series:TokenSeries, color:NSColor
    let ceiling:Int, shown:Int,style:UsageStyle
    let grid:HeatGrid?
    let skyline:SkylineGrid?
    init(box:NSRect,series:TokenSeries,color:NSColor,ceiling:Int,shown:Int,style:UsageStyle = .line) {
        self.box=box;self.series=series;self.color=color
        self.ceiling=ceiling;self.shown=shown;self.style=style
        grid=style == .heat ? HeatGrid(series,in:box):nil
        skyline=style == .skyline ? SkylineGrid(series,in:box):nil
    }
    func index(_ p:NSPoint)->Int {
        if let grid {
            guard let i=grid.index(p),series.values.indices.contains(i) else {return shown}
            return i
        }
        if let skyline {
            guard let i=skyline.index(p,shown:shown),series.values.indices.contains(i) else {return shown}
            return i
        }
        let x=max(0,min(1,(p.x-box.minX)/box.width))
        let count=series.values.count
        return style == .line ? Int((x*CGFloat(count-1)).rounded()):min(count-1,Int(x*CGFloat(count)))
    }
    func point(_ i:Int)->CGPoint {
        let n=series.values.count
        if let grid {let b=grid.cell(i);return .init(x:b.midX,y:b.midY)}
        if let skyline {return skyline.topCenter(i)}
        let x:CGFloat
        if style == .line {x=n>1 ? box.minX+box.width*CGFloat(i)/CGFloat(n-1):box.midX}
        else {x=box.minX+box.width*(CGFloat(i)+0.5)/CGFloat(n)}
        return CGPoint(x:x,y:box.maxY-box.height*CGFloat(series.values[i])/CGFloat(ceiling))
    }
    func time(_ i:Int,year:Bool=false)->String {
        let d=Calendar.current.dateComponents([.hour,.day,.month,.year],from:series.dates[i])
        switch series.unit {
        case .hour:return String(format:"%02d:00",d.hour!)
        case .month:return year || series.dates.count>12 ? "\(d.year!)/\(d.month!)":tr("\(d.month!) 月","\(d.month!)/\(String(d.year!).suffix(2))")
        default:
            if year && (style == .heat || style == .skyline) {return String(format:"%04d/%02d/%02d",d.year!,d.month!,d.day!)}
            return "\(d.month!)/\(d.day!)"
        }
    }
}

// Hover redraws a small transparent overlay only when the nearest sample changes.
final class ChartProbe:NSView {
    unowned let canvas:IslandView
    private var selected:Int?
    private var pointer:CGPoint?
    private var highlight:CALayer?
    override var isFlipped:Bool {true}
    init(_ view:IslandView) {
        canvas=view
        super.init(frame:.zero)
        wantsLayer=true
        layer?.zPosition=3
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self))
    }
    required init?(coder:NSCoder){fatalError()}
    func reset(){
        pointer=nil;selected=nil
        if canvas.focusedHeatColumn != nil {
            canvas.focusedHeatColumn=nil
            canvas.needsDisplay=true
        }
        needsDisplay=true
    }
    // An incoming usage sample can repaint the plot under a still pointer.
    // Re-resolve the cell so its readout remains visible and current.
    func sync(_ plot:Plot) {
        let area=plot.box.insetBy(dx:-10,dy:-12)
        if frame != area {frame=area;reset();return}
        guard let pointer else {return}
        let i=plot.index(pointer)
        if i>=plot.shown {reset();return}
        selected=i;needsDisplay=true
    }
    override func mouseEntered(with event:NSEvent) {mouseMoved(with:event)}
    override func mouseDown(with event:NSEvent) {
        if canvas.chart?.grid != nil || canvas.chart?.skyline != nil {mouseMoved(with:event)} else {super.mouseDown(with:event)}
    }
    override func mouseDragged(with event:NSEvent) {
        if canvas.chart?.grid != nil || canvas.chart?.skyline != nil {mouseMoved(with:event)} else {super.mouseDragged(with:event)}
    }
    override func mouseExited(with event:NSEvent) {reset()}
    override func mouseMoved(with event:NSEvent) {
        guard let plot=canvas.chart else {return}
        let point=canvas.convert(event.locationInWindow,from:nil)
        let i=plot.index(point)
        if i>=plot.shown {if selected != nil || canvas.focusedHeatColumn != nil {reset()};return}
        pointer=point
        if let grid=plot.grid,grid.weekly {
            let col=grid.column(for:i)
            if canvas.focusedHeatColumn != col {
                canvas.focusedHeatColumn=col
                canvas.needsDisplay=true
            }
        } else if canvas.focusedHeatColumn != nil {
            canvas.focusedHeatColumn=nil
            canvas.needsDisplay=true
        }
        if i != selected {selected=i;needsDisplay=true}
    }
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {
        guard let plot=canvas.chart,let i=selected,i<plot.shown else {
            highlight?.removeFromSuperlayer();highlight=nil
            return
        }
        let point=convert(plot.point(i),from:canvas)
        if let grid=plot.grid {
            let selected=convert(grid.cell(i),from:canvas)
            let width=min(232,bounds.width-4)
            let left=min(max(2,point.x-width/2),bounds.width-width-2)
            let y=point.y<bounds.midY ? min(bounds.height-29,selected.maxY+5):max(1,selected.minY-33)
            let tip=r(left,y,width,28)
            let patch=tip.union(selected).insetBy(dx:-1,dy:-1)
            highlight=canvas.patch(highlight,patch,in:self) {
                let outline=NSBezierPath(roundedRect:selected,xRadius:min(3,grid.step/5),yRadius:min(3,grid.step/5))
                (self.canvas.isLightTheme ? self.canvas.text:NSColor.white).setStroke();outline.lineWidth=1.5;outline.stroke()
                let known=plot.series.reported.isEmpty || plot.series.reported[i]
                let amount=known ? exact(plot.series.values[i])+" Token":tr("暂无记录","No record")
                self.canvas.fill(tip,self.canvas.tooltipBg,8,self.canvas.rule)
                self.canvas.label(plot.time(i,year:true)+"  ·  "+amount,tip,11.5,.medium,self.canvas.text,.center,true)
            }
        } else if let skyline=plot.skyline {
            let topPts=skyline.topDiamond(i).map{convert($0,from:canvas)}
            let minX=topPts.map(\.x).min() ?? point.x,maxX=topPts.map(\.x).max() ?? point.x
            let minY=topPts.map(\.y).min() ?? point.y,maxY=topPts.map(\.y).max() ?? point.y
            let capBox=r(minX-4,minY-4,maxX-minX+8,maxY-minY+8)
            let width=min(232,bounds.width-4)
            let left=min(max(2,point.x-width/2),bounds.width-width-2)
            let y=point.y<46 ? min(bounds.height-29,maxY+8):max(1,minY-34)
            let tip=r(left,y,width,28)
            let patch=tip.union(capBox).insetBy(dx:-2,dy:-2)
            highlight=canvas.patch(highlight,patch,in:self) {
                if let cg=NSGraphicsContext.current?.cgContext {
                    cg.saveGState()
                    cg.beginPath();cg.addLines(between:topPts);cg.closePath()
                    cg.setFillColor((self.canvas.isLightTheme ? rgb(0x2563EB,0.55):rgb(0xFFFFFF,0.90)).cgColor)
                    cg.fillPath()
                    cg.beginPath();cg.addLines(between:topPts);cg.closePath()
                    cg.setStrokeColor((self.canvas.isLightTheme ? rgb(0x0F172A,0.85):NSColor.white).cgColor)
                    cg.setLineWidth(1.4);cg.strokePath()
                    cg.restoreGState()
                }
                let known=plot.series.reported.isEmpty || plot.series.reported[i]
                let amount=known ? exact(plot.series.values[i])+" Token":tr("暂无记录","No record")
                self.canvas.fill(tip,self.canvas.tooltipBg,8,self.canvas.rule)
                self.canvas.label(plot.time(i,year:true)+"  ·  "+amount,tip,11.5,.medium,self.canvas.text,.center,true)
            }
        } else {
            let strip=r(min(max(0,point.x-83),bounds.width-166),0,166,bounds.height)
            highlight=canvas.patch(highlight,strip,in:self) {self.drawSelection(plot,i,point)}
        }
    }
    private func drawSelection(_ plot:Plot,_ i:Int,_ point:CGPoint) {
        let lineInk=canvas.isLightTheme ? rgb(0x0F172A,0.28):rgb(0xFFFFFF,0.42)
        canvas.fill(r(point.x-0.5,12,1,plot.box.height),lineInk)
        canvas.marker(point,plot.color)
        let y=point.y<52 ? point.y+16:point.y-40
        let box=r(min(max(0,point.x-81),bounds.width-162),y,162,28)
        canvas.fill(box,canvas.tooltipBg,8,canvas.rule)
        canvas.label(plot.time(i,year:true)+"  ·  "+exact(plot.series.values[i]),box,11.5,.medium,canvas.text,.center,true)
    }
}

extension IslandView {
    private func tint(_ a:Agent?)->NSColor {
        accent(a.map(ServiceCard.native))
    }
    func marker(_ p:CGPoint,_ color:NSColor) {
        let ring=isLightTheme ? NSColor.white:rgb(0x111214,0.85)
        fill(r(p.x-5,p.y-5,10,10),ring,5)
        fill(r(p.x-3.4,p.y-3.4,6.8,6.8),color,3.4)
    }
    // Crisp editorial Bezier line chart (Metricable / Wattbank style — zero neon glow).
    func curve(_ data:[CGPoint],_ color:NSColor,baseline:CGFloat,small:Bool) {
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
            gradient(cg,[color.withAlphaComponent(isLightTheme ? 0.16:0.20),color.withAlphaComponent(isLightTheme ? 0.03:0.05),.clear],
                     [0,0.62,1],CGPoint(x:first.x,y:upper),CGPoint(x:first.x,y:baseline))
        }
        cg.restoreGState()
        cg.saveGState()
        cg.setLineWidth(small ? 1.5:2.1)
        cg.setLineJoin(.round);cg.setLineCap(.round)
        cg.addPath(path);cg.setStrokeColor(color.cgColor);cg.strokePath()
        cg.restoreGState()
        if small {
            fill(r(last.x-2.2,last.y-2.2,4.4,4.4),color,2.2)
        } else {
            marker(last,color)
        }
    }
    func spark(_ values:[Int],in rect:NSRect,color:NSColor) {
        let cap=CGFloat(max(1,values.max() ?? 1))
        let data=values.enumerated().map { i,n in
            CGPoint(x:rect.minX+rect.width*CGFloat(i)/CGFloat(max(1,values.count-1)),y:rect.maxY-rect.height*CGFloat(n)/cap)
        }
        curve(data,color,baseline:rect.maxY,small:true)
    }
    func scaleName(_ n:Int)->String {
        if n==0 {return "0"}
        for (limit,unit) in [(1_000_000_000,"B"),(1_000_000,"M"),(1_000,"K")] where n>=limit {
            return String(format:n%limit==0 ? "%.0f":"%.1f",Double(n)/Double(limit))+unit
        }
        return "\(n)"
    }
    func tokens() {
        let a=controller.filter,span=controller.span
        let hub=controller.providers,selectedID=hub.chartFilter
        let series=controller.usage(span,filtered:true,daily:chartStyle == .heat || chartStyle == .skyline)
        let value=selectedID == nil ? series.count(a):selectedID.flatMap{series.providers[$0]?.tokens}
        let y=top+17
        let waiting=controller.pendingAccount && selectedID==nil && (a==nil || a == .openAI)
        let busy=waiting || (selectedID==nil && controller.tokensBusy && !(a == .openAI && series.profile != nil))
        var source=tr("本机记录","Local")
        if waiting {source=tr("正在同步 Codex","Syncing Codex")}
        else if let profile=series.profile {
            source=a==nil ? tr("含 Codex 账户","With Codex"):tr("Codex 账户","Codex profile")
            if chartStyle != .heat,let date=profile.latest {
                let d=Calendar.current.dateComponents([.month,.day],from:date)
                source+=tr(" · 最近 "," · Latest ")+"\(d.month!)/\(d.day!)"
            }
        }
        if let id=selectedID {
            switch hub.modes[id] {
            case _ where hub.totals[id] != nil:source=tr("用量合计","Total usage")
            case .web:source=tr("网页仅同步额度","Web quota only")
            default:source=id.localName
            }
        }
        if series.dailyOnly>0 {source+=tr(" · 曲线仅含小时数据"," · Hourly plot only")}
        let caption=(selectedID?.name ?? a?.rawValue ?? tr("全部 Agent","All agents"))+"  ·  "+source
        setAccessibilityLabel(span.label+" · "+caption+" · "+(busy ? "…":exact(value))+" tokens")
        label(caption,r(49,y,w-450,21),12,.medium,sub)
        let title=busy ? "…":exact(value)
        let space=w-570
        let full=(title as NSString).size(withAttributes:[.font:NSFont.monospacedDigitSystemFont(ofSize:36,weight:.medium)]).width
        label(title,r(47,y+17,space,53),min(36,36*(space-2)/max(1,full)),.medium,text,.left,true)
        chartControls(at:r(w-516,y+25,112,30))
        let provider=selectedID.flatMap{series.providers[$0]}
        if !busy,let input=provider?.input ?? series.nativeInput,
           let output=provider?.output ?? series.nativeOutput,input+output==value {
            label(tr("输入 ","Input ")+exact(input)+tr("  ·  输出 ","  ·  Output ")+exact(output),r(49,y+64,w-455,18),11,.medium,muted,.left,true)
        }
        let tabs=r(w-393,y+13,345,33)
        segmentedBar(tabs,radius:12)
        for (i,s) in TokenSpan.allCases.enumerated() {
            let box=r(tabs.minX+3+CGFloat(i)*67.8,tabs.minY+3,67.8,27)
            segmentedPill(box,active:s==span,radius:9)
            label(s.label,box,12,.semibold,s==span ? mint:sub,.center)
            tap(box){[unowned self] in controller.selectSpan(s)}
        }
        let cache=series.cache
        let rate=series.localCodexCache ? (a == .openAI ? tr("本机缓存命中率 ","Local cache hit "):tr("实测缓存命中率 ","Measured hit rate ")):tr("缓存命中率 ","Cache hit rate ")
        let metric=rate+cache.percent
        let detail=cache.rate==nil ? tr("暂无缓存计数","No cache data"):tr("命中 ","Hit ")+shortTokens(cache.hit)+tr("  ·  未命中 ","  ·  Miss ")+shortTokens(cache.miss)
        label(metric,r(w-390,y+51,147,23),12,.semibold,cache.rate==nil ? muted:mint)
        label(detail,r(w-241,y+51,192,23),11,.medium,muted,.right,true)
        let divide=w-269
        fill(r(divide,y+82,0.75,176),rule)
        let plotBox=r(96,y+96,divide-130,138)
        if !busy,value != nil,series.shown>0,(series.dailyOnly==0 || series.dailyOnly != value) {
            usagePlot(series,color:tint(a),graph:plotBox,area:r(47,y+91,divide-76,166),steps:span == .week ? 6:4)
        } else if let id=selectedID,let total=hub.totals[id],value==nil,span != .all {
            let link=r(plotBox.midX-97,plotBox.midY-1,194,30)
            label(tr("此时段没有用量记录","No usage in this period"),r(47,link.minY-33,divide-55,24),13,.medium,sub,.center)
            fill(link,wash,10)
            label(tr("查看全部","All time")+" · "+shortTokens(total.tokens)+"  ›",link,13,.medium,mint,.center)
            tap(link){[unowned self] in controller.selectSpan(.all)}
        } else {
            symbol("chart.xyaxis.line",r((divide+39)/2-14,plotBox.midY-24,28,25),muted,20)
            let missing=series.dailyOnly>0 ? tr("账单按日汇总，请切换至近 7 天","Daily totals only. Select 7 days or longer."):value==nil ? tr("暂无 Token 记录","No token data"):tr("暂无分日记录","No daily data for this period")
            label(busy ? tr("正在读取用量…","Reading usage…"):missing,r(47,plotBox.midY+9,divide-55,28),13,.medium,sub,.center)
        }
        let x=divide+18,width=w-x-39
        let list=controller.services
        let items:[ServiceCard?]=[nil]+list.chartItems.map{Optional($0)}
        let selection=selectedID.map(ServiceCard.provider) ?? a.map(ServiceCard.native)
        for (i,item) in items.enumerated() {
            let row=r(x,y+78+CGFloat(i)*43,width,38)
            let selected=item==selection
            if selected {fill(row,wash,11,rule)}
            let amount:Int?,ink:NSColor
            switch item {
            case .native(let agent):
                logo(agent,x+11,row.midY-8,16)
                amount=series.count(agent);ink=tint(agent)
                tap(row){[unowned self] in controller.selectAgent(agent)}
            case .provider(let id):
                providerLogo(id,x+11,row.midY-8,16)
                amount=series.providers[id]?.tokens;ink=mint
                tap(row){[unowned self] in controller.selectProvider(id)}
            case nil:
                symbol("square.grid.2x2",r(x+9,row.midY-10,20,20),mint,13)
                amount=series.count(nil);ink=mint
                tap(row){[unowned self] in controller.selectAgent(nil)}
            }
            label(item?.name ?? tr("全部","All"),r(x+35,row.minY,82,38),13,selected ? .semibold:.medium,selected ? text:sub)
            let reading=controller.pendingAccount && (item==nil || item == .native(.openAI))
            let history:Bool
            if case .provider(let id)=item {history=amount==nil && hub.totals[id] != nil} else {history=false}
            label(reading ? "…":history ? tr("历史 ›","History ›"):shortTokens(amount),r(row.maxX-98,row.minY,86,38),13,.medium,history ? mint:amount==nil ? muted:selected ? ink:text,.right,true)
        }
        if list.limit>0 {
            let scale=124/CGFloat(list.cards.count)
            fill(r(x+width+6,y+121+scale*CGFloat(list.chartStart),3,scale*3),rule,1.5)
        }
        let note:String
        if series.profile?.partial==true {note=tr("账户分日记录不完整","Partial daily records")}
        else if controller.book.incomplete {note=tr("部分记录未能读取","Some files unavailable")}
        else if series.totals.count+series.providers.count<list.cards.count {note=tr("—  表示没有可读记录","—  No readable counts")}
        else {return}
        label(note,r(x+11,y+249,width,20),10.5,.regular,muted)
    }
}
