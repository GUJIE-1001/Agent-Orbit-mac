import AppKit

// The resting window sits entirely behind the physical camera. AppKit sends
// crossings even when another app is active. No global pointer monitor.
final class IdleNotch:NSPanel {
    let camera:NSRect
    private let open:()->Void
    private let surface=NSView()
    private var cards:[ServiceCard]
    private var moving=false
    var displayedCards:[ServiceCard] {hovering ? cards:[]}
    private(set) var body:CAShapeLayer?
    private(set) var hovering=false
    private var resting:NSRect {
        NSRect(x:camera.minX+6,y:camera.minY+3,width:camera.width-12,height:camera.height-3)
    }
    var expanded:NSRect {
        let w=max(350,camera.width+56)
        return NSRect(x:(camera.midX-w/2).rounded(),y:camera.minY-79,width:w,height:camera.height+79)
    }
    private var motion:Bool {!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}

    init(camera:NSRect,cards:[ServiceCard]=[],open:@escaping()->Void) {
        self.camera=camera
        self.cards=Self.unique(cards)
        self.open=open
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque=false
        backgroundColor = .clear
        isReleasedWhenClosed=false
        isMovable=false
        hidesOnDeactivate=false
        hasShadow=false
        level=NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue+1)
        animationBehavior = .none
        collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        contentView=surface
        surface.wantsLayer=true
        compact()
    }
    func arm() {
        orderFrontRegardless()
        update(NSEvent.mouseLocation)
    }
    override func mouseEntered(with event:NSEvent) {update(NSEvent.mouseLocation)}
    override func mouseExited(with event:NSEvent) {update(NSEvent.mouseLocation)}
    override func sendEvent(_ event:NSEvent) {
        if event.type == .leftMouseDown {
            if hovering || resting.contains(NSEvent.mouseLocation) {open()}
        } else {super.sendEvent(event)}
    }
    func update(_ point:NSPoint) {
        if hovering {
            if !expanded.contains(point) {leave()}
        } else if resting.contains(point) {
            enter(cards:cards,animate:motion)
        }
    }

    private static func unique(_ cards:[ServiceCard])->[ServiceCard] {
        var seen=Set<ServiceCard>()
        return cards.filter{seen.insert($0).inserted}
    }

    // The controller already tracks running clients. Never poll for installed
    // applications or show a dormant service just to fill the ellipse.
    func setCards(_ next:[ServiceCard]) {
        guard next != cards else {return}
        let updated=Self.unique(next)
        guard updated != cards else {return}
        cards=updated
        guard hovering,let shell=body else {return}
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stopOrbit()
        Orbit.populate(shell,cards:cards,animate:moving && motion)
        CATransaction.commit()
    }

    private func track(_ box:NSRect) {
        for area in surface.trackingAreas where area.owner === self {surface.removeTrackingArea(area)}
        let rect=box.offsetBy(dx:-frame.minX,dy:-frame.minY)
        surface.addTrackingArea(NSTrackingArea(rect:rect,options:[.activeAlways,.mouseEnteredAndExited],owner:self,userInfo:nil))
    }
    private func compact() {
        surface.layer?.backgroundColor=NSColor.black.cgColor
        setFrame(resting,display:false)
        track(resting)
    }
    func disarm() {
        hovering=false
        orderOut(nil)
        clearBody()
    }
    private func stopOrbit() {
        func stop(_ layer:CALayer) {
            layer.removeAllAnimations()
            layer.sublayers?.forEach(stop)
        }
        body?.sublayers?.forEach(stop)
        body?.sublayers=nil
    }
    private func clearBody() {
        stopOrbit()
        body?.removeAllAnimations()
        body?.removeFromSuperlayer()
        body=nil
    }
    func enter(_ agents:[Agent],animate:Bool) {
        enter(cards:agents.map(ServiceCard.native),animate:animate)
    }
    func enter(cards:[ServiceCard],animate:Bool) {
        guard !hovering,let host=surface.layer else {return}
        self.cards=Self.unique(cards)
        moving=animate
        hovering=true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        clearBody()
        let box=expanded
        // Allow a few points of overshoot without resizing a window each frame.
        setFrame(box.insetBy(dx:-6,dy:-4).offsetBy(dx:0,dy:-4),display:false)
        track(box)
        host.backgroundColor=nil
        let shell=CAShapeLayer()
        shell.bounds=NSRect(origin:.zero,size:box.size)
        shell.anchorPoint=CGPoint(x:0.5,y:1)
        shell.position=CGPoint(x:frame.width/2,y:frame.height)
        var flip=CGAffineTransform(a:1,b:0,c:0,d:-1,tx:0,ty:box.height)
        shell.path=Page.mini.outline(box.size,shoulder:17,corner:30).copy(using:&flip)
        shell.fillColor=NSColor.black.cgColor
        shell.strokeColor=NSColor(white:0.9,alpha:0.16).cgColor
        shell.lineWidth=0.55
        shell.contentsScale=backingScaleFactor
        host.addSublayer(shell)
        body=shell
        Orbit.populate(shell,cards:self.cards,animate:animate)
        if animate {resize(shell,opening:true)}
    }
    private func resize(_ shell:CALayer,opening:Bool) {
        let small=CATransform3DMakeScale(camera.width/shell.bounds.width,camera.height/shell.bounds.height,1)
        let animation:CABasicAnimation
        if opening {
            let spring=CASpringAnimation(keyPath:"transform")
            spring.mass=1;spring.stiffness=425;spring.damping=26
            spring.duration=0.55
            animation=spring
        } else {
            animation=CABasicAnimation(keyPath:"transform")
            animation.duration=0.22
            animation.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
        }
        animation.fromValue=opening ? small:(shell.presentation()?.transform ?? CATransform3DIdentity)
        animation.toValue=opening ? CATransform3DIdentity:small
        if !opening {shell.transform=small}
        shell.add(animation,forKey:"resize")
    }
    func leave() {
        guard hovering,let shell=body else {return}
        hovering=false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}
        // Stop every orbit at the crossing. Only the empty shell may retract.
        stopOrbit()
        guard motion,isVisible else {clearBody();compact();return}
        CATransaction.setCompletionBlock { [weak self,weak shell] in
            guard let self,let shell,self.body===shell,!self.hovering else {return}
            self.clearBody()
            self.compact()
            self.update(NSEvent.mouseLocation)
        }
        resize(shell,opening:false)
    }
}

