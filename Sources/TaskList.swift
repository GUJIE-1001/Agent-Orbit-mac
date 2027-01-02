import AppKit

// Wall-clock task consumption includes prompt reads, tools and waits.
// It is not a measurement of model output speed.
func taskConsumptionRate(_ tokens:Int?,from start:Date?,to end:Date?,measured:Bool)->String? {
    guard measured,let tokens,tokens>0,let start,let end,
          start.timeIntervalSince1970>=946684800 else {return nil}
    let seconds=end.timeIntervalSince(start)
    guard seconds.isFinite,seconds>0 else {return nil}
    let rate=Double(tokens)/seconds
    guard rate.isFinite else {return nil}
    if rate<0.1 {return "<0.1 tok/s"}
    if rate>=1e12 {return ">999B tok/s"}
    let (divisor,suffix)=rate>=1e9 ? (1e9,"B"):rate>=1e6 ? (1e6,"M"):rate>=1e3 ? (1e3,"K"):(1.0,"")
    let scaled=rate/divisor
    return String(format:scaled>=10 || scaled.rounded()==scaled ? "%.0f":"%.1f",scaled)+suffix+" tok/s"
}

enum TaskItem:Equatable {
    case native(Job,ResultEvent?)
    case provider(ProviderTask)
    var start:Date? {
        switch self {
        case .native(let job,_):return job.start
        case .provider(let item):return item.start
        }
    }
    var end:Date? {
        switch self {
        case .native(_,let event):return event?.at
        case .provider(let item):return item.state.ended ? item.at:nil
        }
    }
}
extension Controller {
    func taskItems(_ ended:Bool)->[TaskItem] {
        if ended {
            let native=recent.map{TaskItem.native($0.job,$0)}
            guard !journal.recent.isEmpty else {return native}
            let merged=native+journal.recent.map(TaskItem.provider)
            return merged.sorted{($0.end ?? .distantPast)>($1.end ?? .distantPast)}
        }
        let live=journal.active.sorted{($0.state.waiting ? 0:1)<($1.state.waiting ? 0:1)}
        return live.map(TaskItem.provider)+jobs.map{.native($0,nil)}
    }
}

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
        let item:TaskItem, tokens:Int?, elapsedSeconds:Int, english:Bool
        let date:String, theme:OrbitTheme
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
    private func orderedItems()->[TaskItem] {
        let items=canvas.controller.taskItems(recent)
        return canvas.menuWorkspace ? Array(items.reversed()):items
    }
    func refresh(scrolling:Bool=false) {
        guard let parent=layer,canvas.page == .tasks,let clip=superview as? NSClipView else {return}
        let height=canvas.rowHeight,area=clip.bounds
        let items=orderedItems()
        let n=items.count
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
            let item=items[i],tokens:Int?
            switch item {
            case .native(let job,_):tokens=canvas.controller.tokens(for:job)
            case .provider(let task):tokens=task.tokens
            }
            let state=Row(item:item,tokens:tokens,elapsedSeconds:recent ? 0:Int(-(item.start?.timeIntervalSinceNow ?? 0)),
                          english:Language.english,date:canvas.stamp(item.end),theme:OrbitTheme.current)
            let rect=r(0,CGFloat(i)*height,bounds.width,height)
            let frame=convertToLayer(rect)
            if let (prior,tile)=tiles[i],prior==state,tile.frame==frame,tile.contentsScale==parent.contentsScale {continue}
            let tile=tiles[i]?.1 ?? CALayer()
            tile.frame=frame
            tile.contentsScale=parent.contentsScale
            tile.contents=canvas.image(in:rect) {
                switch item {
                case .native(let job,let end):self.canvas.row(job,end,tokens:state.tokens,in:rect)
                case .provider(let task):self.canvas.providerRow(task,in:rect)
                }
            }
            if tile.superlayer==nil {parent.addSublayer(tile)}
            tiles[i]=(state,tile)
        }
    }
    override func mouseDown(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        let i=Int(point.y/canvas.rowHeight)
        let c=canvas.controller
        let items=orderedItems()
        guard items.indices.contains(i) else {return}
        if point.x>=37 {canvas.showTaskDetail(items[i]);return}
        switch items[i] {
        case .native(let job,_):c.openClient(.native(job.agent))
        case .provider(let task):c.openTask(task)
        }
    }
    override func resetCursorRects() {
        let count=recent ? canvas.controller.recentCount:canvas.controller.runningCount
        if count>0 {addCursorRect(bounds.intersection(visibleRect),cursor:.pointingHand)}
    }
}

