import AppKit

enum UsageStyle:Int,CaseIterable {
    case line,bars,heat,skyline
    var label:String {
        switch self {
        case .line:return tr("趋势","Line")
        case .bars:return tr("柱状","Bars")
        case .heat:return tr("热力","Heat")
        case .skyline:return tr("天际线","Skyline")
        }
    }
    var icon:String {["chart.xyaxis.line","chart.bar.fill","square.grid.3x3.fill","building.2.fill"][rawValue]}
}

extension IslandView {
    func chartControls(at box:NSRect) {
        let step=box.width/4
        segmentedBar(box,radius:12)
        for style in UsageStyle.allCases {
            let b=r(box.minX+CGFloat(style.rawValue)*step+2,box.minY+2,step-4,box.height-4)
            let active=style==chartStyle
            segmentedPill(b,active:active,radius:10)
            let color=active ? mint:sub
            if wide {label(style.label,b,11.5,.semibold,color,.center)}
            else {symbol(style.icon,b,color,11)}
            tap(b){[unowned self] in
                guard chartStyle != style else {return}
                chartStyle=style
                #if !VERIFY
                defaults.set(style.rawValue,forKey:"orbit.chart.style")
                #endif
                needsDisplay=true
            }
        }
    }

    func usagePlot(_ series:TokenSeries,color:NSColor,graph:NSRect,area:NSRect,steps:Int) {
        let peak=max(1,series.values.max() ?? 1)
        let magnitude=pow(10.0,floor(log10(Double(peak))))
        let ceiling=max(2,Int(ceil(Double(peak)/magnitude*2)*magnitude/2))
        let fullBox = (chartStyle == .heat || chartStyle == .skyline) ? area:graph
        let plot=Plot(box:fullBox,series:series,color:color,
                      ceiling:ceiling,shown:series.shown,style:chartStyle)
        chart=plot
        if let grid=plot.grid {heatMap(plot,grid,peak);return}
        if let skyline=plot.skyline {skyline3D(plot,skyline);return}
        let small=workspace && !wide
        if let cg=NSGraphicsContext.current?.cgContext {
            for i in 0...2 {
                let cy=graph.maxY-CGFloat(i)*graph.height/2
                label(scaleName(ceiling*i/2),r(graph.minX-55,cy-10,46,20),small ? 10:10.5,.medium,muted,.right,true)
                if i==0 {
                    fill(r(graph.minX,cy,graph.width,0.7),rule)
                } else {
                    // Clean Wattbank/Metricable dashed reference gridlines
                    cg.saveGState()
                    cg.setStrokeColor(rule.withAlphaComponent(isLightTheme ? 0.65:0.45).cgColor)
                    cg.setLineWidth(0.75)
                    cg.setLineDash(phase:0,lengths:[3,4])
                    cg.move(to:CGPoint(x:graph.minX,y:cy))
                    cg.addLine(to:CGPoint(x:graph.maxX,y:cy))
                    cg.strokePath()
                    cg.restoreGState()
                }
            }
        }
        let n=series.values.count-1,count=min(n,steps)
        for i in 0...count {
            let k=Int((Double(n)*Double(i)/Double(max(count,1))).rounded())
            label(plot.time(k),r(plot.point(k).x-29,graph.maxY+(workspace ? 6:10),58,19),small ? 10:10.5,.medium,muted,.center,true)
        }
        if chartStyle == .line {curve((0..<series.shown).map(plot.point),color,baseline:graph.maxY,small:false)}
        else {columns(plot,peak:peak)}
    }

