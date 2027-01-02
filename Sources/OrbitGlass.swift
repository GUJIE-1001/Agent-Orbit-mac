import AppKit

// Four-layer native macOS 26 Liquid Glass host:
// 1) Refraction: system NSGlassEffectView (.clear) batched inside NSGlassEffectContainerView.
// 2) G3 Continuous Curvature: continuous superellipse paths & concentric corner radii.
// 3) Directional Lighting: top-leading specular rim fading into shadowed back edge (no flat white borders).
// 4) Matte Frost: whisper-light translucent frost veil applied last for legibility.
final class OrbitGlass {
    private var container:NSView?
    private var panes=[NSView]()
    private var maskSignatures=[String]()
    var count:Int {panes.count}
    var detailPane:NSView? {panes.count>=3 ? panes[2]:nil}
    func remove() {
        panes.forEach{$0.removeFromSuperview()}
        panes.removeAll()
        maskSignatures.removeAll()
        container?.removeFromSuperview()
        container=nil
    }
    func syncMenuBounds(_ bounds:NSRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let container,container.frame != bounds {container.frame=bounds}
        if let pane=panes.first,pane.frame != bounds {pane.frame=bounds}
        CATransaction.commit()
    }

    // Apple-style G3 continuous rounded rect (smooth Euler-like curvature ramp matching
    // NSGlassEffectView's continuous cornerRadius with zero curvature break points).
    static func continuousPath(_ rect:NSRect,radius:CGFloat)->CGPath {
        let w=rect.width,h=rect.height
        guard w>0,h>0 else {return CGPath(rect:rect,transform:nil)}
        let r=min(max(0,radius),min(w,h)/2)
        if r<=0.5 {return CGPath(rect:rect,transform:nil)}
        // Full circle or capsule shortcut when radius reaches half-dimension.
        if r>=min(w,h)/2-0.5 {
            if abs(w-h)<1 {return CGPath(ellipseIn:rect,transform:nil)}
            return CGPath(roundedRect:rect,cornerWidth:r,cornerHeight:r,transform:nil)
        }
        let maxLead=min(w,h)/2
        let p=min(r*1.28,maxLead)
        let k=p/(r*1.28)
        let a=r*0.29289*k
        let c1=r*0.72*k
        let c2x=r*0.53*k, c2y=r*0.055*k
        let l=rect.minX, rr=rect.maxX, t=rect.minY, b=rect.maxY
        let path=CGMutablePath()
        // Top -> Top-right (45° apex at (rr - a, t + a))
        path.move(to:CGPoint(x:l+p,y:t))
        path.addLine(to:CGPoint(x:rr-p,y:t))
        path.addCurve(to:CGPoint(x:rr-a,y:t+a),
                      control1:CGPoint(x:rr-c1,y:t),
                      control2:CGPoint(x:rr-c2x,y:t+c2y))
        path.addCurve(to:CGPoint(x:rr,y:t+p),
                      control1:CGPoint(x:rr-c2y,y:t+c2x),
                      control2:CGPoint(x:rr,y:t+c1))
        // Right -> Bottom-right
        path.addLine(to:CGPoint(x:rr,y:b-p))
        path.addCurve(to:CGPoint(x:rr-a,y:b-a),
                      control1:CGPoint(x:rr,y:b-c1),
                      control2:CGPoint(x:rr-c2y,y:b-c2x))
        path.addCurve(to:CGPoint(x:rr-p,y:b),
                      control1:CGPoint(x:rr-c2x,y:b-c2y),
                      control2:CGPoint(x:rr-c1,y:b))
        // Bottom -> Bottom-left
        path.addLine(to:CGPoint(x:l+p,y:b))
        path.addCurve(to:CGPoint(x:l+a,y:b-a),
                      control1:CGPoint(x:l+c1,y:b),
                      control2:CGPoint(x:l+c2x,y:b-c2y))
        path.addCurve(to:CGPoint(x:l,y:b-p),
                      control1:CGPoint(x:l+c2y,y:b-c2x),
                      control2:CGPoint(x:l,y:b-c1))
        // Left -> Top-left
        path.addLine(to:CGPoint(x:l,y:t+p))
        path.addCurve(to:CGPoint(x:l+a,y:t+a),
                      control1:CGPoint(x:l,y:t+c1),
                      control2:CGPoint(x:l+c2y,y:t+c2x))
        path.addCurve(to:CGPoint(x:l+p,y:t),
                      control1:CGPoint(x:l+c2x,y:t+c2y),
                      control2:CGPoint(x:l+c1,y:t))
        path.closeSubpath()
        return path
    }

