import AppKit

enum Page {
    case mini,desk,tasks,tokens,preferences,banner,providers
    var dashboard:Bool {self == .desk || self == .tasks || self == .tokens || self == .providers}
    var expanded:Bool {dashboard || self == .preferences}
    var shoulder:CGFloat {self == .mini ? 10 : self == .banner || self == .preferences ? 15:20}
    var corner:CGFloat {self == .mini ? 14 : self == .banner || self == .preferences ? 25:36}

    // The top edge flows out into the menu bar. Keep identical path segments in
    // both states so Core Animation can interpolate the two contours directly.
    func outline(_ size:CGSize,shoulder:CGFloat?=nil,corner:CGFloat?=nil)->CGPath {
        let w=size.width,h=size.height,s=shoulder ?? self.shoulder,r=min(corner ?? self.corner,h-s)
        let path=CGMutablePath()
        path.move(to:.zero)
        path.addCurve(to:CGPoint(x:s,y:s),control1:CGPoint(x:s*0.61,y:0),control2:CGPoint(x:s,y:s*0.39))
        path.addLine(to:CGPoint(x:s,y:h-r))
        path.addCurve(to:CGPoint(x:s+r,y:h),control1:CGPoint(x:s,y:h-r*0.35),control2:CGPoint(x:s+r*0.35,y:h))
        path.addLine(to:CGPoint(x:w-s-r,y:h))
        path.addCurve(to:CGPoint(x:w-s,y:h-r),control1:CGPoint(x:w-s-r*0.35,y:h),control2:CGPoint(x:w-s,y:h-r*0.35))
        path.addLine(to:CGPoint(x:w-s,y:s))
        path.addCurve(to:CGPoint(x:w,y:0),control1:CGPoint(x:w-s,y:s*0.39),control2:CGPoint(x:w-s*0.61,y:0))
        path.closeSubpath()
        return path
    }
}
enum Notice {
    case attention(Attention)
    var attention:Attention? {if case .attention(let item)=self {return item};return nil}
    case finished(ResultEvent)
    case low(Agent,WindowLimit)
    case over(Int)
    case providerLow(ProviderID,ProviderWindow)
    case providerTask(ProviderTask)
    var task:ProviderTask? {if case .providerTask(let item)=self {return item};return nil}
    var urgent:Bool {attention != nil || task?.state.waiting == true}
}

final class TopPanel:NSPanel {
    override var canBecomeMain:Bool {false}
    override var canBecomeKey:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    private let holder=NSView()
    private var effect:NSVisualEffectView?
    private var current:Page?
    private var serial=0
    private(set) var closing=false