extension IslandView {
    var rowHeight:CGFloat {57}
    func columnFrame(_ i:Int)->NSRect {
        if workspace {return workColumn(i)}
        return r(i==0 ? 36:w/2+13,top+55,w/2-49,h-top-79)
    }
    func tasks() {
        fill(r(w/2,top+19,0.75,h-top-48),rule)
        for i in 0...1 {
            let frame=columnFrame(i),recent=i==1
            let count=recent ? controller.recentCount:controller.runningCount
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
    private func endedDetail(_ title:String,_ color:NSColor,start:Date?,end:Date,rate:String?,in rect:NSRect) {
        let y=rect.minY+28,width=rect.width
        let n=label(title,r(38,y,110,20),11.5,.medium,color)
        let duration=start.flatMap { value -> String? in
            let seconds=end.timeIntervalSince(value)
            return seconds.isFinite && (0..<Double(Int.max)).contains(seconds) ? elapsed(seconds):nil
        }
        var bound=width-18
        if let rate {
            let used=label(tr("均 ","Avg ")+rate,r(bound-99,y,99,20),10.5,.medium,sub,.right,true)
            bound-=used+8
        }
        let box=r(46+n,y,max(0,bound-46-n),20)
        let detail=stamp(end)+(duration.map{" · "+$0} ?? "")
        let font=NSFont.monospacedDigitSystemFont(ofSize:11.5,weight:.regular)
        let fits=(detail as NSString).size(withAttributes:[.font:font]).width<=box.width
        label(fits ? detail:duration ?? stamp(end),box,11.5,.regular,muted,.left,true)
    }
    func providerRow(_ task:ProviderTask,in rect:NSRect) {
        let y=rect.minY,width=rect.width,ended=task.state.ended
        symbol("chevron.right",r(width-14,y+16,12,24),muted,9)
        let color=task.state.waiting || task.state == .failed ? gold:task.state == .cancelled ? sub:mint
        if !ended {
            fill(r(0,y+1,width-5,rowHeight-5),color.withAlphaComponent(0.075),14)
            if task.state.waiting {
                symbol(task.state == .permission ? "lock.shield":"questionmark.circle",r(12,y+30,17,17),color,13)
            } else {wave(14,y+38)}
        }
        providerLogo(task.provider,12,y+9,17)
        label(task.name,r(38,y+5,width-157,25),13.5,.medium)
        let right=r(width-127,y+5,109,25)
        if ended {
            let rate=taskConsumptionRate(task.tokens,from:task.start,to:task.at,
                                         measured:task.source != .window && task.source != .browser)
            endedDetail(task.status,color,start:task.start,end:task.at,rate:rate,in:rect)
            let count=exact(task.tokens)
            label(count,right,count.count>12 ? 11:14,.semibold,task.tokens==nil ? muted:text,.right,true)
            fill(r(38,y+rowHeight-2,width-55,0.5),rule)
        } else {
            label(task.status,r(38,y+28,width-67,20),11.5,.medium,task.state.waiting ? gold:sub)
            label(task.start.map{elapsed(-$0.timeIntervalSinceNow)} ?? "—",right,13.5,.medium,text,.right,true)
        }
    }
    func row(_ job:Job,_ result:ResultEvent?,tokens n:Int?,in rect:NSRect) {
        let y=rect.minY,width=rect.width
        symbol("chevron.right",r(width-14,y+16,12,24),muted,9)
        if result == nil {
            fill(r(0,y+1,width-5,rowHeight-5),mint.withAlphaComponent(0.075),14)
            wave(14,y+38)
        }
        logo(job.agent,12,y+9,17,job.isCodex)
        label(job.displayTitle,r(38,y+5,width-142,25),13.5,.medium)
        let right=r(width-102,y+5,84,25)
        if let result {
            let ink=result.end == .done ? mint : result.end == .fail ? gold:sub
            let measured = !job.uncertain && (job.agent == .openAI || job.isClaudeCode || job.isGravity)
            let rate=taskConsumptionRate(n,from:job.start,to:result.at,measured:measured)
            endedDetail(result.end.label,ink,start:job.start,end:result.at,rate:rate,in:rect)
            label(million(n),right,14,.semibold,n==nil ? muted:text,.right,true)
            fill(r(38,y+rowHeight-2,width-55,0.5),rule)
        } else {
            let info=job.app+(n==nil ? "":"  ·  "+million(n)+" tokens")
            label(info,r(38,y+28,width-67,20),11.5,.medium,sub)
            label(elapsed(-job.start.timeIntervalSinceNow),right,13.5,.medium,text,.right,true)
        }
    }
}
