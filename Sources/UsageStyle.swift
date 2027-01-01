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
        fill(box,rgb(0x061625,0.26),12,rule)
        for style in UsageStyle.allCases {
            let b=r(box.minX+CGFloat(style.rawValue)*step+2,box.minY+2,step-4,box.height-4)
            let active=style==chartStyle
            if active {fill(b,mint.withAlphaComponent(0.18),10,rule)}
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
        let plot=Plot(box:chartStyle == .heat ? area:graph,series:series,color:color,
                      ceiling:ceiling,shown:series.shown,style:chartStyle)
        chart=plot
        if let grid=plot.grid {heatMap(plot,grid,peak);return}
        let small=workspace && !wide
        for i in 0...2 {
            let cy=graph.maxY-CGFloat(i)*graph.height/2
            label(scaleName(ceiling*i/2),r(graph.minX-55,cy-10,46,20),small ? 10:10.5,.medium,muted,.right,true)
            fill(r(graph.minX,cy,graph.width,0.65),i==0 ? rule:wash)
        }
        let n=series.values.count-1,count=min(n,steps)
        for i in 0...count {
            let k=Int((Double(n)*Double(i)/Double(max(count,1))).rounded())
            label(plot.time(k),r(plot.point(k).x-29,graph.maxY+(workspace ? 6:10),58,19),small ? 10:10.5,.medium,muted,.center,true)
        }
        if chartStyle == .line {curve((0..<series.shown).map(plot.point),color,baseline:graph.maxY,small:false)}
        else {columns(plot)}
    }

    // One path for each shade. A hover only paints the small tooltip and outline.
    private func heatMap(_ plot:Plot,_ grid:HeatGrid,_ peak:Int) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let palette=[wash]+[0.24,0.41,0.59,0.78,1].map{plot.color.withAlphaComponent($0)}
        let paths=palette.map{_ in CGMutablePath()}
        let radius=min(3,grid.step*0.18)
        for (i,n) in plot.series.values.enumerated() {
            let level=i>=plot.shown || n<=0 ? 0:min(5,1+Int(5*sqrt(Double(n)/Double(peak))))
            paths[level].addRoundedRect(in:grid.cell(i),cornerWidth:radius,cornerHeight:radius)
        }
        cg.saveGState()
        for (i,path) in paths.enumerated() where !path.isEmpty {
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
            // Label each sufficiently wide month below its week columns.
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

    func columns(_ plot:Plot) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let step=plot.box.width/CGFloat(plot.series.values.count)
        let skyline=plot.style == .skyline
        let width=max(0.7,min(skyline ? 40:48,step*(skyline ? 0.62:0.75)))
        let depth=skyline ? min(9,step*0.17):0
        func face(_ color:NSColor,_ points:[CGPoint]) {
            cg.beginPath();cg.addLines(between:points);cg.closePath()
            cg.setFillColor(color.cgColor);cg.fillPath()
        }
        for i in (0..<plot.shown).reversed() {
            let pt=plot.point(i)
            let x=pt.x-width/2-depth/2,y=min(plot.box.maxY-1,pt.y+depth)
            let h=plot.box.maxY-y,cap=x+width
            let ink=plot.color.blended(withFraction:0.6*(1-h/plot.box.height),of:rgb(0x7488FA)) ?? plot.color
            if plot.series.values[i]==0 {fill(r(x,plot.box.maxY-1,width,1),rule);continue}
            if depth>0 {
                face(ink.withAlphaComponent(0.45),[CGPoint(x:cap,y:y),.init(x:cap+depth,y:y-depth),.init(x:cap+depth,y:y+h-depth),.init(x:cap,y:y+h)])
                face(ink.blended(withFraction:0.36,of:.white) ?? ink,[CGPoint(x:x,y:y),.init(x:cap,y:y),.init(x:cap+depth,y:y-depth),.init(x:x+depth,y:y-depth)])
            }
            cg.saveGState()
            let b=r(x,y,width,h)
            if skyline {cg.clip(to:b)} else {NSBezierPath(roundedRect:b,xRadius:min(5,width/2),yRadius:min(5,h/2)).addClip()}
            gradient(cg,[ink,ink.withAlphaComponent(skyline ? 0.38:0.58)],[0,1],CGPoint(x:x,y:y),CGPoint(x:x,y:y+h))
            if skyline && width>9 {
                var row=y+6
                while row<y+h-2 {fill(r(x+2,row,width-4,1),rgb(0xE2F8FF,0.30));row+=5}
            }
            cg.restoreGState()
        }
    }
}
