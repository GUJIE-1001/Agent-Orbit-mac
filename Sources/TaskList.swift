import AppKit

// AppKit keeps precise trackpad deltas, momentum and the two scroll positions.
final class TaskDocument:NSView {
    unowned let canvas:IslandView
    let recent:Bool
    override var isFlipped:Bool {true}
    init(_ view:IslandView,recent:Bool) {
        canvas=view;self.recent=recent
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel(recent ? tr("最近结束","Recent"):tr("进行中","Running"))
    }
    required init?(coder:NSCoder){fatalError()}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    private struct Row:Equatable {
        let job:Job, result:ResultEvent?, tokens:Int?, elapsedSeconds:Int
        let date:String
    }
    private var tiles=[Int:(Row,CALayer)]()
    private var visibleRange=0..<0
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {refresh()}
    func track(_ clip:NSClipView) {
        wantsLayer=true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        clip.postsBoundsChangedNotifications=true
        NotificationCenter.default.addObserver(self,selector:#selector(scrolled),
            name:NSView.boundsDidChangeNotification,object:clip)
    }
    @objc private func scrolled() {refresh(scrolling:true)}

    // Keep only visible rows plus a one-row margin. The clip view translates
    // these layers at native scroll speed without repainting the entire history.
    func refresh(scrolling:Bool=false) {
        guard let parent=layer,canvas.page == .tasks,let clip=superview as? NSClipView else {return}
        let height=canvas.rowHeight,area=clip.bounds
        let jobs=canvas.controller.jobs,events=canvas.controller.recent
        let n=recent ? events.count:jobs.count
        let lo=max(0,min(n,Int(floor(area.minY/height))-1))
        let hi=max(lo,min(n,Int(ceil(area.maxY/height))+1))
        let range=lo..<hi
        if scrolling && visibleRange==range {return}
        visibleRange=range
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        for i in Array(tiles.keys) where !range.contains(i) {
            tiles.removeValue(forKey:i)?.1.removeFromSuperlayer()
        }
        for i in range {
            let end=recent ? events[i]:nil
            let job=end?.job ?? jobs[i]
            let state=Row(job:job,result:end,tokens:canvas.controller.tokens(for:job),
                          elapsedSeconds:recent ? 0:Int(-job.start.timeIntervalSinceNow),date:end.map{canvas.stamp($0.at)} ?? "")
            let rect=r(0,CGFloat(i)*height,bounds.width,height)
            let frame=convertToLayer(rect)
            if let (prior,tile)=tiles[i],prior==state,tile.frame==frame,tile.contentsScale==parent.contentsScale {continue}
            let tile=tiles[i]?.1 ?? CALayer()
            tile.frame=frame
            tile.contentsScale=parent.contentsScale
            tile.contents=canvas.image(in:rect) {self.canvas.row(job,end,tokens:state.tokens,in:rect)}
            if tile.superlayer==nil {parent.addSublayer(tile)}
            tiles[i]=(state,tile)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let i=Int(convert(event.locationInWindow,from:nil).y/canvas.rowHeight)
        let c=canvas.controller
        if recent && c.recent.indices.contains(i) {c.open(c.recent[i].job.agent)}
        if !recent && c.jobs.indices.contains(i) {c.open(c.jobs[i].agent)}
    }
    override func resetCursorRects() {
        let count=recent ? canvas.controller.recent.count:canvas.controller.jobs.count
        if count>0 {addCursorRect(bounds.intersection(visibleRect),cursor:.pointingHand)}
    }
}

extension IslandView {
    var rowHeight:CGFloat {57}
    func columnFrame(_ i:Int)->NSRect {
        r(i==0 ? 36:w/2+13,top+55,w/2-49,h-top-79)
    }
    func tasks() {
        fill(r(w/2,top+19,0.75,h-top-48),rule)
        for i in 0...1 {
            let frame=columnFrame(i),recent=i==1
            let count=recent ? controller.recent.count:controller.jobs.count
            let title=recent ? tr("最近结束","Recent"):tr("进行中","Running")
            let n=label(title,r(frame.minX+12,top+15,134,28),14,.semibold)
            let badge=r(frame.minX+20+n,top+20,26,18)
            fill(badge,recent ? wash:mint.withAlphaComponent(0.13),9)
            label("\(count)",badge,11,.semibold,recent ? sub:mint,.center,true)
            label(recent ? "Tokens":tr("已用时间","Elapsed"),r(frame.maxX-111,top+15,94,28),11.5,.medium,muted,.right)
            if count==0 {
                symbol(recent ? "clock":"checkmark.circle",r(frame.midX-14,frame.midY-34,28,28),muted,20)
                label(recent ? tr("还没有已结束的任务","No recent tasks"):tr("当前没有进行中的任务","No tasks running"),r(frame.minX,frame.midY,frame.width,25),13,.medium,sub,.center)
            }
        }
    }
    func row(_ job:Job,_ result:ResultEvent?,tokens n:Int?,in rect:NSRect) {
        let y=rect.minY,width=rect.width
        if result == nil {
            fill(r(0,y+1,width-5,rowHeight-5),mint.withAlphaComponent(0.075),14)
            wave(14,y+38)
        }
        logo(job.agent,12,y+9,17,job.isCodex)
        label(job.displayTitle,r(38,y+5,width-142,25),13.5,.medium)
        let right=r(width-102,y+5,84,25)
        if let result {
            let ink=result.end == .done ? mint : result.end == .fail ? gold:sub
            let l=label(result.end.label,r(38,y+28,94,20),11.5,.medium,ink)
            let detail=stamp(result.at)+"  ·  "+elapsed(result.at.timeIntervalSince(job.start))
            label(detail,r(48+l,y+28,width-75-l,20),11.5,.regular,muted,.left,true)
            label(million(n),right,14,.semibold,n==nil ? muted:text,.right,true)
            fill(r(38,y+rowHeight-2,width-55,0.5),rule)
        } else {
            let info=job.app+(n==nil ? "":"  ·  "+million(n)+" tokens")
            label(info,r(38,y+28,width-67,20),11.5,.medium,sub)
            label(elapsed(-job.start.timeIntervalSinceNow),right,13.5,.medium,text,.right,true)
        }
    }
}
