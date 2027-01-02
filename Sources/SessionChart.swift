import AppKit

// Two aligned scales. The upper trace reads context occupancy. The stacked
// columns read shares of measured input and expose absolute counts on click.
struct SessionChart {
    let box:NSRect,points:[SessionPoint],current:Int
    private var pageSize:Int {max(1,Int((box.width-70)/15))}
    private var start:Int {current/pageSize*pageSize}
    private var end:Int {min(points.count,start+pageSize)}
    private var previous:NSRect {r(box.maxX-54,box.minY,25,26)}
    private var next:NSRect {r(box.maxX-26,box.minY,25,26)}
    private var plot:NSRect {r(box.minX+58,box.minY+36,box.width-63,box.height-92)}
    private var step:CGFloat {min(46,plot.width/CGFloat(max(1,end-start)))}
    private func x(_ i:Int)->CGFloat {plot.minX+step*(CGFloat(i-start)+0.5)}
    func index(_ at:NSPoint)->Int? {
        guard points.indices.contains(current) else {return nil}
        if start>0,previous.contains(at) {return start-1}
        if end<points.count,next.contains(at) {return end}
        guard plot.contains(at) else {return nil}
        let i=start+Int((at.x-plot.minX)/step)
        return i<end ? i:nil
    }

    func draw(_ c:IslandView,loading:Bool,showCommand:Bool)->String {
        let title=tr("会话解剖台","Session X-Ray")
        c.fill(r(box.minX,box.minY-4,box.width,0.65),c.rule)
        c.symbol("waveform.path.ecg",r(box.minX,box.minY+5,18,18),c.mint,13)
        c.label(title,r(box.minX+24,box.minY,130,27),13,.semibold)
        guard points.indices.contains(current) else {
            let text=loading ? tr("正在核对本机会话…","Reading the local session…"):
                tr("没有能与此任务匹配的逐轮记录","No per-call records match this task")
            c.label(text,box,12,.medium,c.sub,.center)
            return title+" · "+text
        }
        let count=points.count
        let range=tr("调用 ","Calls ")+"\(start+1)–\(end) / \(count)"
        let offset:CGFloat=count>pageSize ? 58:0
        c.label(range,r(box.maxX-162-offset,box.minY,162,27),11,.medium,c.sub,.right,true)
        if box.width>=510 {
            if points[start..<end].contains(where:\.compacted) {
                c.label(tr("C  已压缩","C  Compacted"),r(box.minX+144,box.minY,82,27),10,.medium,c.sub)
            }
            c.fill(r(box.minX+226,box.minY+11,5,5),c.danger,2.5)
            c.label(tr("未命中陡升","Miss spike"),r(box.minX+236,box.minY,65,27),10,.medium,c.sub)
        }
        if count>pageSize {
            c.symbol("chevron.left",previous,start>0 ? c.mint:c.rule,11,.semibold)
            c.symbol("chevron.right",next,end<count ? c.mint:c.rule,11,.semibold)
        }
        let barHeight=max(28,min(43,plot.height*0.34)),bottom=plot.maxY-barHeight-12
        let height=bottom-plot.minY
        c.label(tr("占用","Context"),r(box.minX,plot.minY-6,57,16),10.5,.semibold,c.sub)
        if height>74 {c.label("80%",r(box.minX,bottom-0.8*height-5,53,13),10,.medium,c.muted,.right,true)}
        c.label(tr("命中","Hit"),r(box.minX,plot.maxY-barHeight-2,50,16),10.5,.semibold,c.healthy)
        c.label(tr("未命中","Miss"),r(box.minX,plot.maxY-14,50,16),10.5,.semibold,c.gold)
        c.fill(r(plot.minX,bottom,plot.width,0.75),c.rule)
        let guide=NSBezierPath()
        guide.move(to:NSPoint(x:plot.minX,y:bottom-0.8*height))
        guide.line(to:NSPoint(x:plot.maxX,y:bottom-0.8*height))
        guide.setLineDash([3,3],count:2,phase:0)
        guide.lineWidth=0.8;c.gold.withAlphaComponent(0.65).setStroke();guide.stroke()

        let trace=NSBezierPath()
        var connected=false
        let bw=min(13,step*0.65)
        for i in start..<end {
            let point=points[i],mid=x(i)
            if point.selected || i==current {
                let active=i==current
                c.fill(r(mid-step/2+1,plot.minY-3,step-2,plot.height+6),
                       c.mint.withAlphaComponent(active ? 0.15:0.065),5,active ? c.mint.withAlphaComponent(0.6):nil)
            }
            if point.compacted {
                c.fill(r(mid-1,bottom-height,2,height),c.sub.withAlphaComponent(0.42),1)
                c.label("C",r(mid-7,plot.minY-12,14,12),9,.bold,c.sub,.center)
            }
            if let fill=point.fill {
                let anchor=NSPoint(x:mid,y:bottom-height*fill/100)
                if connected && !point.compacted {trace.line(to:anchor)} else {trace.move(to:anchor)}
                connected=true
            } else {connected=false}
            if let rate=point.cache?.rate {
                let hit=barHeight*rate/100
                if hit>0 {c.fill(r(mid-bw/2,plot.maxY-barHeight,bw,hit),c.healthy,1.5)}
                if hit<barHeight {c.fill(r(mid-bw/2,plot.maxY-barHeight+hit,bw,barHeight-hit),c.gold,1.5)}
                if point.missSpike(after:i>0 ? points[i-1]:nil) {
                    c.fill(r(mid-2,plot.maxY-barHeight-6,4,4),c.danger,2)
                }
            } else {
                c.label("—",r(mid-bw/2,plot.maxY-barHeight,bw,barHeight),9,.medium,c.muted,.center)
            }
        }
        trace.lineWidth=1.8;trace.lineJoinStyle = .round;c.mint.setStroke();trace.stroke()
        for i in start..<end {
            guard let fill=points[i].fill else {continue}
            let radius:CGFloat=i==current ? 4:2.6
            c.fill(r(x(i)-radius,bottom-height*fill/100-radius,radius*2,radius*2),
                   points[i].high ? c.gold:c.mint,radius)
        }

        let point=points[current]
        let percent=point.fill.map{String(format:"%.1f%%",$0)} ?? "—"
        let line="#\(current+1)   "+tr("上下文 ","Context ")+percent+"    ·    "+tr("命中 ","Hit ")+exact(point.cache?.hit)
            + "    ·    "+tr("未命中 ","Miss ")+exact(point.cache?.miss)
        c.label(line,r(box.minX,box.maxY-46,box.width,20),11.5,.semibold,c.text,.center,true)
        let spike=point.missSpike(after:current>0 ? points[current-1]:nil)
        let note:String
        if point.compacted {note=tr("C · 已记录上下文压缩","C · Recorded context compaction")}
        else if point.high && showCommand {note=tr("上下文占用 ≥80% · 可考虑 /compact","Context ≥80% · Consider /compact")}
        else if point.high {note=tr("上下文占用 ≥80% · 可考虑压缩会话","Context ≥80% · Consider shortening the session")}
        else if spike {note=tr("缓存未命中占比上升至少 25 个百分点","Cache miss share rose by at least 25 percentage points")}
        else {note=tr("点选各轮查看读数 · 浅色底标记本次任务 · 缺口为未知","Click a call · Shading marks this task · Gaps are unknown")}
        c.label(note,r(box.minX,box.maxY-22,box.width,18),10.5,.medium,c.sub,.center)
        return title+" · "+line+" · "+note
    }
}