    func prepare(_ canvas:IslandView) {
        isOpaque=false
        backgroundColor = .clear
        hidesOnDeactivate=false
        isMovable=false
        isReleasedWhenClosed=false
        becomesKeyOnlyIfNeeded=true
        isFloatingPanel=true
        hasShadow=false
        level=NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+2)
        collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        animationBehavior = .none
        contentView=holder
        holder.wantsLayer=true
        canvas.wantsLayer=true
        canvas.layerContentsRedrawPolicy = .onSetNeedsDisplay
        holder.addSubview(canvas)
    }
    func attach(_ canvas:IslandView) {
        if canvas.superview !== holder {holder.addSubview(canvas)}
    }

    private func glass(_ canvas:IslandView,_ page:Page) {
        guard page != .mini && canvas.controller.presentation.mode == .notch && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {
            effect?.maskImage=nil;effect?.removeFromSuperview();effect=nil
            return
        }
        let rect=holder.bounds
        if let effect,effect.frame==rect {return}
        let view=effect ?? NSVisualEffectView()
        view.frame=rect
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.appearance=NSAppearance(named:.darkAqua)
        view.state = .active
        view.alphaValue=0.56
        // Preserve the bezier corners at native scale. Only the flat centre
        // and straight edges of this nine-part mask may stretch.
        let edge=page.shoulder+page.corner
        let size=NSSize(width:edge*2+2,height:edge+2)
        let path=page.outline(size)
        let mask=NSImage(size:size,flipped:true){_ in
            guard let cg=NSGraphicsContext.current?.cgContext else {return false}
            cg.addPath(path);cg.setFillColor(NSColor.white.cgColor);cg.fillPath()
            return true
        }
        mask.capInsets=NSEdgeInsets(top:page.shoulder,left:edge,bottom:page.corner,right:edge)
        mask.resizingMode = .stretch
        view.maskImage=mask
        if effect==nil {holder.addSubview(view,positioned:.below,relativeTo:canvas)}
        effect=view
    }

    func withdraw(_ canvas:IslandView,to camera:NSRect?=nil) {
        if let camera,isVisible,current?.expanded==true,!closing,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            display(canvas,page:.mini,at:camera,testing:false,hideAfter:true)
            return
        }
        serial+=1
        closing=false
        current=nil
        holder.layer?.mask=nil
        if isVisible {orderOut(nil)}
        effect?.maskImage=nil;effect?.removeFromSuperview();effect=nil
        canvas.releaseSurface()
        if frame.height>canvas.top {setContentSize(NSSize(width:1,height:1))}
    }

    func display(_ canvas:IslandView,page:Page,at desired:NSRect,testing:Bool,fromOrbit:NSRect?=nil,hideAfter:Bool=false) {
        attach(canvas)
        hasShadow=canvas.controller.presentation.mode != .notch
        serial+=1
        let revision=serial,oldSize=fromOrbit?.size ?? frame.size,old=fromOrbit == nil ? current:.mini
        let animated = !testing && canvas.controller.presentation.mode == .notch && ((isVisible && !closing) || fromOrbit != nil) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !testing {ignoresMouseEvents=hideAfter}
        closing=false
        holder.layer?.mask=nil
        current=page
        let growing=old == .mini && page != .mini
        let shrinking=old != nil && old != .mini && page == .mini
        func applyFrame() {
            if shrinking || (page == .mini && !canvas.edgeMini && oldSize != desired.size) {canvas.releaseSurface()}
            setFrame(desired,display:false)
            holder.frame=NSRect(origin:.zero,size:desired.size)
            canvas.frame=holder.bounds
            glass(canvas,page)
            if canvas.alertOnly {canvas.glass.install(in:canvas)}
            canvas.needsDisplay=true
            if !testing {orderFrontRegardless()}
        }
        guard animated,let old,let base=holder.layer,growing || shrinking else {
            if animated && old != page && oldSize==desired.size {
                let fade=CATransition()
                fade.duration=0.14;fade.type = .fade
                canvas.layer?.add(fade,forKey:"tab")
            }
            applyFrame()
            return
        }

        // Grow the physical window once. The compositor handles every animation
        // frame. On collapse, return the actual small hit area at completion.
        if growing {applyFrame()}
        closing=shrinking
        let box=holder.bounds.size
        func path(_ state:Page,_ size:CGSize,orbit:Bool=false)->CGPath {
            var t=CGAffineTransform(a:1,b:0,c:0,d:-1,tx:(box.width-size.width)/2,ty:box.height)
            let shape=orbit ? state.outline(size,shoulder:17,corner:30):state.outline(size)
            return shape.copy(using:&t)!
        }
        let anim=CABasicAnimation(keyPath:"path")
        let mask=CAShapeLayer()
        mask.frame=holder.bounds
        mask.path=path(page,desired.size)
        anim.fromValue=path(old,oldSize,orbit:fromOrbit != nil)
        anim.toValue=mask.path
        anim.duration=growing ? 0.32:0.22
        anim.timingFunction=growing ? CAMediaTimingFunction(controlPoints:0.19,0.86,0.28,1) :
                                     CAMediaTimingFunction(controlPoints:0.43,0,0.22,1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self,weak canvas] in
            guard let self,let canvas,self.serial==revision else {return}
            self.closing=false
            self.holder.layer?.mask=nil
            if hideAfter {self.withdraw(canvas)}
            else if shrinking {
                self.display(canvas,page:page,at:desired,testing:testing)
                canvas.displayIfNeeded()
            }
        }
        base.mask=mask
        mask.add(anim,forKey:"shape")
        if let blur=effect {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=growing ? 0:blur.alphaValue
            fade.toValue=growing ? blur.alphaValue:0
            fade.duration=anim.duration
            blur.layer?.add(fade,forKey:"glass")
        }
        CATransaction.commit()
    }
}