    static func concentricRadius(outer:CGFloat,inset:CGFloat)->CGFloat {
        max(10,outer-inset)
    }

    // Layer 3 (Directional Lighting) + Layer 4 (Silky Smooth Frost) painted over Layer 1 (NSGlassEffectView)
    // or refined solid architectural surfaces for Light / Dark / Warm themes (zero coarse pixel grain).
    static func paintSurface(_ cg:CGContext,path:CGPath,bounds:NSRect,frost:NSColor,
                             lightStrength:CGFloat=1.0,directional:Bool=true,darkOverride:Bool=false) {
        let theme:OrbitTheme = darkOverride ? .dark : OrbitTheme.current
        let solid=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency || !theme.isTranslucent
        cg.saveGState()
        cg.addPath(path);cg.clip()
        switch theme {
        case .glass:
            cg.setFillColor(frost.cgColor)
            cg.fill(bounds)
            if !solid && directional {
                gradient(cg,[rgb(0xFFFFFF,0.065*lightStrength),rgb(0xE0F0FF,0.018*lightStrength),.clear,rgb(0x000000,0.06*lightStrength)],
                         [0,0.22,0.58,1],CGPoint(x:bounds.minX,y:bounds.minY),CGPoint(x:bounds.maxX,y:bounds.maxY))
            }
        case .light:
            // Clean architectural cool-neutral SaaS canvas (Metricable / Wattbank / Vocalyn).
            gradient(cg,[rgb(0xF7F9FC),rgb(0xF4F6FA),rgb(0xEEF2F7)],
                     [0,0.52,1],CGPoint(x:bounds.minX,y:bounds.minY),CGPoint(x:bounds.maxX,y:bounds.maxY))
        case .dark:
            // Refined matte charcoal-graphite canvas (SUBLY / Zigma).
            gradient(cg,[rgb(0x141518),rgb(0x111214),rgb(0x0E0F11)],
                     [0,0.50,1],CGPoint(x:bounds.minX,y:bounds.minY),CGPoint(x:bounds.maxX,y:bounds.maxY))
        case .warm:
            // Signature Agri Farm warm organic ambient canvas: soft peach blush (top-left) -> warm ivory -> pale sage mint (top-right).
            cg.setFillColor(rgb(0xF6F5F0).cgColor)
            cg.fill(bounds)
            let span=max(bounds.width,bounds.height)
            if let peach=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                    colors:[rgb(0xF5E3D6,0.90).cgColor,rgb(0xF7EFE5,0.42).cgColor,NSColor.clear.cgColor] as CFArray,
                                    locations:[0,0.48,1]) {
                let c=CGPoint(x:bounds.minX+bounds.width*0.14,y:bounds.minY+bounds.height*0.06)
                cg.drawRadialGradient(peach,startCenter:c,startRadius:0,endCenter:c,endRadius:span*0.62,options:[])
            }
            if let sage=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                   colors:[rgb(0xDDF3DC,0.88).cgColor,rgb(0xECF7EA,0.36).cgColor,NSColor.clear.cgColor] as CFArray,
                                   locations:[0,0.48,1]) {
                let c=CGPoint(x:bounds.maxX-bounds.width*0.12,y:bounds.minY+bounds.height*0.04)
                cg.drawRadialGradient(sage,startCenter:c,startRadius:0,endCenter:c,endRadius:span*0.58,options:[])
            }
        }
        cg.restoreGState()

        if theme == .glass && solid {return}
        // Layer 3: Directional lighting rim — highlight on top-leading light-facing edge only;
        // shadow-facing back edge sinks gently into depth. Never a uniform white sticker border.
        cg.saveGState()
        cg.addPath(path)
        cg.setLineWidth(theme.isLight ? 1.0:1.2)
        cg.replacePathWithStrokedPath()
        cg.clip()
        switch theme {
        case .glass:
            if directional {
                gradient(cg,[
                    rgb(0xFFFFFF,0.40*lightStrength),
                    rgb(0xE8F4FF,0.14*lightStrength),
                    rgb(0xFFFFFF,0.03*lightStrength),
                    rgb(0x000000,0.06*lightStrength),
                    rgb(0x000000,0.11*lightStrength)
                ],[0,0.24,0.52,0.80,1],
                CGPoint(x:bounds.minX,y:bounds.minY),
                CGPoint(x:bounds.maxX,y:bounds.maxY))
            } else {
                gradient(cg,[rgb(0xFFFFFF,0.32*lightStrength),rgb(0xD6ECFF,0.08*lightStrength),.clear],
                         [0,0.32,1],CGPoint(x:bounds.minX,y:bounds.minY),CGPoint(x:bounds.minX,y:bounds.maxY))
            }
        case .dark:
            gradient(cg,[
                rgb(0xFFFFFF,0.16*lightStrength),
                rgb(0xFFFFFF,0.06*lightStrength),
                rgb(0xFFFFFF,0.03),
                rgb(0x000000,0.26)
            ],[0,0.26,0.56,1],
            CGPoint(x:bounds.minX,y:bounds.minY),
            CGPoint(x:bounds.maxX,y:bounds.maxY))
        case .light:
            gradient(cg,[
                rgb(0xFFFFFF,0.95),
                rgb(0x111827,0.08),
                rgb(0x111827,0.12)
            ],[0,0.42,1],
            CGPoint(x:bounds.minX,y:bounds.minY),
            CGPoint(x:bounds.maxX,y:bounds.maxY))
        case .warm:
            gradient(cg,[
                rgb(0xFFFFFF,0.94),
                rgb(0x1C1917,0.07),
                rgb(0x1C1917,0.11)
            ],[0,0.42,1],
            CGPoint(x:bounds.minX,y:bounds.minY),
            CGPoint(x:bounds.maxX,y:bounds.maxY))
        }
        cg.restoreGState()
    }

    func install(in view:IslandView) {
        let p=view.controller.presentation
        guard p.mode != .notch,OrbitTheme.current.isTranslucent,let parent=view.superview,!view.bounds.isEmpty,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {remove();return}
        var frames=[(NSRect,CGFloat,Bool,CGPath?)]() // (rect, radius, screenEdgeAttached, optional arbitrary curve mask)
        if view.edgeMini {
            let (rect,path)=view.edgeAttachedContour()
            if !p.expanded {
                frames=[(rect,26,false,path)]
            } else {
                let dock=p.dock
                frames=[(rect,26,false,path),(dock.button,18,false,nil)]
                if let selected=p.selection,let index=p.edgeCards.firstIndex(of:selected) {
                    let info=EdgeSummary(view.controller,card:selected,extras:true)
                    frames.append((dock.detail(at:index,height:info.cardHeight),20,false,nil))
                }
            }
        } else if view.orbMini {
            frames=view.orbGlassFrames()
        } else {
            frames=[(view.bounds,view.glassRadius,false,nil)]
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {CATransaction.commit()}

        let unmaskedCount=frames.filter{$0.3 == nil}.count
        let useContainer:Bool
        if #available(macOS 26,*) {useContainer=unmaskedCount>1} else {useContainer=false}
        let glassHost:NSView
        if useContainer {
            if #available(macOS 26,*) {
                let box=(container as? NSGlassEffectContainerView) ?? {
                    let c=NSGlassEffectContainerView()
                    c.spacing=view.orbMini ? 14:18
                    c.contentView=NSView()
                    c.setAccessibilityElement(false)
                    return c
                }()
                if box.superview !== parent {parent.addSubview(box,positioned:.below,relativeTo:view)}
                if box.frame != parent.bounds {box.frame=parent.bounds}
                if let content=box.contentView,content.frame != box.bounds {content.frame=box.bounds}
                container=box
                glassHost=box.contentView ?? box
            } else {glassHost=parent}
        } else {
            if let old=container {
                panes.forEach{$0.removeFromSuperview()}
                panes.removeAll()
                maskSignatures.removeAll()
                old.removeFromSuperview()
                container=nil
            }
            glassHost=parent
        }

        while panes.count>frames.count {
            panes.removeLast().removeFromSuperview()
            if maskSignatures.count>panes.count {maskSignatures.removeLast()}
        }
        while maskSignatures.count<frames.count {maskSignatures.append("")}

        for (i,spec) in frames.enumerated() {
            var (rect,radius,attached,maskPath)=spec
            if attached {
                let pad=radius
                if p.left {rect.origin.x-=pad;rect.size.width+=pad}
                else {rect.size.width+=pad}
            }
            // Non-rectangular curved paths (Floating Orb C-arc, Edge Dock concave S-curves) use
            // NSVisualEffectView + exact maskImage because macOS 26 NSGlassEffectView ignores layer.mask.
            let needsMaskedEffect = maskPath != nil
            let targetHost:NSView = needsMaskedEffect ? parent : glassHost
            let frame=view.convert(rect,to:targetHost)

            let wrongKind:Bool
            if i<panes.count {
                if #available(macOS 26,*) {
                    wrongKind = needsMaskedEffect ? !(panes[i] is NSVisualEffectView) : !(panes[i] is NSGlassEffectView)
                } else {wrongKind=false}
            } else {wrongKind=false}

            if i>=panes.count || wrongKind {
                let pane:NSView
                if !needsMaskedEffect, #available(macOS 26,*) {
                    let glass=NSGlassEffectView()
                    glass.style = .clear
                    glass.tintColor=rgb(0x07101C,0.14)
                    glass.contentView=NSView()
                    pane=glass
                } else {
                    let effect=NSVisualEffectView()
                    effect.blendingMode = .behindWindow
                    effect.material = .hudWindow
                    effect.state = .active
                    effect.alphaValue=needsMaskedEffect ? 0.78:0.72
                    pane=effect
                }
                pane.appearance=NSAppearance(named:.darkAqua)
                pane.setAccessibilityElement(false)
                if wrongKind {
                    panes[i].removeFromSuperview()
                    panes[i]=pane
                    maskSignatures[i]=""
                } else {
                    panes.append(pane)
                }
            }
            let pane=panes[i]
            if pane.superview !== targetHost {
                pane.removeFromSuperview()
                if targetHost === parent {parent.addSubview(pane,positioned:.below,relativeTo:view)}
                else {targetHost.addSubview(pane)}
            }
            if pane.frame != frame {pane.frame=frame}
            if let maskPath,let effect=pane as? NSVisualEffectView {
                let box=maskPath.boundingBoxOfPath
                let sig="\(Int(rect.minX)):\(Int(rect.minY)):\(Int(rect.width))x\(Int(rect.height)):\(Int(box.minX)):\(Int(box.minY)):\(Int(box.width))x\(Int(box.height))"
                if maskSignatures[i] != sig || effect.maskImage==nil {
                    let sz=NSSize(width:max(1,rect.width),height:max(1,rect.height))
                    let img=NSImage(size:sz,flipped:true) { _ in
                        guard let cg=NSGraphicsContext.current?.cgContext else {return false}
                        cg.translateBy(x:-rect.minX,y:-rect.minY)
                        cg.addPath(maskPath)
                        cg.setFillColor(NSColor.white.cgColor)
                        cg.fillPath()
                        return true
                    }
                    effect.maskImage=img
                    maskSignatures[i]=sig
                }
            } else {
                maskSignatures[i]=""
                if #available(macOS 26,*),let glass=pane as? NSGlassEffectView {
                    if glass.cornerRadius != radius {glass.cornerRadius=radius}
                } else if let effect=pane as? NSVisualEffectView,effect.frame.size != frame.size || effect.maskImage==nil {
                    let side=radius*2+2
                    let mask=NSImage(size:NSSize(width:side,height:side),flipped:false){ r in
                        NSColor.white.setFill()
                        NSBezierPath(roundedRect:r,xRadius:radius,yRadius:radius).fill()
                        return true
                    }
                    mask.capInsets=NSEdgeInsets(top:radius,left:radius,bottom:radius,right:radius)
                    mask.resizingMode = .stretch
                    effect.maskImage=mask
                }
            }
        }
    }
}

extension IslandView {
    var glassRadius:CGFloat {
        if edgeMini {return 26}
        if orbMini {return 29}
        if controller.presentation.mode == .window {return 26}
        return page == .banner ? 20:26
    }
    var glassInk:NSColor {
        switch OrbitTheme.current {
        case .light:return rgb(0xF4F6FA)
        case .dark:return rgb(0x111214)
        case .warm:return rgb(0xF6F5F0)
        case .glass:
            if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {return rgb(0x17202A)}
            if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {return rgb(0x050D19,0.86)}
            if #available(macOS 26,*) {return rgb(0x050C17,0.17)}
            return rgb(0x050D19,0.52)
        }
    }
}
