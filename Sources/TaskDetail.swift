import AppKit

extension IslandView {
    var taskDetail:TaskInspector? {subviews.compactMap{$0 as? TaskInspector}.first}
    func showTaskDetail(_ item:TaskItem,preview:TaskBreakdown?=nil,previewSession:[SessionPoint]=[]) {
        guard page == .tasks else {return}
        taskDetail?.removeFromSuperview()
        let box=TaskInspector(canvas:self,item:item)
        addSubview(box,positioned:.above,relativeTo:nil)
        box.load(preview,previewSession)
    }
}

// One temporary view over the scrolling lists. There is no separate window
// or persistent transcript index. Leaving Tasks releases the view.
final class TaskInspector:NSView {
    private static let reader=DispatchQueue(label:"local.orbit.task-detail",qos:.utility)
    unowned let canvas:IslandView
    private let item:TaskItem
    private let total:Int?
    private var detail:TaskBreakdown?
    private var loading=false
    private let expanded:Bool
    private let request=Operation()
    private(set) var session=[SessionPoint]()
    private var selectedCall=0
    private let title:String,service:String,status:String
    override var isFlipped:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    private var box:NSRect {
        let w=min(expanded ? 588:414,bounds.width-16),h=min(expanded ? 468:252,bounds.height-8)
        return r((bounds.width-w)/2,(bounds.height-h)/2,w,h)
    }
    private var closeBox:NSRect {r(box.maxX-40,box.minY+6,32,32)}
    private var openBox:NSRect {r(box.minX+12,box.minY+6,box.width-60,40)}
    init(canvas:IslandView,item:TaskItem) {
        self.canvas=canvas;self.item=item
        switch item {
        case .native(let job,let event):
            title=job.displayTitle;service=job.app
            total=canvas.controller.tokens(for:job)
            status=event?.end.label ?? tr("进行中","Running")
            detail=canvas.controller.codeActivity.detail(job)
        case .provider(let task):
            title=task.name;service=task.name
            total=task.tokens;status=task.status
            detail=task.detail
        }
        let area=canvas.workspace ? canvas.workBody:r(20,canvas.top+7,canvas.w-40,canvas.h-canvas.top-16)
        expanded=canvas.wide && area.height>=380 && area.width>=456
        super.init(frame:area)
        wantsLayer=true
        layer?.zPosition=8
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title)
    }
    required init?(coder:NSCoder){fatalError()}
    override func viewWillMove(toSuperview newSuperview:NSView?) {
        if newSuperview==nil {
            request.cancel()
            session=[]
            card?.contents=nil
        }
        super.viewWillMove(toSuperview:newSuperview)
    }
    private func display(_ points:[SessionPoint]) {
        session=points
        selectedCall=points.lastIndex(where:\.selected) ?? max(0,points.count-1)
        needsDisplay=true
    }
    func load(_ preview:TaskBreakdown?,_ previewSession:[SessionPoint]) {
        #if VERIFY
        if let preview {detail=preview;display(expanded ? previewSession:[]);return}
        #endif
        guard expanded || detail==nil,case let .native(job,_)=item,
              job.agent == .openAI || job.isGravity || job.isClaudeCode || (expanded && job.isGeminiCLI) else {return}
        loading=true;needsDisplay=true
        let amount=total,inspect=expanded,ticket=request
        canvas.controller.taskFiles(job) { [weak self] files in
            Self.reader.async { [weak self] in
                guard self != nil,!ticket.isCancelled else {return}
                let info=autoreleasepool {
                    if inspect {return SessionAnalysis.read(files,job:job,total:amount,cancelled:{ticket.isCancelled})}
                    return SessionAnalysis(detail:TaskProjection.group(files,job:job,total:amount,cancelled:{ticket.isCancelled}))
                }
                guard !ticket.isCancelled else {return}
                DispatchQueue.main.async {
                    guard let self,self.superview != nil,!ticket.isCancelled else {return}
                    self.loading=false;self.detail=self.detail ?? info.detail
                    self.display(info.points)
                }
            }
        }
    }
    private var chart:SessionChart {
        SessionChart(box:r(box.minX+19,box.minY+188,box.width-38,box.height-221),
                     points:session,current:selectedCall)
    }
    override func mouseDown(with event:NSEvent) {
        let at=convert(event.locationInWindow,from:nil)
        if openBox.contains(at) {
            removeFromSuperview()
            switch item {
            case .native(let job,_):canvas.controller.openClient(.native(job.agent))
            case .provider(let task):canvas.controller.openTask(task)
            }
        } else if closeBox.contains(at) || !box.contains(at) {removeFromSuperview()}
        else if expanded,let index=chart.index(at) {selectedCall=index;needsDisplay=true}
    }
    override func resetCursorRects() {
        for rect in [closeBox,openBox] {addCursorRect(rect,cursor:.pointingHand)}
        if expanded,!session.isEmpty {addCursorRect(chart.box,cursor:.pointingHand)}
    }
    override func scrollWheel(with event:NSEvent) {}
    private var card:CALayer?
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {
        layer?.backgroundColor=(canvas.isLightTheme ? rgb(0x0F172A,0.26):rgb(0x020712,0.64)).cgColor
        layer?.cornerRadius=18
        card=canvas.patch(card,box.insetBy(dx:-1,dy:-1),in:self,paint)
    }
    private func paint() {
        let c=canvas,b=box,x=b.minX+19,y=b.minY+10,width=b.width-38
        let cardBg:NSColor = OrbitTheme.current == .light ? rgb(0xFFFFFF,0.99):OrbitTheme.current == .warm ? rgb(0xFFFEFB,0.99):OrbitTheme.current == .dark ? rgb(0x1A1C20,0.99):rgb(0x141F2F,0.98)
        let cardBorder:NSColor = c.isLightTheme ? rgb(0x0F172A,0.14):rgb(0xDCEEFF,0.28)
        c.fill(b,cardBg,20,cardBorder)
        switch item {
        case .native(let job,_):c.logo(job.agent,x,y+3,19,job.isCodex)
        case .provider(let task):c.providerLogo(task.provider,x,y+3,19)
        }
        c.label(service+"  ↗",r(x+27,y,width-62,24),14,.semibold)
        c.symbol("xmark",closeBox,c.sub,13,.semibold)
        let when=item.start.map(hm) ?? "—"
        let interval=item.end.flatMap{end in item.start.map{elapsed(end.timeIntervalSince($0))}}
        let info=status+"  ·  "+when+(interval.map{"  ·  "+$0} ?? "")
        c.label(info,r(x+27,y+22,width-30,18),11,.medium,c.sub)
        c.fill(r(x,y+47,width,0.65),c.rule)
        let amount=exact(total)
        c.label(amount,r(x,y+55,width*0.68,29),amount.count>12 ? 18:23,.semibold,c.text,.left,true)
        c.label(tr("本次 Token","Task tokens"),r(x,y+84,width*0.6,17),11,.medium,c.sub)
        let rate=detail?.rate.map{String(format:"%.1f%%",$0)} ?? "—"
        c.label(rate,r(x+width*0.68,y+55,width*0.32,29),19,.semibold,c.mint,.right,true)
        c.label(tr("缓存命中率","Cache hits"),r(x+width*0.6,y+84,width*0.4,17),11,.medium,c.sub,.right)
        let progress=r(x,y+108,width,5)
        c.fill(progress,c.wash,2.5)
        if let n=detail?.rate,n>0 {c.fill(r(x,y+108,width*min(1,n/100),5),c.mint,2.5)}
        let items:[(String,Int?)]=[
            (tr("输入","Input"),detail?.input),(tr("输出","Output"),detail?.output),
            (tr("命中","Hit"),detail?.hit),(tr("未命中","Miss"),detail?.miss),
            (tr("调用","Calls"),detail?.calls),(tr("子任务","Subtasks"),detail?.children)]
        let columns=expanded ? 3:2
        let half=(width-CGFloat(columns-1)*22)/CGFloat(columns)
        for (i,pair) in items.enumerated() {
            let xx=x+CGFloat(i%columns)*(half+22),yy=y+123+CGFloat(i/columns)*(expanded ? 23:28)
            let count=exact(pair.1)
            c.label(pair.0,r(xx,yy,57,20),11,.medium,c.sub)
            c.label(count,r(xx+48,yy,half-48,20),count.count>10 ? 10:12,.semibold,c.text,.right,true)
        }
        let note=loading ? tr("读取中…","Reading…"):detail==nil ? tr("来源未提供可核对的分项","No verified breakdown available"):
            tr("输入含缓存命中，子任务不另外累加","Input includes cache hits · No subtask double count")
        c.label(note,r(x,b.maxY-30,width,18),10.5,.medium,c.muted,.center)
        var readings=[info,amount+" tokens",rate]+items.map{$0.0+" "+exact($0.1)}
        if expanded {readings.append(chart.draw(c,loading:loading,showCommand:service=="Claude Code" || service=="Codex"))}
        setAccessibilityValue(readings.joined(separator:" · "))
    }
}
