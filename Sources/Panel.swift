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
    case interactive(InteractivePrompt)
    var interactive:InteractivePrompt? {if case .interactive(let item)=self {return item};return nil}
    case finished(ResultEvent)
    case low(Agent,WindowLimit)
    case over(Int)
    case providerLow(ProviderID,ProviderWindow)
    case providerTask(ProviderTask)
    var task:ProviderTask? {if case .providerTask(let item)=self {return item};return nil}
    var urgent:Bool {attention != nil || interactive != nil || task?.state.waiting == true}
    var hasInlineActions:Bool {
        if interactive != nil {return true}
        if case .attention(.permission(let req))=self {return req.canActInPlace}
        return false
    }
}

final class TopPanel:NSPanel {
    override var canBecomeMain:Bool {false}
    override var canBecomeKey:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    private let holder=NSView()
    private var effect:NSView?
    private var current:Page?
    private var serial=0
    private(set) var closing=false
    private(set) var animatingMenu=false
    private var menuAnimTimer:Timer?

    private func stopMenuAnimation() {
        menuAnimTimer?.invalidate()
        menuAnimTimer=nil
        animatingMenu=false
    }

    private func animateMenuFrame(_ canvas:IslandView,from startFrame:NSRect,to endFrame:NSRect,
                                  canvasHeight:CGFloat?=nil,
                                  fromAlpha:CGFloat,toAlpha:CGFloat,duration:TimeInterval,
                                  easeIn:Bool=false,hideOnFinish:Bool=false,onDone:(()->Void)?=nil) {
        stopMenuAnimation()
        let revision=serial
        let begin=CACurrentMediaTime()
        let topY=endFrame.maxY
        let contentH=canvasHeight ?? endFrame.height
        animatingMenu=true
        alphaValue=fromAlpha
        setFrame(startFrame,display:false)
        holder.frame=NSRect(origin:.zero,size:startFrame.size)
        canvas.frame=NSRect(x:0,y:startFrame.height-contentH,width:endFrame.width,height:contentH)
        canvas.glass.syncMenuBounds(holder.bounds)
        orderFrontRegardless()
        let timer=Timer(timeInterval:1.0/120.0,repeats:true) { [weak self,weak canvas] t in
            guard let self,let canvas,self.serial==revision else {t.invalidate();return}
            let raw=min(1.0,max(0.0,(CACurrentMediaTime()-begin)/max(0.05,duration)))
            let p:CGFloat=easeIn ? CGFloat(raw*raw*(3-2*raw)) : CGFloat(1-pow(1-raw,3))
            let h=max(20,(startFrame.height+(endFrame.height-startFrame.height)*p).rounded())
            let cur=NSRect(x:endFrame.minX,y:topY-h,width:endFrame.width,height:h)
            self.setFrame(cur,display:false)
            self.holder.frame=NSRect(origin:.zero,size:cur.size)
            canvas.frame=NSRect(x:0,y:cur.height-contentH,width:endFrame.width,height:contentH)
            canvas.glass.syncMenuBounds(self.holder.bounds)
            let alphaT:CGFloat=toAlpha>fromAlpha ? min(1,CGFloat(raw)*1.55) : p
            self.alphaValue=fromAlpha+(toAlpha-fromAlpha)*alphaT
            if raw>=1.0 {
                t.invalidate()
                self.menuAnimTimer=nil
                self.animatingMenu=false
                self.setFrame(endFrame,display:false)
                self.holder.frame=NSRect(origin:.zero,size:endFrame.size)
                canvas.frame=self.holder.bounds
                canvas.glass.syncMenuBounds(self.holder.bounds)
                self.alphaValue=toAlpha
                onDone?()
                if hideOnFinish {self.withdraw(canvas,menuClose:false)}
            }
        }
        RunLoop.main.add(timer,forMode:.common)
        menuAnimTimer=timer
    }

