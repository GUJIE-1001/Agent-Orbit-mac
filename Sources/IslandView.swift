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
    private var desktopRim:CAGradientLayer?
    private var desktopRimSize=NSSize.zero
    private var desktopRimTheme:OrbitTheme?
    unowned let controller:Controller
    private var targets=[(NSRect,()->Void)]()
    private var drawnPage:Page?
    private var drawnSize=NSSize.zero
    lazy var strip=ServiceStrip(self)
    let glass=OrbitGlass()
    var deskChoice:ServiceCard?
    var listOffset=0
    var pickerOffset=0
    var wheelTravel:CGFloat=0
    var wheelTime=0.0
    var menuPullTravel:CGFloat=0
    var menuMorphTime=0.0
    var menuGestureLocked=false
    var menuStartedAtBottom=true
    var workspace:Bool {controller.presentation.mode != .notch && (page == .desk || page == .tasks || page == .tokens || page == .pulse)}
    var wide:Bool {workspace && controller.presentation.mode == .window}
    private var addTracking:NSTrackingArea?
    private var edgeTracking:NSTrackingArea?
    var edgeCells=[(NSRect,ServiceCard)]()
    var edgeDetailRect=NSRect.zero
    var edgeBridgeRect=NSRect.zero
    var edgeDetailSpec:(ServiceCard,EdgeLayout,Int)?
    var detailUpdated:Date?
    var edgeDetailLayer:CALayer?
    var edgeDetailKey:String?
    var edgePeekBox:NSRect?
    var edgePeekCards=[ServiceCard]()
    var edgePeekLayer:CALayer?
    var edgePeekSignature=""
    var orbNodes=[(NSRect,ServiceCard)]()
    var orbCoreBox:NSRect?
    var orbCoreLayer:CALayer?
    var orbRateBox:NSRect?
    var orbDetailRect=NSRect.zero
    var orbBridgeRect=NSRect.zero
    var orbDetailSpec:(ServiceCard,NSPoint)?
    var orbDetailLayer:CALayer?
    var orbDetailKey:String?
    private var orbDragging=false
    func edgeContains(_ point:NSPoint)->Bool {
        guard edgeMini else {return false}
        let p=controller.presentation
        if !p.expanded {return bounds.contains(point)}
        return p.dock.rail.contains(point) || p.dock.button.contains(point) ||
               edgeDetailRect.contains(point) || edgeBridgeRect.contains(point)
    }
    let alertOnly:Bool
    let companionRail:Bool
    let timeline=TimelineState()
    let advisor=RoutingAdvisor()
    let review=UsageReview()
    var inboxSelection:InboxItem?,displayedSelection:InboxItem?,displayedPrompt:InboxItem?
    var displayedInbox=[InboxItem]()
    var displayedInboxHeight:CGFloat=0
    var guardOpen=false
    var rankingOpen=false
    var connectionOffset=0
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
        let enabled=edgeMini || orbMini || alertOnly
        if enabled,edgeTracking==nil {
            let opts:NSTrackingArea.Options=alertOnly ? [.activeAlways,.inVisibleRect,.mouseEnteredAndExited]
                                                      : [.activeAlways,.inVisibleRect,.mouseEnteredAndExited,.mouseMoved]
            let area=NSTrackingArea(rect:.zero,options:opts,owner:self,userInfo:nil)
            edgeTracking=area;addTrackingArea(area)
        } else if !enabled,let area=edgeTracking {removeTrackingArea(area);edgeTracking=nil}
    }
    private var addTimer:Timer?
    private var tip:CALayer?
    var addBox:NSRect {
        if workspace {return wide ? r(22,h-92,152,34):r(w-111,11,30,30)}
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
            if alertOnly {controller.pauseBannerAutoDismiss(true);return}
            if orbMini {if !companionRail {controller.presentation.hoverOrb(true)};return}
            controller.presentation.pointerEnteredEdge(railOnly:companionRail)
            return
        }
        guard event.trackingArea === addTracking,addTracking != nil else {return}
        beginTip()
    }
    override func mouseMoved(with event:NSEvent) {
        let p=controller.presentation
        let at=convert(event.locationInWindow,from:nil)
        if orbMini {
            if companionRail {return}
            if !p.orbRingVisible {
                if orbContains(at) {p.hoverOrb(true)}
                return
            }
            if let hit=orbNodes.first(where:{$0.0.contains(at)}) {
                p.previewOrb(hit.1);return
            }
            if p.orbSelection != nil && (orbDetailRect.contains(at) || orbBridgeRect.contains(at)) {return}
            p.previewOrb(nil)
            return
        }
        guard edgeMini,p.expanded else {return}
        p.pointerMovedInEdge(at,in:self)
    }
    func beginTip() {
        hideTip()
        addTimer=Timer.scheduledTimer(withTimeInterval:0.32,repeats:false){[weak self] _ in self?.showTip()}
    }
    override func mouseExited(with event:NSEvent) {
        if let area=edgeTracking,event.trackingArea===area {
            if alertOnly {controller.pauseBannerAutoDismiss(false);return}
            if orbMini {if !companionRail {controller.presentation.hoverOrb(false)};return}
            controller.presentation.pointerExitedEdge(railOnly:companionRail)
        }
        hideTip()
    }
    var tipVisible:Bool {tip != nil}
    func showTip() {
        guard addTracking != nil,page.dashboard,page != .providers else {return}
        let width:CGFloat=Language.english ? 117:72
        let box=r(addBox.midX-width/2,wide ? addBox.minY-25:addBox.maxY-2,width,21)
        tip=patch(tip,box) { [unowned self] in
            fill(box.insetBy(dx:0.5,dy:0.5),tooltipBg,8,rule)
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
    var isLightTheme:Bool {OrbitTheme.current.isLight}
    var focusedHeatColumn:Int?
    var text:NSColor {
        switch OrbitTheme.current {
        case .glass:return .white
        case .light:return rgb(0x111827)
        case .dark:return rgb(0xF4F5F7)
        case .warm:return rgb(0x161A17)
        }
    }
    var sub:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xECF3FF,0.94)
        case .light:return rgb(0x4B5563)
        case .dark:return rgb(0xA3A9B5)
        case .warm:return rgb(0x5B625C)
        }
    }
    var muted:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xD8E5F8,0.84)
        case .light:return rgb(0x6B7280)
        case .dark:return rgb(0x767D8A)
        case .warm:return rgb(0x7E857F)
        }
    }
    var rule:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFFFFF,0.14)
        case .light:return rgb(0x111827,0.09)
        case .dark:return rgb(0xFFFFFF,0.085)
        case .warm:return rgb(0x1C1917,0.085)
        }
    }
    var wash:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFFFFF,0.08)
        case .light:return rgb(0x111827,0.05)
        case .dark:return rgb(0xFFFFFF,0.06)
        case .warm:return rgb(0x1C1917,0.048)
        }
    }
    var mint:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x68E3D8)
        case .light:return rgb(0x2563EB)
        case .dark:return rgb(0xEE7852)
        case .warm:return rgb(0x3DA62B)
        }
    }
    var healthy:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x5EEAD4)
        case .light:return rgb(0x16A34A)
        case .dark:return rgb(0x34D399)
        case .warm:return rgb(0x45B22E)
        }
    }
    var gold:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFCA7D)
        case .light:return rgb(0xEA732E)
        case .dark:return rgb(0xF3CC56)
        case .warm:return rgb(0xE06D2B)
        }
    }
    var danger:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFF7B89)
        case .light:return rgb(0xDC2626)
        case .dark:return rgb(0xEF4444)
        case .warm:return rgb(0xD9412C)
        }
    }
    var ringTrack:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFFFFF,0.14)
        case .light:return rgb(0x111827,0.09)
        case .dark:return rgb(0xFFFFFF,0.10)
        case .warm:return rgb(0x1C1917,0.09)
        }
    }
    var pillBg:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x061220,0.22)
        case .light:return rgb(0xECEFF5)
        case .dark:return rgb(0x16181C)
        case .warm:return rgb(0xEEECE6)
        }
    }
    var pillActive:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFFFFF,0.17)
        case .light:return rgb(0xFFFFFF)
        case .dark:return rgb(0x282B32)
        case .warm:return rgb(0xFFFFFF)
        }
    }
    var cardWell:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0xFFFFFF,0.07)
        case .light:return rgb(0xF3F5F9)
        case .dark:return rgb(0x22252B)
        case .warm:return rgb(0xF4F3ED)
        }
    }
    var tooltipBg:NSColor {
        switch OrbitTheme.current {
        case .glass:return rgb(0x10151F,0.96)
        case .light:return rgb(0xFFFFFF,0.98)
        case .dark:return rgb(0x1D1F24,0.98)
        case .warm:return rgb(0xFFFEFB,0.98)
        }
    }
    var notchTopText:NSColor {controller.presentation.mode == .notch ? .white:text}
    var notchTopSub:NSColor {controller.presentation.mode == .notch ? rgb(0xE9EFFB,0.90):sub}
    func segmentedBar(_ rect:NSRect,radius:CGFloat=12) {
        fill(rect,pillBg,radius,rule)
    }
    func segmentedPill(_ rect:NSRect,active:Bool,radius:CGFloat=10) {
        guard active else {return}
        switch OrbitTheme.current {
        case .light,.warm:
            if let cg=NSGraphicsContext.current?.cgContext {
                cg.saveGState()
                let path=OrbitGlass.continuousPath(rect,radius:radius)
                cg.setShadow(offset:CGSize(width:0,height:-1),blur:3,color:rgb(0x0F172A,0.07).cgColor)
                cg.addPath(path);cg.setFillColor(pillActive.cgColor);cg.fillPath()
                cg.restoreGState()
            }
            fill(rect,pillActive,radius,rule)
        case .dark:
            fill(rect,mint.withAlphaComponent(0.16),radius,mint.withAlphaComponent(0.32))
        case .glass:
            fill(rect,rgb(0xFFFFFF,0.16),radius,rgb(0xFFFFFF,0.22))
        }
    }
    @discardableResult func crispLabel(_ value:String,_ rect:NSRect,_ size:CGFloat,_ weight:NSFont.Weight = .semibold,_ color:NSColor?=nil,_ align:NSTextAlignment = .left,_ digits:Bool=false) -> CGFloat {
        label(value,rect,size,weight,color,align,digits)
    }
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
        guard isCurrentGesture(at:p,clicks:event.clickCount) else {needsDisplay=true;return}
        if orbMini {
            let core=controller.presentation.orbCoreCenter(in:bounds.size)
            if hypot(p.x-core.x,p.y-core.y)<=34 {
                orbDragging=true
                controller.presentation.beginOrbDrag();return
            }
            orbDragging=false
            click(p);return
        }
        if edgeMini && !controller.presentation.expanded && !edgeArrow.contains(p) {
            controller.presentation.beginDrag();return
        }
        if workspace || !strip.press(p) {click(p)}
    }
    override func mouseDragged(with event:NSEvent) {
        if orbMini && orbDragging {controller.presentation.dragOrb();return}
        if edgeMini {controller.presentation.drag();return}
        if workspace {return}
        strip.drag(convert(event.locationInWindow,from:nil))
    }
    override func mouseUp(with event:NSEvent) {
        if orbMini && orbDragging {orbDragging=false;controller.presentation.endOrbDrag();return}
        if edgeMini {controller.presentation.endDrag();return}
        if workspace {return}
        strip.release(convert(event.locationInWindow,from:nil))
    }
    override func scrollWheel(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        if page == .providers && point.x<203 {
            let total=Agent.allCases.count+ProviderID.allCases.count
            let maxOffset=max(0,total-13)
            if maxOffset>0,event.scrollingDeltaY != 0 {
                let step=event.scrollingDeltaY<0 ? 1:-1
                let next=max(0,min(maxOffset,connectionOffset+step))
                if next != connectionOffset {connectionOffset=next;needsDisplay=true}
            }
            return
        }
        if rankingOpen && wide && page == .desk && point.x>180 {rankingScroll(event);return}
        if workspace {workspaceScroll(event);return}
        if !strip.scroll(at:point,dx:event.scrollingDeltaX,dy:event.scrollingDeltaY,
                         precise:event.hasPreciseScrollingDeltas,phase:event.phase,momentum:!event.momentumPhase.isEmpty,now:event.timestamp) {
            super.scrollWheel(with:event)
        }
    }
    func click(_ p:CGPoint) {
        if (window as? TopPanel)?.closing==true {return}
        if drawnPage != page || drawnSize != bounds.size || targets.isEmpty || needsDisplay {updateLayer()}
        if memoryHit?.contains(p)==true {controller.toggleMemory();return}
        if !workspace && strip.hit(p) {return}
        for (r,action) in targets.reversed() where r.contains(p) {action();return}
    }
    override func rightMouseDown(with event:NSEvent) {controller.show(.preferences)}
    override func resetCursorRects() {
        if let memoryHit {addCursorRect(memoryHit,cursor:.pointingHand)}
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
    func logo(_ a:Agent,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ codex:Bool=false,darkSurface:Bool=false) {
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
        if a == .antigravity {
            OrbitGlyph.antigravityImage().draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
            return
        }
        let name=a == .openAI ? "openai-white" : a.rawValue.lowercased()
        let darkInk = !darkSurface && isLightTheme
        if let im=OrbitGlyph.bundledIcon(named:name,darkInk:darkInk) {
            im.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
        } else {label(String(a.rawValue.prefix(1)),rect,size*0.7,.bold,darkSurface ? .white:text,.center)}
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

    var displayedContext:String?
    var memoryHit:NSRect?
    var hidesMemory:Bool {wide && (review.tab == .recap || page == .pulse)}
    private var memoryLayer:CALayer?
    private var rateLayer:CALayer?
    private var totalsLayer:CALayer?
    private var memoryBox:NSRect {r(w-wing+6,0,wing-(page == .providers ? 126:154),top)}
    private var notchRateBox:NSRect {
        let width=min(162,max(120,w-355-264-16))
        return r(264,top+248,width,34)
    }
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
    func detailPatch(_ current:CALayer?,_ box:NSRect,changed:Bool,orb:Bool=false,_ paint:()->Void)->CALayer? {
        let added=current?.superlayer !== layer
        let item=patch(current,box,paint)
        if orb {item?.zPosition=4}
        #if !VERIFY
        if (changed || added) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=0;fade.toValue=1;fade.duration=0.14
            fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
            item?.add(fade,forKey:"detailFade")
            if !orb {glass.detailPane?.layer?.add(fade,forKey:"detailGlassFade")}
        }
        #endif
        return item
    }
    var railRateBox:NSRect?
    func updateRate(rendered:Bool=false) {
        if edgeMini || orbMini {
            let orb=orbMini
            let visible=orb ? controller.presentation.orbRingVisible:controller.presentation.expanded
            guard visible,let box=orb ? orbRateBox:railRateBox,drawnPage==page,drawnSize==bounds.size else {
                memoryLayer?.removeFromSuperlayer();memoryLayer=nil
                rateLayer?.removeFromSuperlayer();rateLayer=nil
                if !orb && !rendered {needsDisplay=true}
                return
            }
            memoryLayer=patch(memoryLayer,box){orb ? self.paintOrbHud(box):self.paintRailRate(box)}
            memoryLayer?.zPosition=orb ? 3:0
            guard let card=orb ? orbDetailSpec?.0:edgeDetailSpec?.0 else {
                rateLayer?.removeFromSuperlayer();rateLayer=nil
                return
            }
            let rect=orb ? orbDetailRect:edgeDetailRect
            let area=orb ? r(rect.minX+15,rect.minY+36,rect.width-30,15):r(rect.minX+16,rect.minY+38,rect.width-32,16)
            rateLayer=patch(rateLayer,area) {
                let font:CGFloat=orb ? 10.5:11,width:CGFloat=orb ? 84:94
                let subtitle=controller.contextText(card) ?? detailUpdated.map{tr("更新于 ","Updated ")+edgeAge($0)} ?? tr("本机记录","Local activity")
                label(subtitle,r(area.minX,area.minY,area.width-(orb ? 86:95),area.height),font,.medium,muted)
                if let speed=controller.liveText(card) {rateLabel(speed,r(area.maxX-width,area.minY,width,area.height),font,.right)}
            }
            rateLayer?.zPosition=orb ? 5:1
            if rendered,let fade=(orb ? orbDetailLayer:edgeDetailLayer)?.animation(forKey:"detailFade") {rateLayer?.add(fade,forKey:"detailFade")}
            return
        }
        guard page.dashboard,drawnPage==page else {return}
        if workspace {
            if !rendered && wide && page == .desk && !rankingOpen && inspected.flatMap(controller.contextText) != displayedContext {
                needsDisplay=true
            }
            let previous=memoryHit
            if hidesMemory {memoryHit=nil;memoryLayer?.removeFromSuperlayer();memoryLayer=nil}
            else {memoryLayer=patch(memoryLayer,speedRect){self.speedBadge()}}
            if !rendered && previous != memoryHit {window?.invalidateCursorRects(for:self)}
        } else if controller.presentation.mode == .notch {
            if rendered {updateMemory()}
            updateNotchRate()
        }
    }
    func updateNotchRate() {
        guard !workspace,controller.presentation.mode == .notch,page == .desk,drawnPage==page,(window as? TopPanel)?.closing != true else {
            rateLayer?.removeFromSuperlayer();rateLayer=nil
            return
        }
        guard let speed=controller.liveText() else {
            rateLayer?.removeFromSuperlayer();rateLayer=nil
            return
        }
        let box=notchRateBox
        rateLayer=patch(rateLayer,box) {
            fill(box.insetBy(dx:0.5,dy:0.5),wash,17,rule)
            fill(r(box.minX+11,box.midY-2.5,5,5),mint,2.5)
            let tag=speed.hasSuffix("min") ? tr("每分","1m"):tr("实时","Live")
            let tw=label(tag,r(box.minX+20,box.minY,34,box.height),10,.medium,muted,.left)
            let valueX=box.minX+24+tw
            rateLabel(speed,r(valueX,box.minY,max(48,box.maxX-valueX-10),box.height),11.5,.right)
        }
        rateLayer?.zPosition=2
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
        memoryHit=nil
        hideTip()
        memoryLayer?.contents=nil;memoryLayer?.removeFromSuperlayer();memoryLayer=nil
        rateLayer?.contents=nil;rateLayer?.removeFromSuperlayer();rateLayer=nil
        totalsLayer?.contents=nil;totalsLayer?.removeFromSuperlayer();totalsLayer=nil
        edgeDetailSpec=nil;syncEdgeDetail()
        edgePeekBox=nil;syncEdgePeek()
        orbCoreBox=nil;syncOrbCore()
        orbDetailSpec=nil;syncOrbDetail()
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
            orbCoreBox=nil
            orbRateBox=nil
            edgeDetailSpec=nil
            edgePeekBox=nil
            orbDetailSpec=nil
            render(into:layer)
            syncEdgeDetail()
            syncEdgePeek()
            syncOrbCore()
            syncOrbDetail()
            syncOrbit()
            if page.dashboard || edgeMini || orbMini {updateRate(rendered:true)}
            if page == .desk && !workspace {updateTokens()}
            trackAddButton()
            trackEdge()
            syncProbe()
            CATransaction.commit()
            window?.invalidateCursorRects(for:self)
        }
    }
    private func releaseDesktop() {
        desktopRim?.removeFromSuperlayer()
        desktopRim=nil
        desktopRimSize = .zero
        desktopRimTheme=nil
        desktop?.contents=nil
        desktop?.removeFromSuperlayer()
        desktop=nil
    }
    func releaseReview() {
        review.reset();advisor.reset();timeline.reset();inboxSelection=nil;displayedSelection=nil
        displayedInbox=[];displayedInboxHeight=0;displayedPrompt=nil
        targets.removeAll()
        taskDetail?.removeFromSuperview()
    }
    func releaseSurface() {
        releaseReview()
        orbitBox=nil;syncOrbit()
        glass.remove()
        clearPatches()
        if let area=edgeTracking {removeTrackingArea(area);edgeTracking=nil}
        if let old=addTracking {removeTrackingArea(old);addTracking=nil}
        columns.forEach{$0.removeFromSuperview()};columns.removeAll()
        probe?.removeFromSuperview();probe=nil
        edgeCells.removeAll();drawnPage=nil
        chart=nil;window?.acceptsMouseMovedEvents=false
        layer?.removeAnimation(forKey:"tab")
        releaseDesktop()
        layer?.contents=nil
    }
    func prepareLists() {
        if page != .tasks || !wide {inboxSelection=nil;displayedSelection=nil}
        if page != .tasks || (wide && timeline.open) {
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
                scroll.scrollerKnobStyle=isLightTheme ? .dark:.light
                scroll.frame=box
                let rows=i==1 ? controller.recentCount:controller.runningCount
                let docH=max(box.height,CGFloat(rows)*rowHeight)
                let wasEmpty=scroll.documentView?.frame.height ?? 0 < 1
                scroll.documentView?.setFrameSize(NSSize(width:scroll.contentSize.width,height:docH))
                if menuWorkspace && wasEmpty && docH>box.height {
                    scroll.contentView.scroll(to:NSPoint(x:0,y:docH-box.height))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
                (scroll.documentView as? TaskDocument)?.refresh()
            }
        }
    }
    private func syncProbe() {
        window?.acceptsMouseMovedEvents = (chart != nil && page == .tokens) || (edgeMini && controller.presentation.expanded) || orbMini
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
        displayedInbox=[];displayedInboxHeight=0;displayedPrompt=nil
        displayedContext=nil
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
                item.cornerCurve = .continuous
                item.borderWidth=0
                item.zPosition = -1
                layer.insertSublayer(item,at:0)
                desktop=item
            }
            item.backgroundColor=glassInk.cgColor
            item.contentsScale=layer.contentsScale
            item.frame=layer.bounds
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || !OrbitTheme.current.isTranslucent {
                let theme=OrbitTheme.current
                let rim=desktopRim ?? {
                    let g=CAGradientLayer()
                    g.startPoint=CGPoint(x:0,y:0)
                    g.endPoint=CGPoint(x:1,y:1)
                    return g
                }()
                if desktopRimTheme != theme {
                    switch theme {
                    case .glass:
                        rim.colors=[rgb(0xFFFFFF,0.36).cgColor,rgb(0xE8F4FF,0.12).cgColor,rgb(0xFFFFFF,0.02).cgColor,
                                    rgb(0x000000,0.10).cgColor,rgb(0x000000,0.18).cgColor]
                        rim.locations=[0,0.24,0.52,0.80,1]
                    case .dark:
                        rim.colors=[rgb(0xFFFFFF,0.16).cgColor,rgb(0xFFFFFF,0.06).cgColor,rgb(0xFFFFFF,0.02).cgColor,
                                    rgb(0x000000,0.24).cgColor]
                        rim.locations=[0,0.25,0.55,1]
                    case .light:
                        rim.colors=[rgb(0xFFFFFF,0.95).cgColor,rgb(0x111827,0.08).cgColor,rgb(0x111827,0.12).cgColor]
                        rim.locations=[0,0.42,1]
                    case .warm:
                        rim.colors=[rgb(0xFFFFFF,0.95).cgColor,rgb(0x1C1917,0.07).cgColor,rgb(0x1C1917,0.11).cgColor]
                        rim.locations=[0,0.42,1]
                    }
                    desktopRimTheme=theme
                }
                if rim.superlayer !== item {item.addSublayer(rim);desktopRim=rim}
                if desktopRimSize != layer.bounds.size {
                    rim.frame=layer.bounds
                    let mask=CAShapeLayer()
                    mask.frame=rim.bounds
                    mask.path=OrbitGlass.continuousPath(rim.bounds.insetBy(dx:0.6,dy:0.6),radius:glassRadius)
                    mask.fillColor=nil
                    mask.strokeColor=NSColor.white.cgColor
                    mask.lineWidth=1.25
                    rim.mask=mask
                    desktopRimSize=layer.bounds.size
                }
            } else {
                desktopRim?.removeFromSuperlayer();desktopRim=nil;desktopRimSize = .zero;desktopRimTheme=nil
            }
            item.setNeedsDisplay()
            // Painting also constructs hit targets for this exact frame.
            item.displayIfNeeded()
        } else {
            releaseDesktop()
            // The detail, pointer and rate labels already have separate layers.
            // Avoid backing the transparent part of the expanded window.
            if edgeMini && controller.presentation.expanded && w>80 {
                let left=controller.presentation.left
                layer.contentsGravity=left ? .left:.right
                layer.contents=image(in:r(left ? 0:w-80,0,80,h),paintPage)
            } else {
                layer.contentsGravity = .resize
                layer.contents=image(in:bounds,paintPage)
            }
        }
    }
    fileprivate func paintPage() {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        cg.saveGState()
        if wide {
            if !OrbitTheme.current.isTranslucent {
                let path=OrbitGlass.continuousPath(bounds,radius:glassRadius)
                OrbitGlass.paintSurface(cg,path:path,bounds:bounds,frost:glassInk,lightStrength:1.0,directional:true)
            }
        } else {
            background(cg)
        }
        if workspace {
            drawWorkspace()
            cg.restoreGState()
            return
        }
        switch page {
        case .mini:if edgeMini {edgeDock()} else if orbMini {drawOrb()} else {mini()}
        case .pulse:break // window only, hosted in its own animated subview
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
        return OrbitGlass.continuousPath(NSRect(origin:.zero,size:size),radius:glassRadius)
    }
    private func background(_ cg:CGContext) {
        if edgeMini || orbMini {return}
        let path=contour(bounds.size)
        if controller.presentation.mode != .notch {
            OrbitGlass.paintSurface(cg,path:path,bounds:bounds,frost:glassInk,lightStrength:1.0,directional:true)
            return
        }
        cg.addPath(path);cg.clip()
        if page == .mini {fill(bounds,.black);return}
        let theme=OrbitTheme.current
        let solid=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || !theme.isTranslucent
        let stop=min(0.42,(top+6)/h)
        switch theme {
        case .glass:
            let color: (Int,CGFloat)->NSColor={hex,alpha in rgb(hex,solid ? 1:alpha)}
            let lowerAlpha:CGFloat = { if #available(macOS 26,*) {return 0.22}; return 0.43 }()
            let midAlpha:CGFloat = { if #available(macOS 26,*) {return 0.34}; return 0.56 }()
            gradient(cg,[.black,.black,color(0x020408,0.92),color(0x070D17,0.58),color(0x0A1220,midAlpha),color(0x0D1524,lowerAlpha)],
                     [0,stop,stop+(1-stop)*0.16,stop+(1-stop)*0.40,stop+(1-stop)*0.72,1],
                     CGPoint.zero,CGPoint(x:0,y:h))
            if !solid {
                cg.saveGState()
                cg.addPath(path);cg.setLineWidth(1.5);cg.replacePathWithStrokedPath();cg.clip()
                gradient(cg,[.clear,.clear,rgb(0xDCEFFF,0.16),rgb(0xFFFFFF,0.30),rgb(0x000000,0.18)],
                         [0,stop,0.58,0.84,1],CGPoint(x:0,y:0),CGPoint(x:w*0.85,y:h))
                cg.restoreGState()
            }
        case .dark:
            gradient(cg,[.black,.black,rgb(0x121316),rgb(0x14161A),rgb(0x0F1013)],
                     [0,stop,stop+(1-stop)*0.16,stop+(1-stop)*0.55,1],CGPoint.zero,CGPoint(x:0,y:h))
            cg.saveGState()
            cg.addPath(path);cg.setLineWidth(1.1);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[.clear,.clear,rgb(0xFFFFFF,0.12),rgb(0xFFFFFF,0.16),rgb(0x000000,0.28)],
                     [0,stop,0.55,0.82,1],CGPoint(x:0,y:0),CGPoint(x:w*0.85,y:h))
            cg.restoreGState()
        case .light:
            gradient(cg,[rgb(0xF7F9FC),rgb(0xF4F6FA),rgb(0xEEF2F7)],
                     [0,0.52,1],CGPoint(x:0,y:top),CGPoint(x:0,y:h))
            cg.saveGState()
            cg.addPath(path);cg.setLineWidth(1.0);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[.clear,.clear,rgb(0x111827,0.10),rgb(0x111827,0.14)],
                     [0,stop,0.55,1],CGPoint(x:0,y:0),CGPoint(x:w,y:h))
            cg.restoreGState()
        case .warm:
            gradient(cg,[rgb(0xF7EFE6),rgb(0xF6F5F0),rgb(0xEFF5EC)],
                     [0,0.52,1],CGPoint(x:0,y:top),CGPoint(x:w,y:h))
            cg.saveGState()
            cg.addPath(path);cg.setLineWidth(1.0);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[.clear,.clear,rgb(0x1C1917,0.09),rgb(0x1C1917,0.13)],
                     [0,stop,0.55,1],CGPoint(x:0,y:0),CGPoint(x:w,y:h))
            cg.restoreGState()
        }
        cg.saveGState()
        cg.clip(to:r(0,0,w,top+1))
        fill(r(0,0,w,top+1),.black)
        cg.restoreGState()
    }
    private func mini() {
        if let id=controller.providerFocus,controller.pendingRequest == nil,controller.pendingInteractive==nil {miniProvider(id);return}
        let a=controller.focus,q=snapshot.quota(a)
        let limit=q?.limits(a).first
        let jobs=controller.jobs
        let others=Agent.allCases.filter{item in item != a && jobs.contains{$0.agent==item}}
        let x=page.shoulder+12+CGFloat(others.count)*5
        let cy=top/2
        for (idx,agent) in others.enumerated() {
            let pos=x-9-CGFloat(others.count-1-idx)*6
            fill(r(pos-1,cy-5,17,17),.black,8.5)
            logo(agent,pos,cy-4,15,false,darkSurface:true)
        }
        fill(r(x-1.6,cy-11,21,21),.black,10.5)
        logo(a,x,cy-(others.isEmpty ? 9:11),18,false,darkSurface:true)
        let left=r(x+22,0,wing-x-22,top)
        let right=r(w-wing+4,0,wing-page.shoulder-10,top)
        if let limit {
            label("\(limit.left)%",left,left.width<40 ? 11.5:13.5,.semibold,limit.left<=10 ? rgb(0xFFCA7D):.white,.center)

        } else {
            let over=a == .gemini && (snapshot.geminiCount ?? 0)>0 && -(snapshot.geminiSample ?? .distantPast).timeIntervalSinceNow<86400
            label(over ? tr("超限","Limit"):"—",left,12,.semibold,over ? rgb(0xFFCA7D):rgb(0xE9EFFB,0.92),.center)
        }
        tap(bounds){[unowned self] in controller.show(.desk)}
        if let speed=controller.liveText(.native(a)) {
            rateLabel(speed,right,11,darkSurface:true)
        } else if let reset=limit?.reset {
            label(shortRemaining(reset),right,12.5,.medium,.white,.center,true)
        } else if jobs.contains(where:{$0.agent==a}) && controller.pendingRequest==nil {
            runningOrbit(r(right.midX-11,cy-11,22,22))
        } else {label(tr("概览","Overview"),right,11.5,.medium,rgb(0xE9EFFB,0.88),.center)}
        if let item=controller.pendingRequest {
            fill(right,.black)
            if item.agent==a {
                symbol(item.symbol,r(right.midX-28,0,19,top),rgb(0xFFCA7D),14)
                label(item.action,r(right.midX-7,0,38,top),12,.semibold,rgb(0xFFCA7D),.center)
            } else {
                logo(item.agent,right.midX-21,cy-8,16,item.codex,darkSurface:true)
                symbol(item.symbol,r(right.midX+2,0,20,top),rgb(0xFFCA7D),14)
            }
            tap(right){[unowned self] in controller.openRequest(item)}
        } else if let prompt=controller.pendingInteractive {
            fill(right,.black)
            let sym=prompt.kind == .permission ? "lock.shield":"questionmark.bubble"
            symbol(sym,r(right.midX-28,0,19,top),rgb(0xFFCA7D),14)
            label(prompt.kind == .permission ? tr("审批","Review"):tr("回答","Reply"),r(right.midX-7,0,38,top),12,.semibold,rgb(0xFFCA7D),.center)
            tap(right){[unowned self] in controller.showInteractivePrompt()}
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
        let width=min(224,wing-pad-52)
        let bar=r(pad+12,(top-30)/2,width,30)
        let barText=NSColor.white,barSub=rgb(0xE9EFFB,0.88),barRule=rgb(0xFFFFFF,0.16),barMint=rgb(0x70E6DC)
        fill(bar,rgb(0x151518),12)
        let tabs:[(Page,String,String)]=[(.desk,"house",tr("概览","Home")),(.tasks,"text.bubble",tr("任务","Tasks")),(.tokens,"chart.xyaxis.line", "Token")]
        for (i,item) in tabs.enumerated() {
            let seg=r(bar.minX+2+CGFloat(i)*(width-4)/3,bar.minY+2,(width-4)/3,26)
            let active=page==item.0
            if active {fill(seg,rgb(0x343438),10,barRule)}
            let title=width<208 ? "":item.2
            let center=title.isEmpty ? seg.midX:seg.midX-(Language.english || i==2 ? 19:16)
            symbol(item.1,r(center-9,seg.minY,18,26),active ? barText:barSub,12.5)
            label(title,r(center+12,seg.minY,seg.maxX-center-14,26),12,.medium,active ? barText:barSub)
            if i==1 && controller.runningCount>0 {fill(r(seg.maxX-8,seg.minY+4,4,4),barMint,2)}
            tap(seg){[unowned self] in
                if item.0 == .desk {controller.services.openHome()}
                controller.show(item.0)
            }
        }
        orbitShortcut(r(26,(top-22)/2,22,22),darkSurface:true)
        pulseShortcut(r(bar.maxX+3,(top-28)/2,28,28),ink:barSub)
        let gear=r(w-pad-67,0,33,top)
        let close=r(w-pad-31,0,34,top)
        if page != .providers {
            symbol("plus",addBox,barSub,15,.medium)
            tap(addBox){[unowned self] in controller.providerSettings()}
        }
        symbol("gearshape",gear,barSub,14)
        symbol("chevron.up",close,barSub,13)
        tap(gear){[unowned self] in controller.show(.preferences)}
        tap(close){[unowned self] in controller.show(.mini)}
        tap(memoryBox){[unowned self] in controller.toggleMemory()}
    }
    private func drawMemory() {
        guard let m=controller.memory else {return}
        let box=memoryBox
        let barSub=rgb(0xE9EFFB,0.92)
        let tint=m.pressure == 4 ? rgb(0xFF908C):m.pressure == 2 ? rgb(0xFFCA7D):barSub
        let info=controller.detail ? m.details:m.value
        var size:CGFloat=controller.detail ? 10.5:12
        if controller.detail {
            let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium)
            let natural=(info as NSString).size(withAttributes:[.font:font]).width
            size=min(size,size*(box.width-2)/max(natural,1))
        }
        let n=label(info,box,max(8,size),.medium,barSub,.right,true)
        if n+23<box.width {symbol("memorychip",r(box.maxX-n-25,0,19,top),tint,12.5)}
    }
    func stamp(_ date:Date?)->String {
        guard let date else {return "—"}
        if Calendar.current.isDateInToday(date) {return hm(date)}
        let c=Calendar.current.dateComponents([.month,.day],from:date)
        return "\(c.month!)/\(c.day!) "+hm(date)
    }
    private func clientTitle(_ agent:Agent,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat) {
        let google=agent == .gemini,ag=agent == .antigravity
        let plan=controller.membership(agent)
        let googlePlan=google && plan?.hasPrefix("Ultra")==true && controller.overviewQuota(agent)?.second != nil
        let verify=googlePlan && plan=="Ultra"
        let badge=verify ? "Ultra ↗":plan ?? (ag ? "":tr("未识别","Unknown"))
        let name=agent.rawValue
        let end=x+width-30
        let badgeSize:CGFloat=ag || (google && badge.count>6) ? 10:11
        let badgeWidth=badge.isEmpty ? 0:ceil((badge as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:badgeSize,weight:.medium)]).width)+9
        let space=end-x-32-badgeWidth
        let natural=(name as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:17,weight:.semibold)]).width
        let size=min(17,floor(17*(space-1)/natural*2)/2)
        logo(agent,x,y+3,21)
        let length=label(name,r(x+27,y,space,26),size,.semibold)
        let box=r(x+32+length,y+3,badgeWidth,20)
        if !badge.isEmpty {
            fill(box,wash,6)
            label(badge,box,badgeSize,.medium,verify ? mint:plan==nil ? muted:sub,.center)
            if googlePlan {tap(box){[unowned self] in controller.checkUltra()}}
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
    // Keep the API equivalent separate from the provider's actual spend.
    // The narrowest surface is the 72-point edge rail.
    @discardableResult
    func todayAPILabel(_ card:ServiceCard? = nil,in box:NSRect,size:CGFloat=10.5,align:NSTextAlignment = .left)->String {
        let value=controller.todayAPIValue(card)
        let line=tr("API 价格 ","API price ")+(value ?? "—")
        var points=size
        if box.width<100 {
            let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:.medium)
            let width=(line as NSString).size(withAttributes:[.font:font]).width
            points=min(size,size*(box.width-2)/max(1,width))
        }
        label(line,box,points,.medium,value==nil ? muted:sub,align,true)
        return line
    }
    func cardToday(_ item:ServiceCard,_ tokens:String,known:Bool,x:CGFloat,y:CGFloat,width:CGFloat,cost:String?=nil) {
        fill(r(x,y,width,0.65),rule)
        let row=y+(cost==nil ? 3:1)
        label(tr("今日 Token","Tokens today"),r(x,row,width-93,20),12,.medium,sub)
        label(tokens,r(x+width-104,row,104,20),15,.semibold,known ? text:muted,.right,true)
        todayAPILabel(item,in:r(x,row+20,width,14),align:.right)
        if let cost {
            label(tr("今日消费","Spent today"),r(x,row+34,width-95,17),11,.medium,sub)
            label(cost,r(x+width-117,row+34,117,17),12,.semibold,mint,.right,true)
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
            let q=controller.overviewQuota(a)
            tap(r(x-6,y-2,width+12,54)){[unowned self] in controller.open(a)}
            clientTitle(a,x,y,width)
            let reload=r(x+width-24,y-1,28,28)
            let busy=(a == .openAI && controller.loading) || (a == .gemini && controller.sync.querying) || (a == .antigravity && controller.gravityBusy)
            symbol(busy ? "ellipsis":"arrow.clockwise",reload,muted,12)
            let date=snapshot.timestamp(a)
            label(controller.contextText(.native(a)) ?? (tr("更新于 ","Updated ")+stamp(date)),r(x,y+29,width,18),11.5,.medium,muted)
            tap(reload){[unowned self] in controller.refresh(a)}
            let limits=q?.limits(a) ?? []
            if limits.isEmpty {
                let missing=a == .antigravity ? controller.gravityError?.message:nil
                let message=busy ? tr("正在刷新…","Refreshing…"):missing ?? tr("暂无额度数据","Quota unavailable")
                label(message,r(x,y+91,width,22),12.5,.medium,muted,.center)
            } else {
                let single=limits.count==1
                for (j,limit) in limits.enumerated() {
                    allowance(limit,x,y+(single ? 76:61+CGFloat(j)*55),width,single:single)
                }
            }
            tap(r(x-5,y+54,width+10,112)){[unowned self] in controller.open(a)}
            tap(r(x-5,y+170,width+10,40)){[unowned self] in controller.selectAgent(a);controller.selectSpan(.today);controller.show(.tokens)}
            let amount=day.count(a)
            cardToday(item,controller.tokensBusy ? "…":million(amount),known:amount != nil,x:x,y:y+170,width:width)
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
        let title=day.totals.count+day.providers.count<controller.services.cards.count ? tr("今日已记录","Recorded today"):tr("今日合计","Today")
        label(title,r(49,y+5,196,16),11,.medium,sub)
        let amount=controller.tokensBusy ? "…":exact(day.count(nil))
        let fontSize:CGFloat=amount.count>11 ? 19:22
        let m=label(amount,r(48,y+20,162,27),fontSize,.medium,text,.left,true)
        label("tokens",r(54+m,y+24,48,22),11.5,.medium,sub)
        todayAPILabel(in:r(49,y+47,196,15))
        let series=controller.usage(.week)
        if series.count(nil) != nil {spark(Array(series.values.prefix(series.shown)),in:r(w-355,y+22,156,25),color:mint)}
    }
    private func settings() {
        let x:CGFloat=37
        let isWindow=controller.presentation.mode == .window
        let leading=isWindow ? x+61:x
        let back=r(leading-6,0,85,top)
        symbol("chevron.left",r(leading-4,0,17,top),notchTopText,11)
        crispLabel(tr("设置","Settings"),r(leading+17,0,67,top),13,.semibold,notchTopText)
        tap(back){[unowned self] in controller.closeSettings()}
        let close=r(w-x-59,0,62,top)
        crispLabel(tr("完成","Done"),close,13,.medium,notchTopSub,.right)
        tap(close){[unowned self] in controller.closeSettings()}
        if isWindow {
            pane(r(16,top+6,w-32,h-top-20),radius:16,windowFrost:true)
        }
        if guardOpen {guardSettings();return}
        let y=top+19
        label(tr("语言","Language"),r(x,y,120,34),14,.medium)
        let box=r(w-x-182,y,182,34)
        segmentedBar(box,radius:12)
        for i in 0...1 {
            let b=r(box.minX+3+CGFloat(i)*88,y+3,88,28)
            let active=Language.english==(i==1)
            segmentedPill(b,active:active,radius:9)
            label(i==0 ? "简体中文":"English",b,13,.medium,active ? (isLightTheme ? text:mint):text,.center)
            tap(b){[unowned self] in controller.chooseLanguage(i==1)}
        }
        fill(r(x,y+53,w-x*2,0.7),rule)
        label(tr("显示方式","Display mode"),r(x,y+62,w-2*x,19),12,.medium,sub)
        let modes=DisplayMode.allCases
        let segment=(w-x*2-CGFloat(modes.count-1)*6)/CGFloat(modes.count)
        for (i,mode) in modes.enumerated() {
            let b=r(x+CGFloat(i)*(segment+6),y+88,segment,53)
            let selected=mode==controller.preferredDisplay
            let ink=selected ? mint:sub
            fill(b,selected ? mint.withAlphaComponent(isLightTheme ? 0.12:0.15):wash,11,selected ? mint.withAlphaComponent(0.55):rule)
            symbol(mode.symbol,r(b.midX-12,b.minY+4,24,24),ink,15)
            label(mode.title,r(b.minX+2,b.minY+28,b.width-4,19),modes.count>4 && Language.english ? 10.5:12,.medium,ink,.center)
            tap(b){[unowned self] in controller.switchDisplay(mode)}
        }
        label(tr("界面风格","Appearance"),r(x,y+150,w-2*x,19),12,.medium,sub)
        let themes=OrbitTheme.allCases
        let themeW=(w-x*2-CGFloat(themes.count-1)*6)/CGFloat(themes.count)
        for (i,theme) in themes.enumerated() {
            let b=r(x+CGFloat(i)*(themeW+6),y+174,themeW,44)
            let selected=theme==OrbitTheme.current
            fill(b,selected ? mint.withAlphaComponent(isLightTheme ? 0.11:0.15):wash,11,selected ? mint.withAlphaComponent(0.50):rule)
            let swatch:NSColor = theme == .glass ? rgb(0x63C5F2):theme == .light ? rgb(0xF8FAFC):theme == .dark ? rgb(0x1C1E22):rgb(0xE8D9C5)
            let dot=r(b.minX+11,b.midY-6,12,12)
            fill(dot,swatch,6,theme.isLight ? rgb(0x111827,0.20):rgb(0xFFFFFF,0.28))
            label(theme.title,r(dot.maxX+6,b.minY,b.width-34,b.height),12,selected ? .semibold:.medium,selected ? (isLightTheme ? text:mint):text,.left)
            tap(b){[unowned self] in controller.chooseTheme(theme)}
        }
        fill(r(x,y+228,w-x*2,0.7),rule)
        let connections=r(x,y+234,(w-x*2-14)/2,34)
        symbol("square.grid.2x2",r(x,connections.minY,18,34),mint,13)
        label(tr("服务与用量","Connections"),r(x+27,connections.minY,190,34),13.5,.medium)
        symbol("chevron.right",r(connections.maxX-16,connections.minY,16,34),sub,11)
        tap(connections){[unowned self] in controller.providerSettings()}
        let alerts=connections.offsetBy(dx:connections.width+14,dy:0)
        symbol("bell.badge",r(alerts.minX,alerts.minY,18,34),gold,13)
        label(tr("用量预警","Usage alerts"),r(alerts.minX+27,alerts.minY,alerts.width-49,34),13.5,.medium)
        symbol("chevron.right",r(alerts.maxX-16,alerts.minY,16,34),sub,11)
        tap(alerts){[unowned self] in guardOpen=true;needsDisplay=true}
        let custom=controller.presentation.mode == .menu
        if custom {
            label(tr("菜单栏显示","Menu bar"),r(x,y+272,w-2*x,19),12,.medium,sub)
            let order=controller.presentation.indicators
            let detail=order.count>1 ? order.map{$0.title}.joined(separator:"  ›  "):tr("按点击顺序，最多三项","Pick up to three in order")
            label(detail,r(x+112,y+272,w-2*x-112,19),11,.medium,sub,.right)
            let choices=OrbitPresentation.Indicator.allCases,step=(w-2*x)/CGFloat(choices.count)
            for (i,choice) in choices.enumerated() {
                let b=r(x+step*CGFloat(i),y+296,step-2,28)
                let active=order.contains(choice)
                fill(b,active ? mint.withAlphaComponent(0.16):wash,8,active ? mint.withAlphaComponent(0.42):rule)
                label(choice.title,b,11,.medium,active ? mint:text,.center)
                tap(b){[unowned self] in controller.presentation.setIndicator(choice)}
            }
        }
        let quit=r(x,y+(custom ? 334:274),w-x*2,34)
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
            displayedPrompt = .desktop(item)
            logo(item.agent,36,y+6,30,item.codex)
            if case .permission(let req)=item,req.canActInPlace {
                label(item.name+"  ·  "+item.headline,r(79,y-2,w-258,20),12.5,.semibold,gold)
                label(item.caption,r(79,y+18,w-258,28),14.5,.semibold)
                tap(bounds){[unowned self] in controller.openRequest(item)}
                let allowBox=r(w-184,y+7,64,30)
                let denyBox=r(w-114,y+7,56,30)
                let jumpBox=r(w-52,y+7,26,30)
                fill(allowBox,mint.withAlphaComponent(0.16),15,mint.withAlphaComponent(0.45))
                label(tr("允许","Allow"),allowBox,12.5,.semibold,mint,.center)
                tap(allowBox){[unowned self] in controller.decidePermission(req,approve:true)}
                fill(denyBox,rgb(0xFF6B7A,0.16),15,rgb(0xFF6B7A,0.38))
                label(tr("拒绝","Deny"),denyBox,12.5,.semibold,rgb(0xFF9AA4),.center)
                tap(denyBox){[unowned self] in controller.decidePermission(req,approve:false)}
                fill(jumpBox,wash,13,rule)
                symbol("arrow.up.right",jumpBox,sub,11,.semibold)
                tap(jumpBox){[unowned self] in controller.openRequest(item)}
            } else {
                label(item.name+"  ·  "+item.headline,r(79,y-2,w-132,20),12.5,.semibold,gold)
                label(item.caption,r(79,y+18,w-194,28),15,.semibold)
                let target=r(w-103,y+7,70,30)
                fill(target,gold.withAlphaComponent(0.13),15)
                label(tr("查看","View"),r(target.minX+5,target.minY,42,30),13,.semibold,gold,.center)
                symbol("arrow.up.right",r(target.maxX-25,target.minY,16,30),gold,11,.semibold)
                tap(bounds){[unowned self] in controller.openRequest(item)}
            }
        case .interactive(let prompt):
            displayedPrompt = .hook(prompt)
            switch prompt.card {
            case .native(let a):logo(a,36,y+6,30,prompt.source=="codex")
            case .provider(let id):providerLogo(id,36,y+6,30)
            case nil:orbitMark(r(36,y+6,30,30))
            }
            if prompt.kind == .permission {
                label(prompt.hookLabel+"  ·  "+prompt.headline,r(79,y-2,w-240,20),12.5,.semibold,gold)
                label(prompt.caption,r(79,y+18,w-240,28),14.5,.semibold)
                let allowBox=r(w-164,y+7,68,30)
                let denyBox=r(w-90,y+7,62,30)
                fill(allowBox,mint.withAlphaComponent(0.16),15,mint.withAlphaComponent(0.45))
                label(tr("允许","Allow"),allowBox,12.5,.semibold,mint,.center)
                tap(allowBox){[unowned self] in controller.resolveInteractive(prompt,decision:.allow)}
                fill(denyBox,rgb(0xFF6B7A,0.16),15,rgb(0xFF6B7A,0.38))
                label(tr("拒绝","Deny"),denyBox,12.5,.semibold,rgb(0xFF9AA4),.center)
                tap(denyBox){[unowned self] in controller.resolveInteractive(prompt,decision:.deny)}
            } else {
                let choices=prompt.visibleOptions(limit:2,width:prompt.options.count==1 ? 112:56,size:12)
                let rightReserve:CGFloat=choices.isEmpty ? 156:208
                label(prompt.hookLabel+"  ·  "+prompt.headline,r(79,y-2,w-rightReserve-84,20),12.5,.semibold,gold)
                label(prompt.caption,r(79,y+18,w-rightReserve-84,28),14,.semibold)
                if choices.isEmpty {
                    let replyBox=r(w-154,y+7,68,30)
                    let closeBox=r(w-80,y+7,54,30)
                    fill(replyBox,mint.withAlphaComponent(0.16),15,mint.withAlphaComponent(0.45))
                    label(tr("回复","Reply"),replyBox,12.5,.semibold,mint,.center)
                    tap(replyBox){[unowned self] in controller.replyToInteractive(prompt)}
                    fill(closeBox,wash,15,rule)
                    label(tr("忽略","Skip"),closeBox,12,.medium,sub,.center)
                    tap(closeBox){[unowned self] in controller.resolveInteractive(prompt,decision:.cancelled)}
                } else {
                    let replyIcon=r(w-54,y+7,28,30)
                    fill(replyIcon,wash,14,rule)
                    symbol("square.and.pencil",replyIcon,sub,12,.semibold)
                    tap(replyIcon){[unowned self] in controller.replyToInteractive(prompt)}
                    let pillW:CGFloat=choices.count==1 ? 124:68
                    for (i,opt) in choices.enumerated() {
                        let bx=w-54-CGFloat(choices.count-i)*(pillW+6)
                        let box=r(bx,y+7,pillW,30)
                        let primary = i==0
                        fill(box,primary ? mint.withAlphaComponent(0.16):wash,15,primary ? mint.withAlphaComponent(0.45):rule)
                        label(opt,box.insetBy(dx:6,dy:0),12,.semibold,primary ? mint:text,.center)
                        tap(box){[unowned self] in controller.resolveInteractive(prompt,decision:.reply(opt))}
                    }
                }
            }
        case .finished(let result):
            let job=result.job
            logo(job.agent,36,y+6,30,job.isCodex)
            let ink=result.end == .done ? mint:gold
            label(job.app+"  ·  "+result.end.label+"  ·  "+elapsed(result.at.timeIntervalSince(job.start)),r(79,y-2,w-128,19),12,.medium,ink)
            label(job.displayTitle,r(79,y+17,w-213,29),15,.semibold)
            label(million(controller.tokens(for:job)),r(w-128,y+16,90,30),15,.semibold,text,.right,true)
            tap(r(30,y-4,w-60,55)){[unowned self] in controller.open(job.agent)}
        case .guardAlert(let alert):guardBanner(alert,y:y)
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