private enum Orbit {
    static func texture(_ name:String)->CGImage? {
        guard let url=Bundle.main.url(forResource:name,withExtension:"png") else {return nil}
        return NSImage(contentsOf:url)?.cgImage(forProposedRect:nil,context:nil,hints:nil)
    }
    // Equal angles crowd the narrow ends of an ellipse. For a busy orbit,
    // sample equal arc lengths once, then let Core Animation loop the path.
    private static let arc:[Double] = {
        var cumulative=[0.0]
        let step=2*Double.pi/512
        for i in 0..<512 {
            let t=step*(Double(i)+0.5)
            cumulative.append(cumulative[i]+hypot(116*sin(t),24.9*cos(t)))
        }
        let total=cumulative[512]
        return cumulative.map{$0/total}
    }()
    private static func angle(at fraction:Double)->Double {
        let u=fraction-floor(fraction)
        var a=0,b=512
        while b-a>1 {
            let m=(a+b)/2
            if arc[m]<u {a=m} else {b=m}
        }
        return (Double(a)+(u-arc[a])/(arc[b]-arc[a]))*(2*Double.pi/512)
    }
    private static func art(_ card:ServiceCard)->(CGImage?,NSColor) {
        switch card {
        case .native(.openAI):return (texture("openai-white"),.white)
        case .native(.claude):return (texture("claude"),.systemOrange)
        case .native(.gemini):return (texture("gemini"),.systemBlue)
        case .native(.antigravity):return (OrbitGlyph.antigravityCGImage(),rgb(0x9CA6FF))
        case .provider(let id):
            let img=texture(id.rawValue) ?? OrbitGlyph.providerImage(for:id,size:64)?.cgImage(forProposedRect:nil,context:nil,hints:nil)
            switch id {
            case .kimi,.grok,.cursor:return (img,.white)
            case .qwen,.glm:return (img,.systemPurple)
            case .minimax:return (img,.systemPink)
            case .hermes:return (img,rgb(0xFBBF24))
            case .openclaw:return (img,rgb(0xF87171))
            case .opencode:return (img,rgb(0x5EEAD4))
            case .copilot:return (img,rgb(0x38BDF8))
            default:return (img,.systemBlue)
            }
        }
    }
    // A circular trail rotates in a compressed plane. The logos sample that
    // same ellipse in screen space, so their orientation stays upright.
    static func populate(_ root:CALayer,cards:[ServiceCard],animate:Bool) {
        let centre=CGPoint(x:root.bounds.midX,y:41.8),tilt=0.048,period=9.6
        let field=CALayer()
        field.frame=CGRect(x:centre.x-152,y:0,width:304,height:79)
        field.contents=texture("Orbit")
        root.addSublayer(field)
        guard !cards.isEmpty else {return}
        let crowded=cards.count>6
        let plane=CALayer()
        plane.position=centre
        plane.transform=CATransform3DScale(CATransform3DMakeRotation(tilt,0,0,1),1,24.9/116,1)
        if !crowded {root.addSublayer(plane)}
        let wheel=CALayer()
        plane.addSublayer(wheel)
        let turn=2*Double.pi
        for (i,card) in cards.enumerated() {
            let phase=Double(i)/Double(cards.count)+0.69/period+0.21/turn
            let (img,tint)=art(card)
            if !crowded {
                let tail=CAShapeLayer()
                let trail=CGMutablePath()
                trail.addArc(center:.zero,radius:116,startAngle:-turn*phase,endAngle:0.45-turn*phase,clockwise:false)
                tail.path=trail
                tail.fillColor=nil
                tail.strokeColor=tint.withAlphaComponent(0.52).cgColor
                tail.lineWidth=1.6
                tail.contentsScale=2
                wheel.addSublayer(tail)
            }
            let icon=CALayer()
            icon.name=card.key
            icon.contents=img
            let side:CGFloat=crowded ? (cards.count>9 ? 19:21):card == .native(.gemini) ? 24:22.5
            icon.bounds=CGRect(x:0,y:0,width:side,height:side)
            icon.shadowColor=tint.cgColor;icon.shadowOpacity=0.44;icon.shadowRadius=5;icon.shadowOffset = .zero
            root.addSublayer(icon)
            var positions=[NSValue](),scales=[Double](),opacity=[Double]()
            for n in 0...(animate ? 96:0) {
                let fraction=phase+Double(n)/96
                let t=crowded ? angle(at:fraction):turn*fraction
                let z=sin(t),x=116*cos(t),y = -24.9*z
                let pt=CGPoint(x:centre.x+x*cos(tilt)-y*sin(tilt),y:centre.y+x*sin(tilt)+y*cos(tilt))
                positions.append(NSValue(point:pt))
                scales.append(0.87+0.13*z)
                opacity.append(0.93+0.07*z)
            }
            icon.position=positions[0].pointValue
            icon.setAffineTransform(CGAffineTransform(scaleX:scales[0],y:scales[0]))
            icon.opacity=Float(opacity[0])
            if animate {
                func loop(_ key:String,_ values:[Any]) {
                    let a=CAKeyframeAnimation(keyPath:key)
                    a.values=values
                    a.duration=period
                    a.repeatCount = .infinity
                    icon.add(a,forKey:key)
                }
                loop("position",positions)
                loop("transform.scale",scales)
                loop("opacity",opacity)
            }
        }
        if animate && !crowded {
            let spin=CABasicAnimation(keyPath:"transform.rotation.z")
            spin.fromValue=0;spin.toValue = -turn
            spin.duration=period;spin.repeatCount = .infinity
            wheel.add(spin,forKey:"spin")
        }
    }
}
