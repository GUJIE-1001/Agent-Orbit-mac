import AppKit

final class IslandView:NSView {
    unowned let controller:Controller
    private var targets=[(NSRect,()->Void)]()
    private var icons=[String:NSImage]()
    private var drawnPage:Page?
    private var columns=[NSScrollView]()
    private var probe:ChartProbe?
    var w:CGFloat {bounds.width}
    var h:CGFloat {bounds.height}
    var top:CGFloat {controller.top}
    var wing:CGFloat {(w-controller.cutout)/2}
    let text=NSColor.white
    let sub=rgb(0xDCE2ED,0.82)
    let muted=rgb(0xD2DAE7,0.68)
    let rule=rgb(0xFFFFFF,0.14)
    let wash=rgb(0xFFFFFF,0.07)
    let mint=rgb(0x70E6DC)
    let gold=rgb(0xFFCA7D)
    var page:Page {controller.page}
    var snapshot:Snapshot {controller.data}
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    init(_ c:Controller) {
        controller=c
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder:NSCoder){fatalError()}
    override func accessibilityPerformPress()->Bool {controller.toggle();return true}
    override func mouseDown(with event:NSEvent) {click(convert(event.locationInWindow,from:nil))}
    func click(_ p:CGPoint) {
        if (window as? TopPanel)?.closing==true {return}
        if drawnPage != page || targets.isEmpty || needsDisplay {updateLayer()}
        for (r,action) in targets.reversed() where r.contains(p) {action();return}
    }
    override func rightMouseDown(with event:NSEvent) {controller.show(.preferences)}
    override func resetCursorRects() {
        for (rect,_) in targets {addCursorRect(rect,cursor:.pointingHand)}
    }
    func tap(_ r:NSRect,_ f:@escaping ()->Void){targets.append((r,f))}
    func fill(_ rect:NSRect,_ color:NSColor,_ rad:CGFloat=0,_ edge:NSColor?=nil) {
        let p=NSBezierPath(roundedRect:rect,xRadius:rad,yRadius:rad)
        color.setFill();p.fill()
        if let edge=edge {edge.setStroke();p.lineWidth=1;p.stroke()}
    }
    func grad(_ rect:NSRect,_ a:NSColor,_ b:NSColor,_ radius:CGFloat) {
        NSGradient(starting:a,ending:b)?.draw(in:NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius),angle:90)
    }
    @discardableResult func label(_ value:String,_ rect:NSRect,_ size:CGFloat,_ weight:NSFont.Weight = .regular,_ color:NSColor?=nil,_ align:NSTextAlignment = .left,_ digits:Bool=false) -> CGFloat {
        let font=digits ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
        let p=NSMutableParagraphStyle()
        p.alignment=align
        p.lineBreakMode = .byTruncatingTail
        let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color ?? text,.paragraphStyle:p]
        let measure=(value as NSString).size(withAttributes:attrs)
        let box=r(rect.minX,(rect.midY-measure.height/2).rounded(.down),rect.width,ceil(measure.height)+2)
        (value as NSString).draw(in:box,withAttributes:attrs)
        return min(measure.width,rect.width)
    }
    func symbol(_ name:String,_ box:NSRect,_ color:NSColor,_ size:CGFloat=15,_ weight:NSFont.Weight = .medium) {
        let conf=NSImage.SymbolConfiguration(pointSize:size,weight:weight).applying(.init(paletteColors:[color]))
        guard let im=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(conf) else {return}
        let scale=min(1,min(box.width/im.size.width,box.height/im.size.height))
        let a=im.size.width*scale,b=im.size.height*scale
        im.draw(in:r(box.midX-a/2,box.midY-b/2,a,b),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    func logo(_ a:Agent,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ codex:Bool=false) {
        let rect=r(x,y,size,size)
        if codex {
            grad(rect,rgb(0x54ADFF),rgb(0x305AFF),size*0.27)
            let path=NSBezierPath()
            path.lineWidth=max(1.35,size*0.062)
            path.lineCapStyle = .round;path.lineJoinStyle = .round
            func pt(_ a:CGFloat,_ b:CGFloat)->NSPoint{NSPoint(x:x+a*size,y:y+b*size)}
            path.move(to:pt(0.25,0.29));path.line(to:pt(0.42,0.47));path.line(to:pt(0.25,0.64))
            path.move(to:pt(0.48,0.71));path.line(to:pt(0.74,0.71))
            NSColor.white.setStroke();path.stroke()
            return
        }
        let name=a == .openAI ? "openai-white" : a.rawValue.lowercased()
        if icons[name]==nil,let u=Bundle.main.url(forResource:name,withExtension:"png") {icons[name]=NSImage(contentsOf:u)}
        if let im=icons[name] {
            im.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
        } else {label(String(a.rawValue.prefix(1)),rect,size*0.7,.bold,text,.center)}
    }
    // A Retina page spans several MiB. Keep pixels out of the malloc cache.
    // The last image owner unmaps them, including when a transition is interrupted.
    func image(in box:NSRect,_ paint:()->Void)->CGImage? {
        let scale=window?.backingScaleFactor ?? 2
        let width=Int(box.width*scale),height=Int(box.height*scale)
        let format=CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let stride=(width*4+63) & ~63, length=stride*height
        guard width>0,height>0,let pixels=mmap(nil,length,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0),
              pixels != MAP_FAILED else {return nil}
        guard let provider=CGDataProvider(dataInfo:nil,data:pixels,size:length,releaseData:{ _,p,n in
            munmap(UnsafeMutableRawPointer(mutating:p),n)
        }) else {munmap(pixels,length);return nil}
        let space=CGColorSpaceCreateDeviceRGB()
        guard let cg=CGContext(data:pixels,width:width,height:height,bitsPerComponent:8,
            bytesPerRow:stride,space:space,bitmapInfo:format) else {return nil}
        NSGraphicsContext.saveGraphicsState()
        cg.translateBy(x:0,y:CGFloat(height))
        cg.scaleBy(x:scale,y:-scale)
        cg.translateBy(x:-box.minX,y:-box.minY)
        NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        cg.flush()
        return CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:stride,
                       space:space,bitmapInfo:CGBitmapInfo(rawValue:format),provider:provider,
                       decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    }

    private var memoryLayer:CALayer?
    private var totalsLayer:CALayer?
    private var memoryBox:NSRect {r(w-wing+10,0,wing-132,top)}
    private var totalsBox:NSRect {r(44,top+192,w-88,109)}
    func patch(_ current:CALayer?,_ box:NSRect,in host:NSView?=nil,_ paint:()->Void)->CALayer? {
        let view=host ?? self
        guard let parent=view.layer else {return nil}
        let item=current ?? CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if item.superlayer !== parent {parent.addSublayer(item)}
        item.contentsScale=parent.contentsScale
        item.frame=view.convertToLayer(box.integral)
        item.contents=image(in:box.integral,paint)
        CATransaction.commit()
        return item
    }
    func updateMemory() {
        guard page.dashboard,drawnPage==page,(window as? TopPanel)?.closing != true else {return}
        memoryLayer=patch(memoryLayer,memoryBox,drawMemory)
    }
    func updateTokens() {
        guard drawnPage==page,(window as? TopPanel)?.closing != true else {return}
        switch page {
        case .desk:totalsLayer=patch(totalsLayer,totalsBox,drawTotals)
        case .tasks:
            for column in columns {
                (column.documentView as? TaskDocument)?.refresh()
            }
        case .tokens,.banner:controller.redraw()
        default:break
        }
    }
    private func clearPatches() {
        memoryLayer?.removeFromSuperlayer();memoryLayer=nil
        totalsLayer?.removeFromSuperlayer();totalsLayer=nil
    }
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {
        guard let layer,(window as? TopPanel)?.closing != true else {return}
        autoreleasepool {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if drawnPage != page {clearPatches()}
            layer.contentsScale=window?.backingScaleFactor ?? 2
            layer.contents=render()
            if page.dashboard {updateMemory()}
            if page == .desk {updateTokens()}
            syncProbe()
            CATransaction.commit()
            window?.invalidateCursorRects(for:self)
        }
    }
    func releaseSurface() {
        clearPatches()
        columns.forEach{$0.removeFromSuperview()};columns.removeAll()
        probe?.removeFromSuperview();probe=nil
        targets.removeAll();drawnPage=nil
        chart=nil;window?.acceptsMouseMovedEvents=false
        layer?.removeAnimation(forKey:"tab")
        layer?.contents=nil
    }
    func prepareLists() {
        if page != .tasks {
            columns.forEach{$0.removeFromSuperview()};columns.removeAll()
        } else {
            for i in 0...1 {
                let box=columnFrame(i)
                if columns.count<=i {
                    let scroll=NSScrollView(frame:box)
                    scroll.drawsBackground=false
                    scroll.borderType = .noBorder
                    scroll.hasHorizontalScroller=false
                    scroll.hasVerticalScroller=true
                    scroll.autohidesScrollers=true
                    scroll.scrollerStyle = .overlay
                    scroll.scrollerKnobStyle = .light
                    scroll.horizontalScrollElasticity = .none
                    scroll.verticalScrollElasticity = .automatic
                    scroll.automaticallyAdjustsContentInsets=false
                    scroll.lineScroll=18
                    let document=TaskDocument(self,recent:i==1)
                    scroll.documentView=document
                    document.track(scroll.contentView)
                    columns.append(scroll)
                    addSubview(scroll)
                }
                let scroll=columns[i]
                scroll.frame=box
                let rows=i==1 ? controller.recent.count:controller.jobs.count
                scroll.documentView?.setFrameSize(NSSize(width:scroll.contentSize.width,height:max(box.height,CGFloat(rows)*rowHeight)))
                (scroll.documentView as? TaskDocument)?.refresh()
            }
        }
    }
    private func syncProbe() {
        window?.acceptsMouseMovedEvents = chart != nil && page == .tokens
        if let chart=chart,page == .tokens {
            let item=probe ?? ChartProbe(self)
            if probe==nil {addSubview(item);probe=item}
            item.frame=chart.box.insetBy(dx:-10,dy:-12)
            item.reset()
        } else {probe?.removeFromSuperview();probe=nil}
    }
    func updateClocks() {
        (columns.first?.documentView as? TaskDocument)?.refresh()
    }
    var chart:Plot?
    private func render()->CGImage? {
        targets.removeAll(keepingCapacity:true)
        drawnPage=page
        chart=nil
        return image(in:bounds) {
            guard let cg=NSGraphicsContext.current?.cgContext else {return}
            cg.saveGState()
            self.background(cg)
            switch self.page {
            case .mini:self.mini()
            case .desk:self.header();self.overview()
            case .tasks:self.header();self.tasks()
            case .tokens:self.header();self.tokens()
            case .preferences:self.settings()
            case .banner:self.banner()
            }
            cg.restoreGState()
        }
    }
    private func background(_ cg:CGContext) {
        let path=page.outline(bounds.size)
        cg.addPath(path);cg.clip()
        if page == .mini {fill(bounds,.black);return}
        let solid=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let color: (Int,CGFloat)->NSColor={hex,alpha in rgb(hex,solid ? 1:alpha)}
        let stop=min(0.44,(top+7)/h)
        gradient(cg,[.black,.black,color(0x020306,0.95),color(0x090D14,0.70),color(0x10151F,0.49),color(0x181D28,0.43)],
                 [0,stop,stop+(1-stop)*0.18,stop+(1-stop)*0.48,stop+(1-stop)*0.83,1],
                 CGPoint.zero,CGPoint(x:0,y:h))
        // Two shallow reflections follow the glass bevel, fading out at the top.
        cg.saveGState()
        cg.addPath(path);cg.setLineWidth(2.4);cg.replacePathWithStrokedPath();cg.clip()
        gradient(cg,[.clear,.clear,rgb(0xE2F3FF,0.11),rgb(0xD6E4FF,0.23)],[0,stop,0.74,1],
                 .zero,CGPoint(x:0,y:h))
        gradient(cg,[.clear,rgb(0xD4EEFF,0.43),.clear,.clear,rgb(0xFFFFFF,0.33),.clear],
                 [0,0.19,0.4,0.7,0.89,1],CGPoint(x:0,y:h),CGPoint(x:w,y:h+0.35*w))
        cg.restoreGState()
        cg.saveGState()
        cg.clip(to:r(0,0,w,top+1))
        fill(r(0,0,w,top+1),.black)
        cg.restoreGState()
    }
    private func mini() {
        let a=controller.focus,q=snapshot.quota(a)
        let limit=q?.limits(a).first ?? q?.first
        let jobs=controller.jobs
        let others=Agent.allCases.filter{item in item != a && jobs.contains{$0.agent==item}}
        let x=page.shoulder+12+CGFloat(others.count)*5
        let cy=top/2
        for (idx,agent) in others.enumerated() {
            let pos=x-9-CGFloat(others.count-1-idx)*6
            fill(r(pos-1,cy-5,17,17),.black,8.5)
            logo(agent,pos,cy-4,15)
        }
        fill(r(x-1.6,cy-11,21,21),.black,10.5)
        logo(a,x,cy-(others.isEmpty ? 9:11),18)
        let left=r(x+22,0,wing-x-22,top)
        let right=r(w-wing+4,0,wing-page.shoulder-10,top)
        if let limit {
            label("\(limit.left)%",left,left.width<40 ? 11.5:13.5,.semibold,limit.left<=10 ? gold:text,.center)
            label(shortRemaining(limit.reset),right,12.5,.medium,text,.center,true)
        } else {
            let over=a == .gemini && (snapshot.geminiCount ?? 0)>0 && -(snapshot.geminiSample ?? .distantPast).timeIntervalSinceNow<86400
            label(over ? tr("超限","Limit"):"—",left,12,.semibold,over ? gold:sub,.center)
            if controller.jobs.isEmpty {label(tr("概览","Overview"),right,11.5,.medium,sub,.center)}
            else {wave(right.midX-16,cy);label("\(controller.jobs.count)",r(right.midX+2,0,20,top),13,.semibold,mint,.center)}
        }
        tap(bounds){[unowned self] in controller.show(.desk)}
        if let item=controller.pendingRequest {
            fill(right,.black)
            if item.agent==a {
                symbol(item.symbol,r(right.midX-28,0,19,top),gold,14)
                label(item.action,r(right.midX-7,0,38,top),12,.semibold,gold,.center)
            } else {
                logo(item.agent,right.midX-21,cy-8,16,item.codex)
                symbol(item.symbol,r(right.midX+2,0,20,top),gold,14)
            }
            tap(right){[unowned self] in controller.openRequest(item)}
        }
    }
    func wave(_ x:CGFloat,_ y:CGFloat) {
        for (i,height) in [5.0,10,15,8,5].enumerated() {
            fill(r(x+CGFloat(i)*3.2,y-height/2,1.8,height),mint,0.9)
        }
    }
    private func header() {
        let pad:CGFloat=43
        let width=min(231,wing-pad-9)
        let bar=r(pad,(top-30)/2,width,30)
        fill(bar,rgb(0x151518),12)
        let tabs:[(Page,String,String)]=[(.desk,"house",tr("概览","Home")),(.tasks,"text.bubble",tr("任务","Tasks")),(.tokens,"chart.xyaxis.line", "Token")]
        for (i,item) in tabs.enumerated() {
            let seg=r(bar.minX+2+CGFloat(i)*(width-4)/3,bar.minY+2,(width-4)/3,26)
            let active=page==item.0
            if active {fill(seg,rgb(0x343438),10,rule)}
            let title=width<208 ? "":item.2
            let center=title.isEmpty ? seg.midX:seg.midX-(Language.english || i==2 ? 19:16)
            symbol(item.1,r(center-9,seg.minY,18,26),active ? text:sub,12.5)
            label(title,r(center+12,seg.minY,seg.maxX-center-14,26),12,.medium,active ? text:sub)
            if i==1 && !controller.jobs.isEmpty {fill(r(seg.maxX-8,seg.minY+4,4,4),mint,2)}
            tap(seg){[unowned self] in controller.show(item.0)}
        }
        let gear=r(w-pad-67,0,33,top)
        let close=r(w-pad-31,0,34,top)
        symbol("gearshape",gear,sub,14)
        symbol("chevron.up",close,sub,13)
        tap(gear){[unowned self] in controller.show(.preferences)}
        tap(close){[unowned self] in controller.show(.mini)}
        tap(memoryBox){[unowned self] in controller.toggleMemory()}
    }
    private func drawMemory() {
        guard let m=controller.memory else {return}
        let box=memoryBox
        let tint=m.pressure == 4 ? rgb(0xFF908C):m.pressure == 2 ? gold:sub
        let info=controller.detail ? m.details:m.value
        let n=label(info,box,controller.detail ? 10.5:12,.medium,sub,.right,true)
        if n+23<box.width {symbol("memorychip",r(box.maxX-n-25,0,19,top),tint,12.5)}
    }
    func stamp(_ date:Date?)->String {
        guard let date else {return "—"}
        if Calendar.current.isDateInToday(date) {return hm(date)}
        let c=Calendar.current.dateComponents([.month,.day],from:date)
        return "\(c.month!)/\(c.day!) "+hm(date)
    }
    private func clientTitle(_ agent:Agent,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat) {
        let google=agent == .gemini,ag=google && controller.showingGravity
        let plan=controller.membership(agent)
        let googlePlan=google && !ag && plan?.hasPrefix("Ultra")==true && controller.overviewQuota(agent)?.second != nil
        let verify=googlePlan && plan=="Ultra"
        let badge=verify ? "Ultra ↗":plan ?? (ag ? "":tr("未识别","Unknown"))
        let name=ag ? "Antigravity":agent.rawValue
        let end=x+width-(google ? 58:30)
        let badgeSize:CGFloat=ag || (google && badge.count>6) ? 10:11
        let badgeWidth=badge.isEmpty ? 0:ceil((badge as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:badgeSize,weight:.medium)]).width)+9
        let space=end-x-32-badgeWidth
        let natural=(name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:17,weight:.semibold)]).width
        let size=min(17,floor(17*(space-1)/natural*2)/2)
        if ag {
            if icons["agy"]==nil {
                let resource="Contents/Resources/AntigravityLogo.bundle/Assets.xcassets/logo_antigravity_color.imageset/logo_antigravity_color_2x.png"
                icons["agy"]=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.gemini.bundle)
                    .flatMap{NSImage(contentsOf:$0.appendingPathComponent(resource))}
            }
            if let icon=icons["agy"] {
                icon.draw(in:r(x,y+3,21,21),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            } else {symbol("chevron.up.circle.fill",r(x,y+2,21,23),rgb(0x99BCFF),19)}
        } else {logo(agent,x,y+3,21)}
        let length=label(name,r(x+27,y,space,26),size,.semibold)
        let box=r(x+32+length,y+3,badgeWidth,20)
        if !badge.isEmpty {
            fill(box,wash,6)
            label(badge,box,badgeSize,.medium,verify ? mint:plan==nil ? muted:sub,.center)
            if googlePlan {tap(box){[unowned self] in controller.checkUltra()}}
        }
        if google {
            let swap=r(x+width-54,y+1,25,24)
            fill(swap,ag ? rgb(0x99BCFF,0.18):wash,8)
            symbol("arrow.left.arrow.right",swap,ag ? rgb(0xBCD4FF):sub,12)
            tap(swap.insetBy(dx:-2,dy:-2)){[unowned self] in controller.selectGravity(!ag)}
        }
    }
    private func allowance(_ limit:WindowLimit,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,single:Bool) {
        let name=limit.minutes==300 ? tr("5 小时","5h"):limit.label
        let caption=tr(name+"剩余",name+" quota left")
        let reset=limit.reset == .distantFuture ? tr("未提供重置时间","Reset time unavailable"):
            tr(shortRemaining(limit.reset)+" 后重置","Resets in "+shortRemaining(limit.reset))
        label(caption,r(x,y,width-80,20),12.5,.medium,sub)
        label(reset,r(x,y+20,width-81,18),11,.regular,muted)
        let ink=limit.left<=10 ? gold:text
        label("\(limit.left)",r(x+width-96,y-3,79,43),single ? 39:33,.regular,ink,.right,true)
        label("%",r(x+width-15,y+11,16,24),15,.medium,ink,.right)
        if single {
            fill(r(x,y+56,width,3),rule,1.5)
            if limit.left>0 {fill(r(x,y+56,width*CGFloat(limit.left)/100,3),limit.left<=10 ? gold:mint,1.5)}
        }
    }
    private func overview() {
        let span=(w-56)/3
        for (i,a) in Agent.allCases.enumerated() {
            let start=28+CGFloat(i)*span
            let x=start+21,width=span-42,y=top+18
            let isGravity=a == .gemini && controller.showingGravity
            let q=controller.overviewQuota(a)
            if i>0 {fill(r(start.rounded(),y+3,0.75,195),rule)}
            tap(r(x-6,y-2,width+12,54)){[unowned self] in controller.open(a)}
            clientTitle(a,x,y,width)
            let reload=r(x+width-24,y-1,28,28)
            let busy=(a == .openAI && controller.loading) || (a == .gemini && (isGravity ? controller.gravityBusy:controller.sync.querying))
            symbol(busy ? "ellipsis":"arrow.clockwise",reload,muted,12)
            let date=isGravity ? q?.date:snapshot.timestamp(a)
            label(tr("更新于 ","Updated ")+stamp(date),r(x,y+29,width,18),11.5,.medium,muted)
            tap(reload){[unowned self] in controller.refresh(a)}
            let limits=q?.limits(a) ?? []
            if limits.isEmpty {
                let missing=isGravity ? controller.gravityError?.message:nil
                let message=busy ? tr("正在刷新…","Refreshing…"):missing ?? tr("暂无额度数据","Quota unavailable")
                label(message,r(x,y+91,width,22),12.5,.medium,muted,.center)
            } else {
                let single=limits.count==1
                for (j,limit) in limits.enumerated() {
                    allowance(limit,x,y+(single ? 76:61+CGFloat(j)*55),width,single:single)
                }
            }
            fill(r(x,y+170,width,0.65),rule)
            label(tr("今日 Token","Tokens today"),r(x,y+179,width-93,22),12,.medium,sub)
            tap(r(x-5,y+54,width+10,112)){[unowned self] in controller.open(a)}
            tap(r(x-5,y+173,width+10,36)){[unowned self] in controller.selectAgent(a);controller.selectSpan(.today);controller.show(.tokens)}
        }
        let y=top+235
        fill(r(48,y,w-96,0.75),rule)
        let footer=r(48,y+6,w-96,55)
        label(tr("用量趋势","View usage"),r(w-178,y+13,107,42),13,.medium,sub,.right)
        symbol("chevron.right",r(w-64,y+13,14,42),sub,11)
        tap(footer){[unowned self] in controller.selectAgent(nil);controller.show(.tokens)}
    }
    private func drawTotals() {
        let day=controller.book.series(.today),span=(w-56)/3
        for (i,a) in Agent.allCases.enumerated() {
            let x=49+CGFloat(i)*span,width=span-42,y=top+18
            let amount=a == .gemini && controller.showingGravity ? controller.book.gravityToday(day):day.count(a)
            label(controller.tokensBusy ? "…":million(amount),r(x+width-104,y+178,104,24),15,.semibold,amount==nil ? muted:text,.right,true)
        }
        let y=top+235
        let n=label(day.totals.count<Agent.allCases.count ? tr("今日已记录","Recorded today"):tr("今日合计","Today"),r(49,y+12,112,44),13,.medium,sub)
        let m=label(controller.tokensBusy ? "…":exact(day.count(nil)),r(61+n,y+10,216,47),25,.medium,text,.left,true)
        label("tokens",r(68+n+m,y+16,60,39),12,.medium,sub)
        let series=controller.book.series(.week)
        if series.count(nil) != nil {spark(Array(series.values.prefix(series.shown)),in:r(w-355,y+22,156,25),color:mint)}
    }
    private func settings() {
        let x:CGFloat=37
        let back=r(x-6,0,85,top)
        symbol("chevron.left",r(x-4,0,17,top),text,11)
        label(tr("设置","Settings"),r(x+17,0,67,top),13,.semibold)
        tap(back){[unowned self] in controller.closeSettings()}
        let close=r(w-x-59,0,62,top)
        label(tr("完成","Done"),close,13,.medium,sub,.right)
        tap(close){[unowned self] in controller.closeSettings()}
        let y=top+19
        label(tr("语言","Language"),r(x,y,120,34),14,.medium)
        let box=r(w-x-182,y,182,34)
        fill(box,wash,12)
        for i in 0...1 {
            let b=r(box.minX+3+CGFloat(i)*88,y+3,88,28)
            if Language.english==(i==1) {fill(b,rgb(0xFFFFFF,0.14),9,rule)}
            label(i==0 ? "简体中文":"English",b,13,.medium,text,.center)
            tap(b){[unowned self] in controller.chooseLanguage(i==1)}
        }
        fill(r(x,y+53,w-x*2,0.7),rule)
        let quit=r(x,y+63,w-x*2,34)
        symbol("power",r(x,quit.minY,18,34),sub,13)
        label(tr("退出插件","Quit Agent Orbit"),r(x+27,quit.minY,190,34),13.5,.medium)
        tap(quit){NSApp.terminate(nil)}
    }
    private func banner() {
        guard let notice=controller.notice else {return}
        let y=top+10
        tap(bounds){[unowned self] in controller.dismissBanner()}
        switch notice {
        case .attention(let item):
            logo(item.agent,36,y+6,30,item.codex)
            label(item.name+"  ·  "+item.headline,r(79,y-2,w-132,20),12.5,.semibold,gold)
            label(item.caption,r(79,y+18,w-194,28),15,.semibold)
            let target=r(w-103,y+7,70,30)
            fill(target,gold.withAlphaComponent(0.13),15)
            label(tr("查看","View"),r(target.minX+5,target.minY,42,30),13,.semibold,gold,.center)
            symbol("arrow.up.right",r(target.maxX-25,target.minY,16,30),gold,11,.semibold)
            tap(bounds){[unowned self] in controller.openRequest(item)}
        case .finished(let result):
            let job=result.job
            logo(job.agent,36,y+6,30,job.isCodex)
            let ink=result.end == .done ? mint:gold
            label(job.app+"  ·  "+result.end.label+"  ·  "+elapsed(result.at.timeIntervalSince(job.start)),r(79,y-2,w-128,19),12,.medium,ink)
            label(job.displayTitle,r(79,y+17,w-213,29),15,.semibold)
            label(million(controller.tokens(for:job)),r(w-128,y+16,90,30),15,.semibold,text,.right,true)
            tap(r(30,y-4,w-60,55)){[unowned self] in controller.open(job.agent)}
        case .low(let a,let quota):
            logo(a,36,y+3,29)
            let title=a.rawValue+" · "+quota.label+tr("仅剩 \(quota.left)%"," · \(quota.left)% left")
            label(title,r(78,y-4,w-115,24),15,.semibold,gold)
            label(tr(shortRemaining(quota.reset)+" 后重置","Resets in "+shortRemaining(quota.reset))+"  ·  "+stamp(quota.reset),r(78,y+18,w-112,19),12,.medium,sub)
            fill(r(37,y+48,w-74,3),rule,1.5)
            if quota.left>0 {fill(r(37,y+48,(w-74)*CGFloat(quota.left)/100,3),gold,1.5)}
        case .over(let n):
            logo(.gemini,36,y+6,30)
            label(tr("Gemini 有 \(n) 个模式已达限额","Gemini · Limit reached in \(n) modes"),r(79,y,w-117,40),15,.medium,gold)
        }
    }
}

func r(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat)->NSRect {NSRect(x:x,y:y,width:max(0,a),height:b)}
func rgb(_ hex:Int,_ alpha:CGFloat=1)->NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
}
func gradient(_ cg:CGContext,_ colors:[NSColor],_ stops:[CGFloat],_ a:CGPoint,_ b:CGPoint) {
    guard let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors.map{$0.cgColor} as CFArray,locations:stops) else {return}
    cg.drawLinearGradient(g,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
}
func exact(_ n:Int?)->String {
    n?.formatted(.number.locale(Locale(identifier:"en_US"))) ?? "—"
}
