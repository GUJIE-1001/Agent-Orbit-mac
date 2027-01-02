import AppKit

private final class GalaxyWindow:NSWindow {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {true}
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown,!event.isARepeat,
           event.keyCode==53 || (event.keyCode==13 && event.modifierFlags.contains(.command)) {
            if let editor=firstResponder as? NSTextView,editor.hasMarkedText() {super.sendEvent(event);return}
            (contentView as? PulseStage)?.shrink()
            return
        }
        super.sendEvent(event)
    }
}

private final class PulseLabels:NSView {
    // A Retina backing store for the entire transparent overlay costs tens of
    // megabytes. Keep backing stores only for the small text rectangles.
    private final class Line:NSView {
        override var isFlipped:Bool {true}
        var value:NSAttributedString?
        var box=NSRect.zero
        override func draw(_ dirtyRect:NSRect) {value?.draw(in:box)}
    }
    private var lines=[Line]()
    override var isFlipped:Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    var english=Language.english
    var tokens="—",price="—",speed:String?
    func update(_ layout:PulseLayout,_ nodes:[PulseNode]) {
        let f=layout.font
        let w=bounds.width,pad=max(16,w*0.024)
        var index=0
        func text(_ s:String,_ box:NSRect,_ size:CGFloat,_ color:Int,_ right:Bool=true,_ numeric:Bool=false) {
            guard box.width>0 else {return}
            let style=NSMutableParagraphStyle()
            style.alignment=right ? .right:.left
            style.lineBreakMode = .byTruncatingTail
            let font=numeric ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium):NSFont.systemFont(ofSize:size,weight:.semibold)
            let value=NSAttributedString(string:s,attributes:[.font:font,.foregroundColor:rgb(color),.paragraphStyle:style])
            if index==lines.count {
                let line=Line(frame:.zero)
                lines.append(line);addSubview(line)
            }
            let line=lines[index],frame=box.integral
            index+=1
            let local=box.offsetBy(dx:-frame.minX,dy:-frame.minY)
            if line.frame != frame {line.frame=frame}
            if line.box != local || line.value != value {
                line.box=local;line.value=value;line.needsDisplay=true
            }
        }
        let x=w-pad-45
        text(tr("今日 ","Today ")+tokens+" tokens",r(x-340,pad,340,26),f+2,0xE2F4FF,true,true)
        text(tr("API 价格 ","API price ")+price,r(x-320,pad+f+9,320,24),f,0x84E7F7,true,true)
        if let speed {text(speed,r(x-230,pad+2*f+15,230,21),f-1,0x8FAFC3,true,true)}
        for (i,node) in nodes.enumerated() {
            let p=layout.points[i],left=i%2==0,offset=f+11
            let x=left ? 7:p.x+offset
            let width=left ? p.x-offset-7:w-x-7
            let ink=node.active ? node.state.ink:0x819FBB
            text(node.name,r(x,p.y-f-4,width,f+4),f,node.active ? 0xE3F3FF:0xACBED8,left)
            text(node.detail,r(x,p.y+1,width,f+5),f-1,ink,left,true)
        }
        while lines.count>index {lines.removeLast().removeFromSuperview()}
    }
}

final class PulseStage:NSView {
    override var isFlipped:Bool {true}
    private unowned let controller:Controller
    let sky=PulseSky(frame:.zero)
    private let labels=PulseLabels(frame:.zero)
    private var projection=PulseLayout(.zero,count:0)
    private weak var host:NSView?
    private var screenWindow:GalaxyWindow?
    private var previousOptions:NSApplication.PresentationOptions?
    private var compact=false,stopped=false
    private var timer:Timer?
    private var link:CADisplayLink?
    private var preferredFPS:Float=0
    private var lastFrame=0.0,lastRefresh=0.0
    private var clock:Float=2.38
    private var origin:CGPoint?
    private var fullButton:PulseButton?
    private var events=[PulseSignal]()
    // Keep the latest review target per service for the life of this view.
    // A burst of unrelated notices must not evict a green light.
    private var completions=[PulseSignal]()
    private(set) var reviewButtons=[PulseButton]()
    private var collapsed=[PulseSignal]()
    private(set) var nodes=[PulseNode]()
    private(set) var prompt:PulsePrompt?
    private(set) var branch:PulseBranch?
    private var drafts=[(PulseSignal,String)]()
    private var sending=[PulseSignal]()
    private var failed=[PulseSignal]()
    private var seenRequests=[PulseSignal]()
    private var current:[PulseSignal] {full ? controller.inbox.map(PulseSignal.request)+events:[]}
    private var reduce=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var timestamp:Double {ProcessInfo.processInfo.systemUptime}
    var full:Bool {screenWindow != nil}
    private var embeddedFrame:NSRect
    #if VERIFY
    var fixture:[PulseNode]?
    var fixtureUsage:(String,String,String?)?
    #endif

