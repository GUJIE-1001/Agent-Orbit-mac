import AppKit

// Render the large desktop into Core Animation's backing store directly.
// A second full-size Retina bitmap would cost nearly 9 MiB per frame.
private final class WorkspaceLayer:CALayer {
    weak var owner:IslandView?
    override func draw(in cg:CGContext) {
        guard let owner else {return}
        cg.saveGState()
        // The flipped hosting view already supplies top-down coordinates.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
        owner.paintPage()
        NSGraphicsContext.restoreGraphicsState()
        cg.restoreGState()
    }
}

final class IslandView:NSView {
    private var desktop:WorkspaceLayer?
    unowned let controller:Controller
    private var targets=[(NSRect,()->Void)]()
    var icons=[String:NSImage]()
    private var drawnPage:Page?
    private var drawnSize=NSSize.zero
    lazy var strip=ServiceStrip(self)
    let glass=OrbitGlass()
    var deskChoice:ServiceCard?
    var listOffset=0
    var pickerOffset=0
    var wheelTravel:CGFloat=0
    var wheelTime=0.0
    var workspace:Bool {controller.presentation.mode != .notch && (page == .desk || page == .tasks || page == .tokens)}
    var wide:Bool {workspace && controller.presentation.mode == .window}
    private var addTracking:NSTrackingArea?
    private var edgeTracking:NSTrackingArea?
    var edgeCells=[(NSRect,ServiceCard)]()
    let alertOnly:Bool
    let companionRail:Bool
    var rankingOpen=false
    lazy var rankings=RankingStore()
    func hideRankings() {
        if rankingOpen {rankingOpen=false;rankings.pause()}
    }
    private var orbitLayer:CALayer?
    private var orbitBox:NSRect?
    func runningOrbit(_ box:NSRect) {
        orbitBox=box
        tap(box.insetBy(dx:-10,dy:-4)){[unowned self] in controller.openWorkspace()}
    }
    private func syncOrbit() {
        guard let box=orbitBox,let parent=layer else {
            orbitLayer?.removeFromSuperlayer();orbitLayer=nil;return
        }
        let item=orbitLayer ?? CALayer()
        item.frame=convertToLayer(box)
        if item.superlayer !== parent {
            item.contentsScale=parent.contentsScale
            item.contents=image(in:box){self.orbitMark(box)}
            parent.addSublayer(item)
            orbitLayer=item
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let spin=CABasicAnimation(keyPath:"transform.rotation.z")
                spin.fromValue=0;spin.toValue=2*Double.pi;spin.duration=3.6;spin.repeatCount = .infinity
                item.add(spin,forKey:"orbit")
            }
        }
    }
    var edgeMini:Bool {page == .mini && controller.presentation.mode == .edge}
    private func trackEdge() {
        let enabled=edgeMini
        if enabled,edgeTracking==nil {
            let area=NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved],owner:self,userInfo:nil)
            edgeTracking=area;addTrackingArea(area)
        } else if !enabled,let area=edgeTracking {removeTrackingArea(area);edgeTracking=nil}
    }
    private var addTimer:Timer?
    private var tip:CALayer?
    var addBox:NSRect {
        if workspace {return wide ? r(16,h-92,144,34):r(w-111,11,30,30)}
        return r(w-143,0,31,top)
    }
    var addTitle:String {tr("管理服务","Manage services")}
    private func trackAddButton() {
        let enabled=page.dashboard && page != .providers
        if let old=addTracking,(!enabled || old.rect != addBox) {
            removeTrackingArea(old);addTracking=nil;hideTip()
        }
        if enabled,addTracking==nil {
            let item=NSTrackingArea(rect:addBox,options:[.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil)
            addTracking=item
            addTrackingArea(item)
        }
    }
    override func mouseEntered(with event:NSEvent) {
        if let area=edgeTracking,event.trackingArea===area {
            let p=controller.presentation
            let before=p.hovering
            p.hover(true)
            if p.hovering && !before {animateEdgeHover()}
            return
        }
        guard event.trackingArea === addTracking,addTracking != nil else {return}
        beginTip()
    }
    private func animateEdgeHover() {
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let lift=CABasicAnimation(keyPath:"transform.scale")
            lift.fromValue=0.93;lift.toValue=1;lift.duration=0.16
            lift.timingFunction=CAMediaTimingFunction(name:.easeOut)
            layer?.add(lift,forKey:"edgeLift")
        }
    }
    override func mouseMoved(with event:NSEvent) {
        let p=controller.presentation
        guard edgeMini,p.expanded else {return}
        let at=convert(event.locationInWindow,from:nil)
        p.previewEdge(edgeCells.first{$0.0.contains(at)}?.1)
    }
    func beginTip() {
        hideTip()
        addTimer=Timer.scheduledTimer(withTimeInterval:0.32,repeats:false){[weak self] _ in self?.showTip()}
    }
    override func mouseExited(with event:NSEvent) {
        if let area=edgeTracking,event.trackingArea===area {controller.presentation.cancelPreview();controller.presentation.hover(false)}
        hideTip()
    }
    var tipVisible:Bool {tip != nil}
    func showTip() {
        guard addTracking != nil,page.dashboard,page != .providers else {return}
        let width:CGFloat=Language.english ? 117:72
        let box=r(addBox.midX-width/2,wide ? addBox.minY-25:addBox.maxY-2,width,21)
        tip=patch(tip,box) { [unowned self] in
            fill(box.insetBy(dx:0.5,dy:0.5),rgb(0x282B31),8,rule)
            label(addTitle,box,11.5,.medium,text,.center)
        }
        tip?.zPosition=5
    }
    private func hideTip() {
        addTimer?.invalidate();addTimer=nil
        tip?.removeFromSuperlayer();tip=nil
    }
    private var columns=[NSScrollView]()
    private var probe:ChartProbe?
    var w:CGFloat {bounds.width}
    var h:CGFloat {bounds.height}
    var top:CGFloat {alertOnly ? 12:controller.top}
    var wing:CGFloat {(w-controller.cutout)/2}
    let text=NSColor.white
    let sub=rgb(0xE9EFFB,0.94)
    let muted=rgb(0xDBE6F7,0.84)
    let rule=rgb(0xFFFFFF,0.14)
    let wash=rgb(0xFFFFFF,0.07)
    let mint=rgb(0x70E6DC)
    let gold=rgb(0xFFCA7D)
    var page:Page {alertOnly ? .banner:companionRail ? .mini:controller.page}
    var snapshot:Snapshot {controller.data}
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    init(_ c:Controller,alert:Bool=false,rail:Bool=false) {
        companionRail=rail
        controller=c;alertOnly=alert
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder:NSCoder){fatalError()}
    override func accessibilityPerformPress()->Bool {
        if alertOnly {controller.dismissBanner()}
        else if edgeMini {controller.presentation.toggleList()}
        else {controller.toggle()}
        return true
    }
    override func mouseDown(with event:NSEvent) {
        hideTip()
        let p=convert(event.locationInWindow,from:nil)
        if edgeMini && !controller.presentation.expanded && !edgeArrow.contains(p) {
            controller.presentation.beginDrag();return
        }
        if workspace || !strip.press(p) {click(p)}
    }
    override func mouseDragged(with event:NSEvent) {
        if edgeMini {controller.presentation.drag();return}
        if workspace {return}
        strip.drag(convert(event.locationInWindow,from:nil))
    }
    override func mouseUp(with event:NSEvent) {
        if edgeMini {controller.presentation.endDrag();return}
        if workspace {return}
        strip.release(convert(event.locationInWindow,from:nil))
    }
    override func scrollWheel(with event:NSEvent) {
        if rankingOpen && wide && page == .desk && convert(event.locationInWindow,from:nil).x>180 {rankingScroll(event);return}
        if workspace {workspaceScroll(event);return}
        if !strip.scroll(at:convert(event.locationInWindow,from:nil),dx:event.scrollingDeltaX,dy:event.scrollingDeltaY,
                         precise:event.hasPreciseScrollingDeltas,phase:event.phase,momentum:!event.momentumPhase.isEmpty,now:event.timestamp) {
            super.scrollWheel(with:event)
        }
    }
    func click(_ p:CGPoint) {
        if (window as? TopPanel)?.closing==true {return}
        if drawnPage != page || drawnSize != bounds.size || targets.isEmpty || needsDisplay {updateLayer()}
        if !workspace && strip.hit(p) {return}
        for (r,action) in targets.reversed() where r.contains(p) {action();return}
    }
    override func rightMouseDown(with event:NSEvent) {controller.show(.preferences)}
    override func resetCursorRects() {
        if !workspace {strip.cursors()}
        for (rect,_) in targets {addCursorRect(rect,cursor:.pointingHand)}
    }
    func tap(_ r:NSRect,_ f:@escaping ()->Void) {
        if strip.painting {strip.add(r,f)} else {targets.append((r,f))}
    }
    func fill(_ rect:NSRect,_ color:NSColor,_ rad:CGFloat=0,_ edge:NSColor?=nil) {
        let p=NSBezierPath(roundedRect:rect,xRadius:rad,yRadius:rad)
        color.setFill();p.fill()
        if let edge=edge {edge.setStroke();p.lineWidth=1;p.stroke()}
    }
    func grad(_ rect:NSRect,_ a:NSColor,_ b:NSColor,_ radius:CGFloat) {
        NSGradient(starting:a,ending:b)?.draw(in:NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius),angle:90)
    }
    private static let styles:[NSTextAlignment:NSParagraphStyle]={
        var result=[NSTextAlignment:NSParagraphStyle]()
        for alignment in [NSTextAlignment.left,.center,.right] {
            let style=NSMutableParagraphStyle()
            style.alignment=alignment
            style.lineBreakMode = .byTruncatingTail
            result[alignment]=style.copy() as? NSParagraphStyle
        }
        return result
    }()
    @discardableResult func label(_ value:String,_ rect:NSRect,_ size:CGFloat,_ weight:NSFont.Weight = .regular,_ color:NSColor?=nil,_ align:NSTextAlignment = .left,_ digits:Bool=false) -> CGFloat {
        let font=digits ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
        let p=Self.styles[align] ?? NSParagraphStyle.default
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
    private var memoryBox:NSRect {r(w-wing+6,0,wing-(page == .providers ? 126:154),top)}
    private var totalsBox:NSRect {r(44,top+238,w-88,64)}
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
    var railRateBox:NSRect?
    func updateRate(rendered:Bool=false) {
        if edgeMini {
            guard controller.presentation.expanded,let box=railRateBox,drawnPage==page,drawnSize==bounds.size else {
                memoryLayer?.removeFromSuperlayer()
                memoryLayer=nil
                if !rendered {needsDisplay=true}
                return
            }
            if !rendered && controller.presentation.selection != nil {needsDisplay=true;return}
            memoryLayer=patch(memoryLayer,box){self.paintRailRate(box)}
            return
        }
        guard page.dashboard,drawnPage==page else {return}
        if workspace {
            memoryLayer=patch(memoryLayer,speedRect){self.speedBadge()}
        } else if controller.presentation.mode == .notch {updateMemory()}
    }
    func updateMemory() {
        guard !workspace,controller.presentation.mode == .notch,page.dashboard,drawnPage==page,(window as? TopPanel)?.closing != true else {return}
        memoryLayer=patch(memoryLayer,memoryBox,drawMemory)
    }
    func updateTokens() {
        guard drawnPage==page,(window as? TopPanel)?.closing != true else {return}
        switch page {
        case .desk:
            if workspace {needsDisplay=true;return}
            let day=controller.usage(.today)
            strip.draw{self.drawCards(day)}
            totalsLayer=patch(totalsLayer,totalsBox){self.drawTotals(day)}
        case .tasks:
            for column in columns {
                (column.documentView as? TaskDocument)?.refresh()
            }
        case .tokens,.banner:controller.redraw()
        default:break
        }
    }
    private func clearPatches() {
        strip.reset()
        hideTip()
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
            orbitBox=nil
            railRateBox=nil
            render(into:layer)
            syncOrbit()
            if page.dashboard || edgeMini {updateRate(rendered:true)}
            if page == .desk && !workspace {updateTokens()}
            trackAddButton()
            trackEdge()
            syncProbe()
            CATransaction.commit()
            window?.invalidateCursorRects(for:self)
        }
    }
    private func releaseDesktop() {
        desktop?.contents=nil
        desktop?.removeFromSuperlayer()
        desktop=nil
    }
    func releaseSurface() {
        taskDetail?.removeFromSuperview()
        orbitBox=nil;syncOrbit()
        glass.remove()
        clearPatches()
        if let area=edgeTracking {removeTrackingArea(area);edgeTracking=nil}
        if let old=addTracking {removeTrackingArea(old);addTracking=nil}
        columns.forEach{$0.removeFromSuperview()};columns.removeAll()
        probe?.removeFromSuperview();probe=nil
        targets.removeAll();edgeCells.removeAll();drawnPage=nil
        chart=nil;window?.acceptsMouseMovedEvents=false
        layer?.removeAnimation(forKey:"tab")
        releaseDesktop()
        layer?.contents=nil
    }
    func prepareLists() {
        if page != .tasks {
            taskDetail?.removeFromSuperview()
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
                let rows=i==1 ? controller.recentCount:controller.runningCount
                scroll.documentView?.setFrameSize(NSSize(width:scroll.contentSize.width,height:max(box.height,CGFloat(rows)*rowHeight)))
                (scroll.documentView as? TaskDocument)?.refresh()
            }
        }
    }
    private func syncProbe() {
        window?.acceptsMouseMovedEvents = (chart != nil && page == .tokens) || (edgeMini && controller.presentation.expanded)
        if let chart=chart,page == .tokens {
            let item=probe ?? ChartProbe(self)
            if probe==nil {addSubview(item);probe=item}
            item.sync(chart)
        } else {probe?.removeFromSuperview();probe=nil}
    }
    func updateClocks() {
        (columns.first?.documentView as? TaskDocument)?.refresh()
    }
    var chart:Plot?
    #if VERIFY
    var chartStyle=UsageStyle.line
    #else
    var chartStyle=UsageStyle(rawValue:defaults.integer(forKey:"orbit.chart.style")) ?? .line
    #endif
    private func render(into layer:CALayer) {
        targets.removeAll(keepingCapacity:true)
        edgeCells.removeAll(keepingCapacity:true)
        drawnPage=page
        drawnSize=bounds.size
        chart=nil
        if wide {
            let item=desktop ?? WorkspaceLayer()
            if desktop==nil {
                layer.contents=nil
                item.owner=self
                // Keep the uniform tint out of the Retina drawing pass.
                // All workspace content is inset from the rounded corners.
                item.contentsFormat = .RGBA8Uint
                item.cornerRadius=glassRadius
                item.borderWidth=0.65
                item.borderColor=rgb(0xFFFFFF,0.24).cgColor
                item.zPosition = -1
                layer.insertSublayer(item,at:0)
                desktop=item
            }
            item.backgroundColor=glassInk.cgColor
            item.contentsScale=layer.contentsScale
            item.frame=layer.bounds
            item.setNeedsDisplay()
            // Painting also constructs hit targets for this exact frame.
            item.displayIfNeeded()
        } else {
            releaseDesktop()
            layer.contents=image(in:bounds,paintPage)
        }
    }
    fileprivate func paintPage() {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        cg.saveGState()
        if !wide {background(cg)}
        if workspace {
            drawWorkspace()
            cg.restoreGState()
            return
        }
        switch page {
        case .mini:if edgeMini {edgeDock()} else {mini()}
        case .desk:header();overview()
        case .tasks:header();tasks()
        case .tokens:header();tokens()
        case .providers:header();connectionPanel()
        case .preferences:settings()
        case .banner:banner()
        }
        cg.restoreGState()
    }
    func contour(_ size:NSSize)->CGPath {
        if controller.presentation.mode == .notch {return page.outline(size)}
        let radius=glassRadius
        return CGPath(roundedRect:NSRect(origin:.zero,size:size),cornerWidth:radius,cornerHeight:radius,transform:nil)
    }
    private func background(_ cg:CGContext) {
        if edgeMini {return}
        let path=contour(bounds.size)
        cg.addPath(path);cg.clip()
        if controller.presentation.mode != .notch {
            cg.setFillColor(glassInk.cgColor);cg.fill(bounds)
            cg.addPath(path);cg.setLineWidth(1.3);cg.setStrokeColor(rgb(0xFFFFFF,0.24).cgColor);cg.strokePath()
            return
        }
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
        if let id=controller.providerFocus,controller.pendingRequest == nil {miniProvider(id);return}
        let a=controller.focus,q=snapshot.quota(a)
        let limit=q?.limits(a).first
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

        } else {
            let over=a == .gemini && (snapshot.geminiCount ?? 0)>0 && -(snapshot.geminiSample ?? .distantPast).timeIntervalSinceNow<86400
            label(over ? tr("超限","Limit"):"—",left,12,.semibold,over ? gold:sub,.center)
        }
        tap(bounds){[unowned self] in controller.show(.desk)}
        if let speed=controller.liveText(.native(a)) {
            rateLabel(speed,right,11)
        } else if let reset=limit?.reset {
            label(shortRemaining(reset),right,12.5,.medium,text,.center,true)
        } else if jobs.contains(where:{$0.agent==a}) && controller.pendingRequest==nil {
            runningOrbit(r(right.midX-11,cy-11,22,22))
        } else {label(tr("概览","Overview"),right,11.5,.medium,sub,.center)}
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
        if controller.presentation.mode != .notch {connectionsHeader();return}
        let pad:CGFloat=43
        let width=min(224,wing-pad-19)
        let bar=r(pad+12,(top-30)/2,width,30)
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
            if i==1 && controller.runningCount>0 {fill(r(seg.maxX-8,seg.minY+4,4,4),mint,2)}
            tap(seg){[unowned self] in
                if item.0 == .desk {controller.services.openHome()}
                controller.show(item.0)
            }
        }
        orbitShortcut(r(26,(top-22)/2,22,22))
        let gear=r(w-pad-67,0,33,top)
        let close=r(w-pad-31,0,34,top)
        if page != .providers {
            symbol("plus",addBox,sub,15,.medium)
            tap(addBox){[unowned self] in controller.providerSettings()}
        }
        symbol("gearshape",gear,sub,14)
        symbol(controller.presentation.mode == .notch ? "chevron.up":"xmark",close,sub,13)
        tap(gear){[unowned self] in controller.show(.preferences)}
        tap(close){[unowned self] in controller.show(.mini)}
        tap(memoryBox){[unowned self] in controller.toggleMemory()}
    }
    private func drawMemory() {
        if let speed=controller.liveText(),!controller.detail {
            rateLabel(speed,memoryBox,11.5)
            return
        }
        guard let m=controller.memory else {return}
        let box=memoryBox
        let tint=m.pressure == 4 ? rgb(0xFF908C):m.pressure == 2 ? gold:sub
        let info=controller.detail ? m.details:m.value
        var size:CGFloat=controller.detail ? 10.5:12
        if controller.detail {
            let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium)
            let natural=(info as NSString).size(withAttributes:[.font:font]).width
            size=min(size,size*(box.width-2)/max(natural,1))
        }
        let n=label(info,box,max(8,size),.medium,sub,.right,true)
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
    private func drawCards(_ day:TokenSeries) {
        let cards=controller.services.cards
        if cards.isEmpty {
            symbol("square.grid.2x2",r(48,top+80,w-96,30),muted,20)
            label(tr("点上方 ＋ 连接服务","Click + above to connect a service"),r(48,top+119,w-96,23),13,.medium,sub,.center)
            tap(strip.box){[unowned self] in controller.providerSettings()}
            return
        }
        let span=strip.span
        for (i,item) in cards.enumerated() {
            let start=28+CGFloat(i)*span,x=start+21,width=span-42,y=top+18
            if i>0 {fill(r(start.rounded(),y+3,0.75,195),rule)}
            if case .provider(let id)=item {
                providerCard(id,x,y,width,day)
                continue
            }
            guard case .native(let a)=item else {continue}
            let isGravity=a == .gemini && controller.showingGravity
            let q=controller.overviewQuota(a)
            tap(r(x-6,y-2,width+12,54)){[unowned self] in controller.open(a)}
            clientTitle(a,x,y,width)
            let reload=r(x+width-24,y-1,28,28)
            let busy=(a == .openAI && controller.loading) || (a == .gemini && (isGravity ? controller.gravityBusy:controller.sync.querying))
            symbol(busy ? "ellipsis":"arrow.clockwise",reload,muted,12)
            let date=isGravity ? q?.date:snapshot.timestamp(a)
            label(controller.contextText(.native(a)) ?? (tr("更新于 ","Updated ")+stamp(date)),r(x,y+29,width,18),11.5,.medium,muted)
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

            let amount=isGravity ? controller.book.gravityToday(day):day.count(a)
            label(controller.tokensBusy ? "…":million(amount),r(x+width-104,y+178,104,24),15,.semibold,amount==nil ? muted:text,.right,true)
        }
    }
    private func overview() {
        let y=top+235
        fill(r(48,y,w-96,0.75),rule)
        let footer=r(48,y+6,w-96,55)
        label(tr("用量趋势","View usage"),r(w-178,y+13,107,42),13,.medium,sub,.right)
        symbol("chevron.right",r(w-64,y+13,14,42),sub,11)
        tap(footer){[unowned self] in controller.selectAgent(nil);controller.show(.tokens)}
    }
    private func drawTotals(_ day:TokenSeries) {
        let y=top+235
        let n=label(day.totals.count+day.providers.count<controller.services.cards.count ? tr("今日已记录","Recorded today"):tr("今日合计","Today"),r(49,y+12,112,44),13,.medium,sub)
        let m=label(controller.tokensBusy ? "…":exact(day.count(nil)),r(61+n,y+10,216,47),25,.medium,text,.left,true)
        label("tokens",r(68+n+m,y+16,60,39),12,.medium,sub)
        let series=controller.usage(.week)
        if series.count(nil) != nil {spark(Array(series.values.prefix(series.shown)),in:r(w-355,y+22,156,25),color:mint)}
    }
    private func settings() {
        let x:CGFloat=37
        if controller.presentation.mode != .window {
            orbitShortcut(r(controller.cutout<12 ? w/2-12:x+89,(top-24)/2,24,24))
        }
        let leading=controller.presentation.mode == .window ? x+61:x
        let back=r(leading-6,0,85,top)
        symbol("chevron.left",r(leading-4,0,17,top),text,11)
        label(tr("设置","Settings"),r(leading+17,0,67,top),13,.semibold)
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
        label(tr("显示方式","Display mode"),r(x,y+62,w-2*x,19),12,.medium,sub)
        let segment=(w-x*2-18)/4
        for (i,mode) in DisplayMode.allCases.enumerated() {
            let b=r(x+CGFloat(i)*(segment+6),y+88,segment,53)
            let selected=mode==controller.preferredDisplay
            let ink=selected ? mint:sub
            fill(b,selected ? mint.withAlphaComponent(0.13):wash,11,selected ? mint.withAlphaComponent(0.5):rule)
            symbol(mode.symbol,r(b.midX-12,b.minY+4,24,24),ink,15)
            label(mode.title,r(b.minX+2,b.minY+28,b.width-4,19),12,.medium,ink,.center)
            tap(b){[unowned self] in controller.switchDisplay(mode)}
        }
        let connections=r(x,y+150,w-x*2,34)
        symbol("square.grid.2x2",r(x,connections.minY,18,34),mint,13)
        label(tr("服务与用量","Connections"),r(x+27,connections.minY,190,34),13.5,.medium)
        symbol("chevron.right",r(connections.maxX-16,connections.minY,16,34),sub,11)
        tap(connections){[unowned self] in controller.providerSettings()}
        let custom=controller.presentation.mode == .menu
        if custom {
            label(tr("菜单栏显示","Menu bar"),r(x,y+187,w-2*x,19),12,.medium,sub)
            let order=controller.presentation.indicators
            let detail=order.count>1 ? order.map{$0.title}.joined(separator:"  ›  "):tr("按点击顺序，最多三项","Pick up to three in order")
            label(detail,r(x+112,y+187,w-2*x-112,19),11,.medium,sub,.right)
            let choices=OrbitPresentation.Indicator.allCases,step=(w-2*x)/CGFloat(choices.count)
            for (i,choice) in choices.enumerated() {
                let b=r(x+step*CGFloat(i),y+212,step-2,28)
                let active=order.contains(choice)
                fill(b,active ? mint.withAlphaComponent(0.16):wash,8,rule)
                label(choice.title,b,11,.medium,active ? mint:text,.center)
                tap(b){[unowned self] in controller.presentation.setIndicator(choice)}
            }
        }
        let quit=r(x,y+(custom ? 250:188),w-x*2,34)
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
        case .providerTask(let task):
            providerLogo(task.provider,36,y+6,30)
            let ink=task.state == .done ? mint:gold
            let detail=task.start.map{elapsed(task.at.timeIntervalSince($0))} ?? hm(task.at)
            label(task.name+"  ·  "+detail,r(79,y-1,w-118,19),12,.medium,ink)
            label(task.status,r(79,y+17,w-217,29),15,.semibold)
            if task.state.waiting {
                let target=r(w-103,y+7,70,30)
                fill(target,gold.withAlphaComponent(0.13),15)
                label(tr("查看","View"),r(target.minX+5,target.minY,42,30),13,.semibold,gold,.center)
                symbol("arrow.up.right",r(target.maxX-25,target.minY,16,30),gold,11,.semibold)
            } else {
                let value=task.tokens.map{exact($0)+" tokens"} ?? hm(task.at)
                label(value,r(w-180,y+16,144,30),13,.medium,sub,.right,true)
            }
            tap(bounds){[unowned self] in controller.openTask(task)}
        case .providerLow(let id,let limit):
            providerLogo(id,36,y+7,28)
            label(id.name+" · "+limit.label+tr("剩余 "," left ")+limit.remaining,r(78,y,w-114,22),15,.semibold,gold)
            label(limit.reset.map{tr(shortRemaining($0)+" 后重置","Resets in "+shortRemaining($0))} ?? "—",r(78,y+22,w-114,20),12,.medium,sub)
            tap(bounds){[unowned self] in controller.providerSettings(id)}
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