    // Refined low-saturation tonal HeatMap (zero glow) with interactive week-column focus dimming.
    private func heatMap(_ plot:Plot,_ grid:HeatGrid,_ peak:Int) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let palette:[NSColor]
        switch OrbitTheme.current {
        case .glass:
            palette=[wash,rgb(0x21364A,0.68),rgb(0x2E556D,0.78),rgb(0x3F7B8F,0.86),rgb(0x5CA4AE,0.92),rgb(0x8CD0D4)]
        case .light:
            palette=[wash,rgb(0xDFE8F7),rgb(0xB8CEF2),rgb(0x85AAE8),rgb(0x5381D6),rgb(0x2E5CC0)]
        case .dark:
            palette=[wash,rgb(0x2B2426),rgb(0x4C3530),rgb(0x7C4C3E),rgb(0xB3654B),rgb(0xE08462)]
        case .warm:
            palette=[wash,rgb(0xE3EEE0),rgb(0xC0DDB7),rgb(0x92C585),rgb(0x61A454),rgb(0x3B7E30)]
        }
        let focusCol:Int? = grid.weekly ? focusedHeatColumn:nil
        let radius=min(3,grid.step*0.20)
        // Subtle vertical pill highlight behind the hovered week column
        if let focusCol {
            let colX=grid.area.minX+CGFloat(focusCol)*grid.step
            let colRect=r(colX-1.5,grid.area.minY-2,grid.step+3,grid.area.height+4)
            fill(colRect,mint.withAlphaComponent(isLightTheme ? 0.08:0.10),min(5,grid.step*0.35))
        }
        let focusedPaths=palette.map{_ in CGMutablePath()}
        let dimmedPaths=palette.map{_ in CGMutablePath()}
        for (i,n) in plot.series.values.enumerated() {
            let cell=grid.cell(i)
            let level=i>=plot.shown || n<=0 ? 0:min(5,1+Int(5*sqrt(Double(n)/Double(peak))))
            if let focusCol,grid.column(for:i) != focusCol {
                dimmedPaths[level].addRoundedRect(in:cell,cornerWidth:radius,cornerHeight:radius)
            } else {
                focusedPaths[level].addRoundedRect(in:cell,cornerWidth:radius,cornerHeight:radius)
            }
        }
        cg.saveGState()
        if focusCol != nil {
            cg.saveGState()
            cg.setAlpha(0.24)
            for (i,path) in dimmedPaths.enumerated() where !path.isEmpty {
                cg.setFillColor(palette[i].cgColor);cg.addPath(path);cg.fillPath()
            }
            cg.restoreGState()
        }
        for (i,path) in focusedPaths.enumerated() where !path.isEmpty {
            cg.setFillColor(palette[i].cgColor);cg.addPath(path);cg.fillPath()
        }
        cg.restoreGState()
        let b=grid.area,y=b.maxY+2
        if grid.weekly {
            if grid.step>=5 && b.minX-plot.box.minX>=26 {
                let labels=[tr("一","M"),tr("三","W"),tr("五","F"),tr("日","S")]
                for (i,day) in labels.enumerated() {
                    let cy=b.minY+grid.step*(CGFloat(i*2)+0.5)
                    label(day,r(b.minX-26,cy-7,20,14),min(10,grid.step*1.6),.medium,muted,.right)
                }
            }
            let c=Calendar.current
            let names=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
            var start=0,previous=plot.box.minX-16
            let count=plot.series.dates.count
            while start<count {
                let date=plot.series.dates[start]
                let parts=c.dateComponents([.month,.day],from:date)
                let days=c.range(of:.day,in:.month,for:date)?.count ?? 30
                let end=min(count,start+max(1,days-(parts.day ?? 1)+1))
                let x=(grid.cell(start).midX+grid.cell(end-1).midX)/2
                if x-previous>=32 && x<=plot.box.maxX-12 {
                    let month=parts.month ?? 1
                    let name=Language.english && names.indices.contains(month-1) ? names[month-1]:String(month)+"月"
                    label(name,r(x-16,y,32,16),10,.medium,sub,.center)
                    previous=x
                }
                start=end
            }
        } else {
            let n=plot.series.values.count-1
            let ticks=min(n,max(1,Int(b.width/60)))
            for j in 0...ticks {
                let i=Int((Double(n)*Double(j)/Double(max(1,ticks))).rounded())
                let center=max(plot.box.minX+26,min(plot.box.maxX-26,grid.cell(i).midX))
                label(plot.time(i),r(center-26,y,52,16),10,.medium,sub,.center,true)
            }
        }
        if grid.key {
            let bottom=y+23
            for i in palette.indices {fill(r(b.midX-39+13*CGFloat(i),bottom+4,10,10),palette[i],2)}
            label(tr("低","Low"),r(b.midX-74,bottom,28,18),10,.medium,sub,.right)
            label(tr("高","High"),r(b.midX+44,bottom,28,18),10,.medium,sub)
        }
    }

    // 3D Isometric Optical Glass / Faceted Glazed Crystal Skyline (zero fuzzy glow):
    // Translucent chamfered glass prisms with internal optical core, angled specular reflections,
    // double-beveled crystal crowns, floor caustics, and crisp glass ridge highlights.
    private func skyline3D(_ plot:Plot,_ sky:SkylineGrid) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let theme=OrbitTheme.current
        let light=theme.isLight

        // Frosted optical glass baseplate with subtle etched coordinate grid
        let p00=CGPoint(x:sky.origin.x,y:sky.origin.y)
        let p10=CGPoint(x:sky.origin.x+CGFloat(sky.columns)*sky.ux,y:sky.origin.y+CGFloat(sky.columns)*sky.uy)
        let p11=CGPoint(x:p10.x+CGFloat(sky.rows)*sky.vx,y:p10.y+CGFloat(sky.rows)*sky.vy)
        let p01=CGPoint(x:p00.x+CGFloat(sky.rows)*sky.vx,y:p00.y+CGFloat(sky.rows)*sky.vy)
        cg.saveGState()
        cg.beginPath();cg.addLines(between:[p00,p10,p11,p01]);cg.closePath()
        let plateFill:NSColor = theme == .warm ? rgb(0xE8EFE6,0.55):theme == .light ? rgb(0xE5ECF6,0.55):theme == .dark ? rgb(0x1F2229,0.62):rgb(0x122238,0.34)
        cg.setFillColor(plateFill.cgColor);cg.fillPath()
        // Fine etched glass coordinate grid
        cg.setStrokeColor((light ? rgb(0x475569,0.11):rgb(0xB8D8FF,0.09)).cgColor)
        cg.setLineWidth(0.5)
        let colStep=max(1,sky.columns>20 ? 4:1)
        for c in stride(from:0,through:sky.columns,by:colStep) {
            let a=CGPoint(x:sky.origin.x+CGFloat(c)*sky.ux,y:sky.origin.y+CGFloat(c)*sky.uy)
            let b=CGPoint(x:a.x+CGFloat(sky.rows)*sky.vx,y:a.y+CGFloat(sky.rows)*sky.vy)
            cg.move(to:a);cg.addLine(to:b)
        }
        for r in 0...sky.rows {
            let a=CGPoint(x:sky.origin.x+CGFloat(r)*sky.vx,y:sky.origin.y+CGFloat(r)*sky.vy)
            let b=CGPoint(x:a.x+CGFloat(sky.columns)*sky.ux,y:a.y+CGFloat(sky.columns)*sky.uy)
            cg.move(to:a);cg.addLine(to:b)
        }
        cg.strokePath()
        // Crisp glass slab front thickness edge
        cg.beginPath();cg.addLines(between:[p00,p10,p11,p01]);cg.closePath()
        cg.setStrokeColor((light ? rgb(0x64748B,0.22):rgb(0xCFE8FF,0.20)).cgColor)
        cg.setLineWidth(0.8);cg.strokePath()
        cg.restoreGState()

        func fillQuad(_ pts:[CGPoint],topColor:NSColor,botColor:NSColor) {
            cg.saveGState()
            cg.beginPath();cg.addLines(between:pts);cg.closePath();cg.clip()
            let topY=pts.map(\.y).min() ?? 0,botY=pts.map(\.y).max() ?? 1
            let midX=pts.map(\.x).reduce(0,+)/CGFloat(pts.count)
            gradient(cg,[topColor,botColor],[0,1],CGPoint(x:midX,y:topY),CGPoint(x:midX,y:botY))
            cg.restoreGState()
        }
        func lerp(_ a:CGPoint,_ b:CGPoint,_ t:CGFloat)->CGPoint {
            CGPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)
        }

        // Theme-tailored glazed crystal / optical glass material palettes:
        // Glass: glacial cyan-sapphire crystal · Light: architectural azure crystal
        // Dark: smoked amber-quartz glass · Warm: celadon jade glaze (青玉琉璃)
        let order=sky.drawOrder(shown:plot.shown)
        for i in order {
            let v=plot.series.values[i]
            let ratio=sky.ratio(for:i)
            let top=sky.topDiamond(i) // [0:back, 1:right, 2:front, 3:left]
            let h=sky.height(for:i)
            let b0=CGPoint(x:top[0].x,y:top[0].y+h)
            let b1=CGPoint(x:top[1].x,y:top[1].y+h)
            let b2=CGPoint(x:top[2].x,y:top[2].y+h)
            let b3=CGPoint(x:top[3].x,y:top[3].y+h)

            if v<=0 {
                cg.saveGState()
                cg.beginPath();cg.addLines(between:top);cg.closePath()
                cg.setFillColor((light ? rgb(0x94A3B8,0.16):rgb(0x88B4DC,0.10)).cgColor)
                cg.fillPath()
                cg.restoreGState()
                continue
            }

            let t=CGFloat(pow(ratio,0.68))
            let glassAlpha:CGFloat = light ? (0.64+0.26*t):(0.54+0.32*t)
            let leftTop:NSColor,leftBot:NSColor,rightTop:NSColor,rightBot:NSColor,crown:NSColor,coreTint:NSColor,edgeSpec:NSColor
            switch theme {
            case .warm:
                // Celadon jade glaze (青玉琉璃): translucent botanical sage-jade with champagne highlights
                leftTop=(rgb(0x82C68A).blended(withFraction:t*0.60,of:rgb(0xD8F2D6)) ?? rgb(0x9AD8A0)).withAlphaComponent(glassAlpha)
                leftBot=(rgb(0x3D7A48).blended(withFraction:t*0.35,of:rgb(0x63A66C)) ?? rgb(0x478852)).withAlphaComponent(glassAlpha*0.86)
                rightTop=(rgb(0x4B8B56).blended(withFraction:t*0.45,of:rgb(0x8DC792)) ?? rgb(0x579962)).withAlphaComponent(glassAlpha*0.90)
                rightBot=(rgb(0x285634).blended(withFraction:t*0.25,of:rgb(0x3D7A48)) ?? rgb(0x2F633B)).withAlphaComponent(glassAlpha*0.84)
                crown=(rgb(0xC2E6C0).blended(withFraction:t*0.78,of:rgb(0xF6FBF4)) ?? rgb(0xE8F7E6)).withAlphaComponent(min(0.95,glassAlpha+0.14))
                coreTint=rgb(0xF2FBE8,0.34+0.22*t)
                edgeSpec=rgb(0xFFFFFF,0.72)
            case .light:
                // Architectural clear cobalt crystal
                leftTop=(rgb(0x6B9CF2).blended(withFraction:t*0.58,of:rgb(0xCBE4FF)) ?? rgb(0x8CB8FA)).withAlphaComponent(glassAlpha)
                leftBot=(rgb(0x2E5BB8).blended(withFraction:t*0.38,of:rgb(0x5386E4)) ?? rgb(0x3B6FD0)).withAlphaComponent(glassAlpha*0.86)
                rightTop=(rgb(0x3E6EC8).blended(withFraction:t*0.42,of:rgb(0x7BA9F4)) ?? rgb(0x4B7BD4)).withAlphaComponent(glassAlpha*0.90)
                rightBot=(rgb(0x214188).blended(withFraction:t*0.28,of:rgb(0x345CB2)) ?? rgb(0x274B9A)).withAlphaComponent(glassAlpha*0.84)
                crown=(rgb(0xBBD7FC).blended(withFraction:t*0.78,of:rgb(0xF5FAFF)) ?? rgb(0xE4F1FF)).withAlphaComponent(min(0.95,glassAlpha+0.14))
                coreTint=rgb(0xEBF6FF,0.34+0.22*t)
                edgeSpec=rgb(0xFFFFFF,0.76)
            case .dark:
                // Smoked amber-terracotta quartz glass (琥珀烟晶琉璃)
                leftTop=(rgb(0xC97654).blended(withFraction:t*0.62,of:rgb(0xF6D2B2)) ?? rgb(0xE09A76)).withAlphaComponent(glassAlpha)
                leftBot=(rgb(0x5E3125).blended(withFraction:t*0.38,of:rgb(0x9C533D)) ?? rgb(0x723C2D)).withAlphaComponent(glassAlpha*0.78)
                rightTop=(rgb(0x854635).blended(withFraction:t*0.48,of:rgb(0xCF8362)) ?? rgb(0x9D5641)).withAlphaComponent(glassAlpha*0.84)
                rightBot=(rgb(0x381C17).blended(withFraction:t*0.28,of:rgb(0x643326)) ?? rgb(0x45221C)).withAlphaComponent(glassAlpha*0.78)
                crown=(rgb(0xE6A582).blended(withFraction:t*0.75,of:rgb(0xFFF0DF)) ?? rgb(0xF7D7BE)).withAlphaComponent(min(0.94,glassAlpha+0.16))
                coreTint=rgb(0xFFE9C9,0.32+0.26*t)
                edgeSpec=rgb(0xFFF2E2,0.56+0.22*t)
            case .glass:
                // Glacial cyan-sapphire optical crystal (冰蓝琉璃)
                leftTop=(rgb(0x5299C8).blended(withFraction:t*0.65,of:rgb(0xCBEFFF)) ?? rgb(0x80C8EA)).withAlphaComponent(glassAlpha)
                leftBot=(rgb(0x1E426E).blended(withFraction:t*0.42,of:rgb(0x3E7BA6)) ?? rgb(0x285684)).withAlphaComponent(glassAlpha*0.76)
                rightTop=(rgb(0x30638E).blended(withFraction:t*0.52,of:rgb(0x7EC4E8)) ?? rgb(0x4580AD)).withAlphaComponent(glassAlpha*0.82)
                rightBot=(rgb(0x12284A).blended(withFraction:t*0.30,of:rgb(0x254E78)) ?? rgb(0x17345C)).withAlphaComponent(glassAlpha*0.76)
                crown=(rgb(0x9AD9F4).blended(withFraction:t*0.80,of:rgb(0xF2FBFF)) ?? rgb(0xDCF5FF)).withAlphaComponent(min(0.94,glassAlpha+0.16))
                coreTint=rgb(0xD8F7FF,0.32+0.28*t)
                edgeSpec=rgb(0xE8FAFF,0.58+0.24*t)
            }

            // 1. Subtle refracted floor caustic on the glass baseplate
            if ratio>0.20 {
                cg.saveGState()
                cg.beginPath();cg.addLines(between:[b0,b1,b2,b3]);cg.closePath()
                cg.setFillColor(leftTop.withAlphaComponent(light ? 0.16:0.20).cgColor)
                cg.fillPath()
                cg.restoreGState()
            }

            // 2. Translucent front-left & front-right optical glass facets
            fillQuad([top[3],top[2],b2,b3],topColor:leftTop,botColor:leftBot)
            fillQuad([top[2],top[1],b1,b2],topColor:rightTop,botColor:rightBot)

            // 3. Internal optical core spine visible softly through the translucent glass prism
            if h>10 {
                let topMid=sky.topCenter(i)
                let botMid=CGPoint(x:topMid.x,y:topMid.y+h-2)
                cg.saveGState()
                cg.setStrokeColor(coreTint.cgColor)
                cg.setLineWidth(max(1.0,min(2.0,sky.ux*0.18)))
                cg.setLineCap(.round)
                cg.move(to:CGPoint(x:topMid.x,y:topMid.y+3))
                cg.addLine(to:botMid)
                cg.strokePath()
                cg.restoreGState()
            }

            // 4. Crisp angled glass specular sheen band across the left-front crystal facet
            if h>8 {
                let sheenPts=[
                    lerp(top[3],top[2],0.16),
                    lerp(top[3],top[2],0.58),
                    lerp(b3,b2,0.28),
                    lerp(top[3],b3,0.42)
                ]
                fillQuad(sheenPts,topColor:rgb(0xFFFFFF,light ? 0.34:0.26),botColor:rgb(0xFFFFFF,0.0))
            }

            // 5. Double-faceted chamfered crystal crown (outer bezel + inner cut table)
            cg.saveGState()
            cg.beginPath();cg.addLines(between:top);cg.closePath()
            cg.setFillColor(crown.cgColor);cg.fillPath()
            let tc=sky.topCenter(i)
            let innerTop=top.map{lerp($0,tc,0.38)}
            cg.beginPath();cg.addLines(between:innerTop);cg.closePath()
            cg.setFillColor(rgb(0xFFFFFF,light ? 0.32+0.20*t:0.24+0.24*t).cgColor)
            cg.fillPath()
            // Precision-cut crystal bevel lines & razor-sharp front prism ridge highlight
            cg.setStrokeColor(edgeSpec.cgColor)
            cg.setLineWidth(0.6)
            cg.beginPath()
            cg.move(to:top[3]);cg.addLine(to:top[2]);cg.addLine(to:top[1])
            cg.move(to:top[2]);cg.addLine(to:b2)
            cg.strokePath()
            cg.setStrokeColor(edgeSpec.withAlphaComponent(0.32).cgColor)
            cg.setLineWidth(0.45)
            cg.beginPath()
            cg.move(to:top[3]);cg.addLine(to:innerTop[3])
            cg.move(to:top[2]);cg.addLine(to:innerTop[2])
            cg.move(to:top[1]);cg.addLine(to:innerTop[1])
            cg.strokePath()
            cg.restoreGState()
        }

        // Isometric baseline labels (months for annual/all, dates/hours for shorter spans)
        if sky.weekly {
            let c=Calendar.current
            let names=["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
            var start=0,lastX:CGFloat = -1000
            let count=plot.series.dates.count
            while start<count {
                let date=plot.series.dates[start]
                let parts=c.dateComponents([.month,.day],from:date)
                let days=c.range(of:.day,in:.month,for:date)?.count ?? 30
                let end=min(count,start+max(1,days-(parts.day ?? 1)+1))
                let col=(sky.coords(start).col+sky.coords(end-1).col)/2
                let anchor=sky.baseCenter(col:col,row:sky.rows-1)
                let lx=anchor.x,ly=min(plot.box.maxY-14,anchor.y+sky.vy*0.75+4)
                if lx-lastX>=30 && lx>=plot.box.minX+12 && lx<=plot.box.maxX-14 {
                    let month=parts.month ?? 1
                    let name=Language.english && names.indices.contains(month-1) ? names[month-1]:String(month)+"月"
                    label(name,r(lx-16,ly,32,14),9.5,.medium,muted,.center)
                    lastX=lx
                }
                start=end
            }
        } else {
            let n=max(1,plot.series.values.count-1)
            let ticks=min(n,max(1,Int(plot.box.width/66)))
            var lastX:CGFloat = -1000
            for j in 0...ticks {
                let i=Int((Double(n)*Double(j)/Double(max(1,ticks))).rounded())
                let (col,_)=sky.coords(i)
                let anchor=sky.baseCenter(col:col,row:sky.rows-1)
                let lx=max(plot.box.minX+24,min(plot.box.maxX-24,anchor.x))
                let ly=min(plot.box.maxY-14,anchor.y+sky.vy*0.8+5)
                if lx-lastX>=38 {
                    label(plot.time(i),r(lx-24,ly,48,14),9.5,.medium,muted,.center,true)
                    lastX=lx
                }
            }
        }
    }

    // Clean architectural Bar chart with subtle ghost columns (Agri Farm / Metricable style — zero glow).
    func columns(_ plot:Plot,peak:Int) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let step=plot.box.width/CGFloat(plot.series.values.count)
        let width=max(2,min(42,step*0.64))
        let ghostColor=isLightTheme ? rgb(0x111827,0.04):rgb(0xFFFFFF,0.045)
        for i in (0..<plot.shown).reversed() {
            let val=plot.series.values[i]
            let pt=plot.point(i)
            let x=pt.x-width/2,y=min(plot.box.maxY-1,pt.y)
            let h=plot.box.maxY-y
            // Subtle full-height ghost slot behind each bar
            if plot.series.values.count<=31 {
                fill(r(x,plot.box.minY,width,plot.box.height),ghostColor,min(6,width/2))
            }
            if val==0 {fill(r(x,plot.box.maxY-1.5,width,1.5),rule,0.75);continue}
            let ratio=Double(val)/Double(max(1,peak))
            let isPeak=ratio>=0.82
            let baseInk=plot.color
            let topInk=isPeak ? baseInk:(baseInk.withAlphaComponent(isLightTheme ? 0.78:0.82))
            let botInk=baseInk.withAlphaComponent(isLightTheme ? 0.52:0.46)
            cg.saveGState()
            let b=r(x,y,width,h)
            NSBezierPath(roundedRect:b,xRadius:min(6,width/2),yRadius:min(6,h/2)).addClip()
            gradient(cg,[topInk,botInk],[0,1],CGPoint(x:x,y:y),CGPoint(x:x,y:y+h))
            cg.restoreGState()
        }
    }
}