    init(_ controller:Controller,frame:NSRect) {
        self.controller=controller;embeddedFrame=frame
        super.init(frame:frame)
        wantsLayer=true
        layer?.masksToBounds=true
        layer?.cornerCurve = .continuous
        appearance=NSAppearance(named:.darkAqua)
        setAccessibilityLabel(tr("脉冲星河","Pulse Galaxy"))
        labels.wantsLayer=true
        addSubview(sky);addSubview(labels)
        NotificationCenter.default.addObserver(self,selector:#selector(changed(_:)),name:NSWindow.didChangeOcclusionStateNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(screenChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        resize()
    }
    required init?(coder:NSCoder){fatalError()}
    deinit {timer?.invalidate()}
    @objc private func changed(_ note:Notification) {
        guard let changed=note.object as? NSWindow,changed===window else {return}
        visibilityChanged()
    }
    @objc private func screenChanged() {
        guard let w=screenWindow,let s=w.screen ?? NSScreen.main else {return}
        w.setFrame(s.frame,display:true)
        resize()
    }
    func sync(frame:NSRect) {
        if !full {
            host=superview
            if frame != self.frame {self.frame=frame;resize()}
        }
        embeddedFrame=frame
        refresh()
        visibilityChanged()
    }
    private func resize() {
        layer?.cornerRadius=full ? 0:23
        sky.frame=bounds;labels.frame=bounds
        let pad=max(16,bounds.width*0.024)
        fullButton?.removeFromSuperview()
        let button=PulseButton(full ? tr("退出全屏","Exit fullscreen"):tr("全屏","Fullscreen"),
                              frame:r(bounds.width-pad-32,pad,32,32),color:rgb(0xB4D8EC),
                              icon:full ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right"){[weak self] in
            guard let self else {return}
            if self.full {self.shrink()} else {self.expand(screen:self.window?.screen,fromCompact:false)}
        }
        fullButton=button;addSubview(button)
        refresh()
        render()
    }
    func expand(screen:NSScreen?,fromCompact:Bool) {
        guard !full,!stopped,let display=screen ?? NSScreen.main else {return}
        host=superview;compact=fromCompact
        let w=GalaxyWindow(contentRect:display.frame,styleMask:.borderless,backing:.buffered,defer:false)
        screenWindow=w
        controller.takeGalaxyAlerts()
        w.isReleasedWhenClosed=false
        w.backgroundColor = .black
        w.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        w.title=tr("脉冲星河","Pulse Galaxy")
        removeFromSuperview()
        w.contentView=self
        frame=NSRect(origin:.zero,size:display.frame.size)
        #if !VERIFY
        previousOptions=NSApp.presentationOptions
        NSApp.presentationOptions=[.autoHideMenuBar,.autoHideDock]
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
        #endif
        resize();visibilityChanged()
    }
    private func leaveScreen() {
        guard let w=screenWindow else {return}
        screenWindow=nil
        if let previousOptions {NSApp.presentationOptions=previousOptions;self.previousOptions=nil}
        w.orderOut(nil);w.contentView=nil
    }
    func shrink(opening:PulseSignal?=nil) {
        guard full else {return}
        remember()
        let pending=current.compactMap { signal -> InboxItem? in
            guard case .request(let request)=signal,signal != opening,
                  !collapsed.contains(signal),!sending.contains(signal) else {return nil}
            return request
        }
        prompt?.removeFromSuperview();prompt=nil;branch=nil
        events.removeAll();collapsed.removeAll();seenRequests.removeAll()
        completions.removeAll()
        syncReviewButtons()
        leaveScreen()
        if compact {
            controller.show(.mini)
            if opening==nil {controller.restoreGalaxyAlerts(pending)}
            return
        }
        frame=embeddedFrame
        host?.addSubview(self)
        #if !VERIFY
        controller.presentation.main?.makeKeyAndOrderFront(nil)
        #endif
        resize();visibilityChanged()
        if opening==nil {controller.restoreGalaxyAlerts(pending)}
    }
    func stop() {
        stopped=true
        stopClock()
        leaveScreen()
        removeFromSuperview()
    }
    private var visible:Bool {
        !stopped && !NSApp.isHidden && window?.isMiniaturized==false && window?.occlusionState.contains(.visible)==true
    }
    private func stopClock() {
        timer?.invalidate();timer=nil
        link?.invalidate();link=nil
        lastFrame=0;preferredFPS=0
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopClock()
        if window != nil {visibilityChanged()}
    }
    func visibilityChanged() {
        #if !VERIFY
        guard visible else {stopClock();sky.releaseSurfaces();return}
        let busy=nodes.contains{$0.active} || branch != nil || origin != nil
        let low=ProcessInfo.processInfo.isLowPowerModeEnabled
        let fps:Float=reduce ? 2:!sky.accelerated ? 6:!busy ? 10:low ? 30:60
        guard preferredFPS != fps else {return}
        if fps>=30 {
            timer?.invalidate();timer=nil
            let display=link ?? displayLink(target:self,selector:#selector(step(_:)))
            display.preferredFrameRateRange=CAFrameRateRange(minimum:fps,maximum:fps,preferred:fps)
            if link==nil {
                link=display
                display.add(to:.main,forMode:.common)
            }
        } else {
            stopClock()
            let timer=Timer(timeInterval:1/Double(fps),repeats:true){[weak self] _ in self?.tick(CACurrentMediaTime())}
            self.timer=timer
            RunLoop.main.add(timer,forMode:.common)
        }
        lastFrame=0;preferredFPS=fps
        #endif
    }
    @objc private func step(_ display:CADisplayLink) {tick(display.targetTimestamp)}
    private func tick(_ frameTime:Double) {
        guard visible else {visibilityChanged();return}
        let dt:Float=lastFrame==0 ? 0:Float(min(0.10,max(0,frameTime-lastFrame)))
        lastFrame=frameTime
        if timestamp-lastRefresh>=0.5 {refresh();visibilityChanged()}
        if !reduce {
            let busy=nodes.contains{$0.active} || branch != nil
            clock+=dt*(busy ? 1:0.36)
            if origin==nil {sky.scene.yaw+=dt*(busy ? 0.18:0.064)}
            render()
        }
    }
    #if VERIFY
    func settleBranch() {branch?.start=timestamp-1;render()}
    #endif
    func render() {
        #if !VERIFY
        guard visible else {return}
        #endif
        let now=timestamp
        if let b=branch,b.retracting && (reduce || b.progress(now)<=0) {branch=nil}
        if let b=branch,!b.retracting,let prompt {
            let alpha=reduce ? 1:CGFloat(min(1,max(0,(b.progress(now)-0.78)/0.22)))
            if prompt.alphaValue != alpha {prompt.alphaValue=alpha}
        }
        sky.scene.update(projection,nodes:nodes,branch:branch,time:clock,now:now,reduce:reduce)
        sky.present()
    }
    private func telemetry(_ signals:[PulseSignal])->[PulseNode] {
        let c=controller
        let active=c.jobs.map{ServiceCard.native($0.agent)}+c.journal.active.map{.provider($0.provider)}
        var cards=[ServiceCard?]()
        func add(_ card:ServiceCard?) {
            if !cards.contains(card) {cards.append(card)}
        }
        // Keep positions stable across ordering and rate changes. Idle historical
        // services stay off the stage unless their app is open.
        for card in c.presentation.edgeCards+active {add(card)}
        for card in c.services.cards where c.liveText(card) != nil {add(card)}
        for item in signals {add(item.card)}
        // A short-lived hook can be the only source of a node. Keep the
        // anchor stable until the last branch has returned to it.
        if signals.isEmpty,let prompt {add(prompt.signal.card)}
        if let branch,branch.retracting,branch.progress(timestamp)>0 {
            for node in nodes {add(node.card)}
        }
        let old=nodes.map(\.card)
        cards=old.filter{cards.contains($0)}+cards.filter{!old.contains($0)}
        return cards.map{card in
            let signal=signals.first{$0.card==card}
            let rate:Double?
            switch card {
            case .native(let a):rate=c.output.rate(a)
            case .provider(let id):rate=c.output.rate(provider:id)
            case nil:rate=nil
            }
            let count=active.filter{$0==card}.count
            let hot=(rate ?? 0)>0 || count>0
            let live=card.flatMap{c.liveText($0)}
            var name=card?.name ?? signal?.name ?? "CLI"
            if card == .native(.openAI),c.jobs.contains(where:{$0.isCodex}) {name="Codex"}
            if count>1 {name+=" ×\(count)"}
            let detail=live ?? (hot ? tr("运行中","Running"):tr("空闲","Idle"))
            return PulseNode(card:card,name:name,detail:detail,rate:rate ?? 0,working:hot,state:.normal)
        }
    }
    func receive(_ notice:Notice) {
        guard full,let item=PulseSignal(notice),!events.contains(item) else {return}
        if item.state == .success || item.state == .failure {
            completions.removeAll{$0.card==item.card}
        }
        if item.state == .success {
            events.removeAll{$0.card==item.card && $0.state == .failure}
            completions.append(item)
            return
        }
        if item.state == .failure {
            events.removeAll { $0.card==item.card && !$0.urgent && $0.state != .failure }
        }
        if events.count>=8 {events.removeFirst()}
        events.append(item)
    }

    // Read the existing quota snapshot independently of notification cooldown.
    // A missing, stale or expired reading alone never marks a task as failed.
    private func exhausted(_ card:ServiceCard?) -> Bool {
        guard let card else {return false}
        switch card {
        case .native(let agent):
            guard let q=controller.overviewQuota(agent),(0...900).contains(-q.date.timeIntervalSinceNow) else {return false}
            return q.limits(agent).contains{$0.fresh && $0.left==0}
        case .provider(let id):
            guard controller.providers.problems[id]==nil,let q=controller.providers.readings[id],
                  (0...900).contains(-q.date.timeIntervalSinceNow) else {return false}
            if id == .deepseek,q.available==false,let balance=q.balance,balance<=0 {return true}
            return q.quotaWindows.contains{$0.left==0}
        }
    }
    func refresh() {
        guard !stopped else {return}
        lastRefresh=timestamp
        reduce=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        events.removeAll { item in
            if case .alert(let card,_,true)=item {return !exhausted(card)}
            return false
        }
        let live=controller.inbox.map(PulseSignal.request)
        let signals=full ? live+events:[]
        collapsed.removeAll{!signals.contains($0)}
        sending.removeAll{!live.contains($0)}
        failed.removeAll{!live.contains($0)}
        drafts.removeAll{!live.contains($0.0)}
        var next=telemetry(full ? signals+completions:signals)
        var (tokens,price)=controller.pulseUsage()
        var speed=controller.liveText()
        #if VERIFY
        if let fixture {next=fixture}
        if let fixtureUsage {(tokens,price,speed)=fixtureUsage}
        #endif
        let available=signals.filter{!collapsed.contains($0)}
        let previous=prompt?.signal
        let incoming=available.first{$0.urgent && !seenRequests.contains($0)}
        seenRequests=signals.filter(\.urgent)
        let selected:PulseSignal?
        if let incoming,previous?.urgent != true {selected=incoming}
        else if let previous,available.contains(previous) {selected=previous}
        else {selected=available.first}
        for i in next.indices where full {
            let card=next[i].card
            let matches=signals.filter{$0.card==card}
            let done=completions.first{$0.card==card}
            let choice=selected?.card==card ? selected:nil
            let request=choice?.urgent==true ? choice:matches.first(where:{$0.urgent})
            let fault=matches.last(where:{$0.state == .failure})
            if let s=request ?? fault ?? done ?? choice ?? matches.last {
                next[i].state=s.state
                next[i].detail=s.state == .success ? tr("已完成 · 点击验收","Done · Review"):s.heading
            }
            if !next[i].waiting && next[i].state != .failure && exhausted(card) {
                next[i].state = .failure
                next[i].detail=tr("额度耗尽","Quota exhausted")
            }
        }
        let reflow=projection.size != bounds.size || projection.points.count != next.count
        if reflow {projection=PulseLayout(bounds.size,count:next.count)}
        let changed=reflow || nodes != next
        nodes=next
        if changed || tokens != labels.tokens || price != labels.price || speed != labels.speed || labels.english != Language.english {
            labels.english=Language.english
            labels.tokens=tokens;labels.price=price;labels.speed=speed
            labels.update(projection,nodes)
            let names=nodes.map{$0.name+" "+$0.detail}
            setAccessibilityLabel(([tr("脉冲星河","Pulse Galaxy"),tokens+" tokens",tr("API 价格 ","API price ")+price]+names).joined(separator:" · "))
        }
        syncReviewButtons()
        show(selected,signals)
        if reduce {render()}
    }
    private func remember() {
        guard let prompt,let field=prompt.editor,current.contains(prompt.signal) else {return}
        drafts.removeAll{$0.0==prompt.signal}
        drafts.append((prompt.signal,field.stringValue))
    }
    private func show(_ item:PulseSignal?,_ signals:[PulseSignal]) {
        guard prompt?.signal != item else {position(signals);return}
        remember()
        prompt?.removeFromSuperview();prompt=nil
        if branch != nil {branch?.start=timestamp;branch?.retracting=true}
        guard let item else {return}
        let panel=PulsePrompt(item,stage:self,width:item.answers != nil ? 204:184)
        panel.editor?.stringValue=drafts.first{$0.0==item}?.1 ?? ""
        if sending.contains(item) {panel.feedback(tr("已发送，等待客户端确认","Sent · awaiting confirmation"),locked:true)}
        if failed.contains(item) {panel.feedback(tr("未能确认，请检查原窗口","Unconfirmed · check original window"),locked:false)}
        prompt=panel;addSubview(panel)
        position(signals)
    }
    private func position(_ signals:[PulseSignal]) {
        guard let prompt,let i=signals.firstIndex(of:prompt.signal) else {return}
        prompt.updatePage(i,signals.count)
        let layout=projection
        guard let index=nodes.firstIndex(where:{$0.card==prompt.signal.card}) else {return}
        let origin=layout.points[index],place=layout.attachment(index,panel:prompt.frame.size)
        if prompt.frame.origin != place.frame.origin {prompt.setFrameOrigin(place.frame.origin)}
        let state=prompt.signal.state
        if branch?.retracting != false || branch?.from != origin || branch?.state != state {
            branch=PulseBranch(from:origin,to:place.tip,start:timestamp,state:state)
            prompt.alphaValue=reduce ? 1:0
        } else {branch?.to=place.tip}
    }
    func cycle(_ panel:PulsePrompt) {
        let signals=current
        guard panel===prompt,let i=signals.firstIndex(of:panel.signal),signals.count>1 else {return}
        let item=signals[(i+1)%signals.count]
        collapsed.removeAll{$0==item}
        show(item,signals);refresh()
    }
    func collapse(_ panel:PulsePrompt) {
        guard panel===prompt else {return}
        if panel.signal.urgent {collapsed.append(panel.signal)}
        else {events.removeAll{$0==panel.signal}}
        refresh()
    }
    private var reviewTargets=[PulseSignal]()
    private func syncReviewButtons() {
        let ready=completions.filter{item in nodes.contains{$0.card==item.card && $0.state == .success}}
        if ready != reviewTargets {
            reviewButtons.forEach{$0.removeFromSuperview()}
            reviewTargets=ready
            reviewButtons=ready.map { item in
                let button=PulseButton("",frame:.zero,color:.clear){[weak self] in self?.review(item)}
                addSubview(button,positioned:.above,relativeTo:labels)
                return button
            }
        }
        guard !ready.isEmpty else {return}
        let layout=projection
        for (signal,button) in zip(ready,reviewButtons) {
            guard let index=nodes.firstIndex(where:{$0.card==signal.card}) else {continue}
            let p=layout.points[index],title=signal.name+tr(" · 返回验收"," · Review work")
            let width=min(175,(p.x<layout.center.x ? p.x:bounds.width-p.x)+25)
            button.frame=r(p.x<layout.center.x ? p.x+25-width:p.x-25,p.y-25,width,50)
            button.setAccessibilityLabel(title)
            button.toolTip=title
        }
    }
    private func review(_ signal:PulseSignal) {
        guard full,!stopped,controller.page == .pulse,completions.contains(signal),
              nodes.contains(where:{$0.card==signal.card && $0.state == .success}) else {return}
        completions.removeAll{$0==signal}
        shrink(opening:signal)
        switch signal {
        case .task(let task):controller.openTask(task)
        case .result(let result):controller.reviewCompletion(result.job)
        default:break
        }
    }
    func perform(_ panel:PulsePrompt,_ action:InboxItem.Action) {
        let signal=panel.signal
        guard full,!stopped,controller.page == .pulse,panel===prompt,current.contains(signal) else {return}
        if action == .open,signal.actions.contains(.open) {
            events.removeAll{$0==signal}
            shrink(opening:signal)
            switch signal {
            case .request(.desktop(let request)):controller.openRequest(request)
            case .request(.client(let task)),.task(let task):controller.openTask(task)
            case .result(let result):controller.reviewCompletion(result.job)
            case .alert(let card,_,_):controller.openClient(card)
            default:break
            }
            refresh()
            return
        }
        guard !sending.contains(signal),case .request(let request)=signal else {return}
        let answer=panel.editor?.stringValue.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        switch (request,action) {
        case (.hook(let p),.allow),(.hook(let p),.deny):
            guard p.kind == .permission else {return}
            controller.resolveInteractive(p,decision:action == .allow ? .allow:.deny)
        case (.hook(let p),.reply):
            guard p.kind == .question,!answer.isEmpty else {return}
            controller.resolveInteractive(p,decision:.reply(answer))
        case (.desktop(.permission(let req)),.allow),(.desktop(.permission(let req)),.deny):
            guard signal.actions.contains(action) else {return}
            controller.decidePermission(req,approve:action == .allow){[weak self] in
                guard let self,!self.stopped,self.controller.inbox.contains(request) else {return}
                if !self.failed.contains(signal) {self.failed.append(signal)}
                if self.prompt?.signal==signal {
                    self.prompt?.feedback(tr("未能确认，请检查原窗口","Unconfirmed · check original window"),locked:false)
                }
                self.refresh()
            }
        case (.desktop(let item),.reply):
            guard item.inlineQuestion != nil,CodexAnswerForm.validAnswer(answer) else {return}
            failed.removeAll{$0==signal}
            sending.append(signal)
            panel.feedback(tr("正在核对问题…","Checking question…"),locked:true)
            #if !VERIFY
            item.replyInPlace(answer,stillPending:{[weak self] in
                guard let self else {return false}
                return !self.stopped && self.full && self.controller.page == .pulse && self.current.contains(signal)
            }){[weak self] ok in
                guard let self,!self.stopped,self.controller.inbox.contains(request) else {return}
                if !ok {
                    self.sending.removeAll{$0==signal}
                    if !self.failed.contains(signal) {self.failed.append(signal)}
                }
                if self.prompt?.signal==signal {
                    if ok {self.prompt?.feedback(tr("已发送，等待客户端确认","Sent · awaiting confirmation"),locked:true)}
                    else {self.prompt?.feedback(tr("未能确认，请检查原窗口","Unconfirmed · check original window"),locked:false)}
                }
                self.refresh()
            }
            #endif
        default:return
        }
        refresh()
    }

    override func mouseDown(with event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil)
        let layout=projection
        if full,let i=layout.points.firstIndex(where:{hypot($0.x-p.x,$0.y-p.y)<25}),
           let signal=current.first(where:{$0.card==nodes[i].card}) {
            collapsed.removeAll{$0==signal}
            show(signal,current);refresh();return
        }
        if event.clickCount==2 {sky.scene.yaw=0.27;sky.scene.pitch = -0.29;render();return}
        origin=p
        visibilityChanged()
    }
    override func mouseDragged(with event:NSEvent) {
        guard let origin else {return}
        let p=convert(event.locationInWindow,from:nil)
        sky.scene.yaw+=Float(p.x-origin.x)*0.009
        sky.scene.pitch=min(1.45,max(-1.45,sky.scene.pitch-Float(p.y-origin.y)*0.009))
        self.origin=p;render()
    }
    override func mouseUp(with event:NSEvent) {origin=nil}
}