    func prepare(_ canvas:IslandView) {
        appearance=NSAppearance(named:OrbitTheme.current.isLight ? .aqua:.darkAqua)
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
        guard page != .mini && canvas.controller.presentation.mode == .notch && OrbitTheme.current.isTranslucent &&
              !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {
            (effect as? NSVisualEffectView)?.maskImage=nil
            effect?.layer?.mask=nil
            effect?.removeFromSuperview();effect=nil
            return
        }
        let rect=holder.bounds
        if let effect,effect.frame==rect {return}
        if #available(macOS 26,*) {
            // Notch uses native macOS 26 Liquid Glass below its black-to-clear bezel transition.
            let view=(effect as? NSGlassEffectView) ?? {
                let g=NSGlassEffectView()
                g.style = .clear
                g.tintColor=rgb(0x07101C,0.16)
                g.contentView=NSView()
                g.appearance=NSAppearance(named:.darkAqua)
                g.wantsLayer=true
                return g
            }()
            view.frame=rect
            view.cornerRadius=page.corner
            let mask=CAShapeLayer()
            mask.frame=view.bounds
            var flip=CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:rect.height)
            mask.path=page.outline(rect.size).copy(using:&flip)
            view.layer?.mask=mask
            if effect==nil {holder.addSubview(view,positioned:.below,relativeTo:canvas)}
            effect=view
            return
        }
        let view=(effect as? NSVisualEffectView) ?? NSVisualEffectView()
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

    func withdraw(_ canvas:IslandView,to camera:NSRect?=nil,menuClose:Bool=false) {
        if let camera,isVisible,current?.expanded==true,!closing,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            display(canvas,page:.mini,at:camera,testing:false,hideAfter:true)
            return
        }
        if menuClose,isVisible,!closing,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            serial+=1
            closing=true
            ignoresMouseEvents=true
            let start=frame
            let targetH:CGFloat=min(24,start.height)
            let end=NSRect(x:start.minX,y:start.maxY-targetH,width:start.width,height:targetH)
            animateMenuFrame(canvas,from:start,to:end,canvasHeight:start.height,fromAlpha:alphaValue,toAlpha:0,duration:0.18,easeIn:true,hideOnFinish:true)
            return
        }
        stopMenuAnimation()
        serial+=1
        closing=false
        current=nil
        alphaValue=1
        holder.layer?.opacity=1
        holder.layer?.mask=nil
        holder.layer?.removeAllAnimations()
        canvas.layer?.removeAllAnimations()
        if isVisible {orderOut(nil)}
        (effect as? NSVisualEffectView)?.maskImage=nil
        effect?.layer?.mask=nil
        effect?.removeFromSuperview();effect=nil
        canvas.releaseSurface()
        if frame.height>canvas.top {setContentSize(NSSize(width:1,height:1))}
    }

    func display(_ canvas:IslandView,page:Page,at desired:NSRect,testing:Bool,fromOrbit:NSRect?=nil,hideAfter:Bool=false) {
        attach(canvas)
        let mode=canvas.controller.presentation.mode
        hasShadow = mode != .notch && !canvas.orbMini
        if mode == .orb {
            level = page == .banner ? NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1) : .floating
            collectionBehavior=[.canJoinAllSpaces,.ignoresCycle]
        } else {
            level=NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+2)
            collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        }
        serial+=1
        stopMenuAnimation()
        let revision=serial,oldSize=fromOrbit?.size ?? frame.size,old=fromOrbit == nil ? current:.mini
        let reduceMotion=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animated = !testing && mode == .notch && ((isVisible && !closing) || fromOrbit != nil) && !reduceMotion
        let edgeAnimated = !testing && (mode == .edge || mode == .orb) && !reduceMotion
        let menuAnimated = !testing && mode == .menu && !reduceMotion
        if !testing {ignoresMouseEvents=hideAfter}
        closing=false
        holder.layer?.mask=nil
        holder.layer?.removeAllAnimations()
        current=page
        let growing=old == .mini && page != .mini
        let shrinking=old != nil && old != .mini && page == .mini
        func applyFrame() {
            if shrinking || (page == .mini && !canvas.edgeMini && !canvas.orbMini && oldSize != desired.size) {canvas.releaseSurface()}
            appearance=NSAppearance(named:OrbitTheme.current.isLight ? .aqua:.darkAqua)
            alphaValue=1
            setFrame(desired,display:false)
            holder.frame=NSRect(origin:.zero,size:desired.size)
            canvas.frame=holder.bounds
            glass(canvas,page)
            if mode != .notch || canvas.alertOnly {canvas.glass.install(in:canvas)}
            canvas.needsDisplay=true
            if !testing {orderFrontRegardless()}
        }
        if menuAnimated {
            let wasVisible=isVisible && !closing && alphaValue>0.05
            holder.layer?.opacity=1
            let livePull=canvas.controller.presentation.menuPullExtra>0
            if livePull {
                applyFrame()
                return
            }
            // 1. Opening from menu bar: smooth 120Hz real-window height glide down from menu bar.
            if !wasVisible {
                applyFrame()
                canvas.displayIfNeeded()
                let startH:CGFloat=min(28,desired.height)
                let start=NSRect(x:desired.minX,y:desired.maxY-startH,width:desired.width,height:startH)
                animateMenuFrame(canvas,from:start,to:desired,fromAlpha:0,toAlpha:1,duration:0.24)
                return
            }
            // 2. Growing (Stage 1 -> Stage 2) or Folding (Stage 2 -> Stage 1):
            //    smooth 120Hz real-window height glide anchored to the menu bar edge.
            if abs(desired.height-oldSize.height)>6 && abs(desired.width-oldSize.width)<4 {
                let start=frame
                let expanding=desired.height>start.height
                if expanding {
                    applyFrame()
                    canvas.displayIfNeeded()
                    animateMenuFrame(canvas,from:start,to:desired,canvasHeight:desired.height,
                                     fromAlpha:1,toAlpha:1,duration:0.28,easeIn:false)
                } else {
                    // Retract Stage 2 smoothly upward into Stage 1, then crossfade cleanly into Stage 1 content.
                    animateMenuFrame(canvas,from:start,to:desired,canvasHeight:start.height,
                                     fromAlpha:1,toAlpha:1,duration:0.22,easeIn:true) { [weak canvas] in
                        guard let canvas else {return}
                        applyFrame()
                        let fade=CATransition()
                        fade.duration=0.12;fade.type = .fade
                        canvas.layer?.add(fade,forKey:"menuFoldSwap")
                        canvas.displayIfNeeded()
                    }
                }
                return
            }
            applyFrame()
            if let content=canvas.layer,old != page {
                let fade=CATransition()
                fade.duration=0.14;fade.type = .fade
                content.add(fade,forKey:"tab")
            }
            return
        }
        if edgeAnimated {
            let wasVisible=isVisible
            applyFrame()
            // Never apply CA transforms to NSGlassEffectView's superlayer (causes WindowServer box ghosting).
            // Crossfade the content layer smoothly instead.
            if let content=canvas.layer,wasVisible && (oldSize != desired.size || old != page) {
                let fade=CABasicAnimation(keyPath:"opacity")
                fade.fromValue=0.72;fade.toValue=1.0;fade.duration=0.14
                fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
                content.add(fade,forKey:"edgeFade")
            }
            return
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

    static func scaleAround(_ pivot:CGPoint,sx:CGFloat,sy:CGFloat,tx:CGFloat=0,ty:CGFloat=0,in layer:CALayer)->CATransform3D {
        let ox=layer.bounds.width*layer.anchorPoint.x
        let oy=layer.bounds.height*layer.anchorPoint.y
        let dx=pivot.x-ox,dy=pivot.y-oy
        var t=CATransform3DMakeTranslation(dx+tx,dy+ty,0)
        t=CATransform3DScale(t,sx,sy,1)
        t=CATransform3DTranslate(t,-dx,-dy,0)
        return t
    }
}
