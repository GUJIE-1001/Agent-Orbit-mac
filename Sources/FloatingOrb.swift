import AppKit

// Floating Orb: freely draggable sci-fi cosmic companion inspired by modular orbital rings.
// Layer 1 (Center): 58pt Liquid Glass Gargantua Black Hole sphere with dynamic star-twinkle,
//                   photon corona shimmer, and perimeter quota energy ring.
// Layer 2 (Left Arc): Dynamic open C-shaped curved Liquid Glass capsule pill that scales smoothly
//                     from a single orb (1 item) to a sweeping C-arc (2–7 items: open agents + Settings),
//                     NEVER closing into a flat donut.
// Layer 3 (Right Flank): Independent vertical Liquid Glass telemetry capsule hugging the right
//                        opening of the C-arc, showing live tok/s / tok/min and Mac Memory.
// Companion Dashboard: Clicking the core opens a dedicated Sci-Fi Orbit Command Deck beside
//                      the persistent Floating Orb (which remains anchored on screen).
extension IslandView {
    var orbMini:Bool {page == .mini && controller.presentation.mode == .orb}

    private static let orbTrackR:CGFloat=56
    private static let orbArcHalfW:CGFloat=17

    // Angles in flipped coordinates (+Y down: 0° = right, 90° = bottom, 180° = left, 270° = top).
    // Open C-arc sweeps symmetrically around 180° (left flank), keeping the right side wide open
    // for the independent vertical telemetry capsule.
    func orbArcAngles(totalItems:Int)->[CGFloat] {
        let count=max(1,min(7,totalItems))
        if count==1 {return [.pi]}
        let stepDeg:CGFloat = count <= 5 ? 38 : count == 6 ? 37 : 36
        let totalDeg=stepDeg*CGFloat(count-1)
        let topDeg=180+totalDeg/2 // top-leading start (e.g., 256° for 5 items)
        return (0..<count).map { i in
            (topDeg-stepDeg*CGFloat(i))*CGFloat.pi/180
        }
    }

    // Sculpted open C-shaped curved capsule with true circular half-round end caps.
    // For 1 item, cleanly degenerates into a compact 34pt circular glass orb.
    func orbArcCapsulePath(core:NSPoint,angles:[CGFloat])->CGPath {
        let trackR=Self.orbTrackR
        let halfW=Self.orbArcHalfW
        guard let first=angles.first,let last=angles.last,angles.count>1 else {
            let a=angles.first ?? .pi
            let cx=core.x+cos(a)*trackR,cy=core.y+sin(a)*trackR
            return CGPath(ellipseIn:CGRect(x:cx-halfW,y:cy-halfW,width:halfW*2,height:halfW*2),transform:nil)
        }
        // In flipped coords, first >= last (e.g. 256° down to 104°).
        let aMin=min(first,last),aMax=max(first,last)
        let rOut=trackR+halfW,rIn=trackR-halfW
        let path=CGMutablePath()
        // Outer arc from aMin (bottom-left) counter-clockwise through 180° (left) to aMax (top-left)
        path.addArc(center:core,radius:rOut,startAngle:aMin,endAngle:aMax,clockwise:false)
        // Top-left semicircular round cap
        let topCenter=CGPoint(x:core.x+cos(aMax)*trackR,y:core.y+sin(aMax)*trackR)
        path.addArc(center:topCenter,radius:halfW,startAngle:aMax,endAngle:aMax + .pi,clockwise:false)
        // Inner arc back from aMax to aMin
        path.addArc(center:core,radius:rIn,startAngle:aMax,endAngle:aMin,clockwise:true)
        // Bottom-left semicircular round cap
        let botCenter=CGPoint(x:core.x+cos(aMin)*trackR,y:core.y+sin(aMin)*trackR)
        path.addArc(center:botCenter,radius:halfW,startAngle:aMin + .pi,endAngle:aMin,clockwise:false)
        path.closeSubpath()
        return path
    }

    func orbTelemetryRect(core:NSPoint)->NSRect {
        r(core.x+42,core.y-42,44,84)
    }

    func orbGlassFrames()->[(NSRect,CGFloat,Bool,CGPath?)] {
        let p=controller.presentation
        let core=p.orbCoreCenter(in:bounds.size)
        let coreRect=r(core.x-29,core.y-29,58,58)
        guard p.orbRingVisible else {return [(coreRect,29,false,nil)]}
        let cards=Array(p.edgeCards.prefix(6))
        let angles=orbArcAngles(totalItems:cards.count+1)
        let arcPath=orbArcCapsulePath(core:core,angles:angles)
        let arcBounds=arcPath.boundingBoxOfPath.insetBy(dx:-1,dy:-1).integral
        let hudRect=orbTelemetryRect(core:core)
        var result:[(NSRect,CGFloat,Bool,CGPath?)]=[
            (arcBounds,Self.orbArcHalfW,false,arcPath),
            (coreRect,29,false,nil),
            (hudRect,22,false,nil)
        ]
        if let selected=p.orbSelection {
            let info=EdgeSummary(controller,card:selected,extras:true)
            let box=orbDetailBox(core:core,height:orbDetailHeight(info))
            result.append((box,20,false,nil))
        }
        return result
    }

    func orbDetailHeight(_ info:EdgeSummary)->CGFloat {
        (info.limits.isEmpty ? 0:58)+128
    }

    func orbDetailBox(core:NSPoint,height:CGFloat)->NSRect {
        let p=controller.presentation
        let hCard=min(bounds.height-8,height)
        let y=max(4,min(bounds.height-hCard-4,core.y-hCard/2)).rounded()
        let x:CGFloat=p.orbDetailLeft ? 4:(core.x+96)
        return r(x,y,284,hCard)
    }

    func orbContains(_ point:NSPoint)->Bool {
        guard orbMini else {return false}
        let p=controller.presentation
        let core=p.orbCoreCenter(in:bounds.size)
        let dist=hypot(point.x-core.x,point.y-core.y)
        if !p.orbRingVisible {return dist<=36}
        if dist<=38 {return true}
        let cards=Array(p.edgeCards.prefix(6))
        let angles=orbArcAngles(totalItems:cards.count+1)
        if orbArcCapsulePath(core:core,angles:angles).contains(point) {return true}
        if orbTelemetryRect(core:core).insetBy(dx:-6,dy:-6).contains(point) {return true}
        if dist<=78 && point.x<=core.x+16 {return true}
        if p.orbSelection != nil && (orbDetailRect.contains(point) || orbBridgeRect.contains(point)) {return true}
        return false
    }

    func drawOrb() {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let p=controller.presentation
        let core=p.orbCoreCenter(in:bounds.size)
        let cards=Array(p.edgeCards.prefix(6))
        let active=p.orbActiveCard
        let activeLimit=active.flatMap{p.fiveHour($0) ?? p.weekly($0) ?? p.otherLimit($0)}
        let activeInk=activeLimit.map{$0.left==0 ? danger:$0.left<=10 ? gold:accent(active)} ?? accent(active)
        orbNodes.removeAll(keepingCapacity:true)
        orbDetailSpec=nil

        if p.orbRingVisible {
            // Layer 2: Dynamic open C-shaped curved Liquid Glass capsule (1..7 items, never a closed donut)
            let angles=orbArcAngles(totalItems:cards.count+1)
            let arcPath=orbArcCapsulePath(core:core,angles:angles)
            let arcBox=arcPath.boundingBoxOfPath
            OrbitGlass.paintSurface(cg,path:arcPath,bounds:arcBox,frost:glassInk,lightStrength:1.05,directional:true)

            // Subtle dashed orbital micro-rail inside multi-node C-arc
            if angles.count>1 && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                cg.saveGState()
                cg.setStrokeColor((isLightTheme ? rgb(0x0F172A,0.10):rgb(0xFFFFFF,0.09)).cgColor)
                cg.setLineWidth(0.75)
                cg.setLineDash(phase:0,lengths:[2.5,4.0])
                cg.addArc(center:core,radius:Self.orbTrackR,
                          startAngle:min(angles.first!,angles.last!),
                          endAngle:max(angles.first!,angles.last!),clockwise:false)
                cg.strokePath()
                cg.restoreGState()
            }

            // Agent nodes along the open C-arc (newest/most active at top-leading end)
            for (i,card) in cards.enumerated() {
                let angle=angles[i]
                let nx=core.x+cos(angle)*Self.orbTrackR
                let ny=core.y+sin(angle)*Self.orbTrackR
                let nodeRect=r(nx-13.5,ny-13.5,27,27)
                let isSelected=(p.orbSelection==card) || (companionRail && inspected==card && controller.page == .desk) ||
                    (p.orbSelection==nil && !companionRail && active==card && p.orbActive)
                let ink=accent(card)
                if isSelected {
                    // Refined multi-layer luminous ambient halo clipped cleanly inside the C-arc
                    // (no connecting line tail to the core, no cheap flat sticker ring).
                    cg.saveGState()
                    cg.addPath(arcPath);cg.clip()
                    if let bloom=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                            colors:[ink.withAlphaComponent(isLightTheme ? 0.40:0.56).cgColor,
                                                    ink.withAlphaComponent(isLightTheme ? 0.14:0.20).cgColor,
                                                    NSColor.clear.cgColor] as CFArray,
                                            locations:[0,0.48,1]) {
                        cg.drawRadialGradient(bloom,startCenter:CGPoint(x:nx,y:ny),startRadius:2,
                                              endCenter:CGPoint(x:nx,y:ny),endRadius:22,options:[])
                    }
                    cg.restoreGState()
                    let glowDisc=nodeRect.insetBy(dx:-1.5,dy:-1.5)
                    let discPath=CGPath(ellipseIn:glowDisc,transform:nil)
                    cg.saveGState()
                    cg.addPath(discPath);cg.clip()
                    if let sheen=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                            colors:[(isLightTheme ? NSColor.white:ink.blended(withFraction:0.45,of:.white) ?? ink).withAlphaComponent(isLightTheme ? 0.92:0.34).cgColor,
                                                    ink.withAlphaComponent(isLightTheme ? 0.16:0.18).cgColor] as CFArray,
                                            locations:[0,1]) {
                        cg.drawLinearGradient(sheen,start:CGPoint(x:glowDisc.minX,y:glowDisc.minY),
                                              end:CGPoint(x:glowDisc.maxX,y:glowDisc.maxY),options:[])
                    }
                    cg.restoreGState()
                    cg.saveGState()
                    cg.addPath(discPath);cg.setLineWidth(1.15);cg.replacePathWithStrokedPath();cg.clip()
                    gradient(cg,[(isLightTheme ? ink:NSColor.white).withAlphaComponent(0.90),
                                 ink.withAlphaComponent(0.75),
                                 ink.withAlphaComponent(0.18)],
                             [0,0.42,1],CGPoint(x:glowDisc.minX,y:glowDisc.minY),CGPoint(x:glowDisc.maxX,y:glowDisc.maxY))
                    cg.restoreGState()
                } else {
                    fill(nodeRect,isLightTheme ? rgb(0x0F172A,0.06):rgb(0x040A14,0.34),13.5)
                }
                edgeIcon(card,in:r(nx-9,ny-9,18,18))
                orbNodes.append((nodeRect.insetBy(dx:-4,dy:-4),card))
                tap(nodeRect.insetBy(dx:-3,dy:-3)){[unowned self] in
                    if companionRail && controller.page == .desk {
                        deskChoice=card;controller.redraw()
                    } else {
                        controller.openClient(card)
                    }
                }
            }

            // Dedicated Settings node docked cleanly at the tail end of the curved capsule
            if let settingsAngle=angles.last {
                let sx=core.x+cos(settingsAngle)*Self.orbTrackR
                let sy=core.y+sin(settingsAngle)*Self.orbTrackR
                let gearBox=r(sx-12.5,sy-12.5,25,25)
                let gearActive=companionRail && controller.page == .preferences
                fill(gearBox,gearActive ? mint.withAlphaComponent(0.22):(isLightTheme ? rgb(0x0F172A,0.07):rgb(0x040A14,0.36)),12.5)
                symbol("gearshape",gearBox,gearActive ? mint:sub,11.5,.semibold)
                tap(gearBox.insetBy(dx:-4,dy:-4)){[unowned self] in
                    if companionRail && controller.page == .preferences {controller.show(.desk)}
                    else {controller.show(.preferences)}
                }
            }

            // Layer 3: Independent Right Vertical Liquid Glass Telemetry Capsule (Rate + Memory)
            let hud=orbTelemetryRect(core:core)
            let hudPath=OrbitGlass.continuousPath(hud,radius:22)
            OrbitGlass.paintSurface(cg,path:hudPath,bounds:hud,frost:glassInk,lightStrength:0.98,directional:true)
            orbRateBox=hud
            tap(r(hud.minX,hud.minY,hud.width,hud.height*0.50)){[unowned self] in
                controller.show(controller.page.expanded ? .mini:.desk)
            }
            tap(r(hud.minX,hud.midY,hud.width,hud.height*0.50)){[unowned self] in
                controller.toggleMemory()
            }

            if let selected=p.orbSelection {
                orbDetailSpec=(selected,core)
            }
        }

        // Layer 1a: Center Core Energy Quota Arc (r=32.5pt around the 58pt Black Hole core)
        if p.orbRingVisible || p.orbActive || !cards.isEmpty {
            let energyR:CGFloat=32.5
            cg.saveGState()
            cg.setLineWidth(2.8);cg.setLineCap(.round)
            cg.setStrokeColor(ringTrack.cgColor)
            cg.strokeEllipse(in:r(core.x-energyR,core.y-energyR,energyR*2,energyR*2))
            // Sci-fi micro degree ticks
            cg.setStrokeColor((isLightTheme ? rgb(0x0F172A,0.16):rgb(0xFFFFFF,0.14)).cgColor)
            cg.setLineWidth(0.75)
            for tick in 0..<12 {
                let a=CGFloat(tick)*CGFloat.pi/6
                cg.move(to:CGPoint(x:core.x+cos(a)*(energyR-3.1),y:core.y+sin(a)*(energyR-3.1)))
                cg.addLine(to:CGPoint(x:core.x+cos(a)*(energyR-1.3),y:core.y+sin(a)*(energyR-1.3)))
            }
            cg.strokePath()
            if let limit=activeLimit {
                let ratio=limit.left==0 ? 1:max(0.02,min(1,limit.left/100))
                let endAngle = -CGFloat.pi/2+CGFloat(ratio)*2*CGFloat.pi
                cg.setStrokeColor(activeInk.cgColor)
                cg.setLineWidth(3.1)
                cg.addArc(center:core,radius:energyR,startAngle:-CGFloat.pi/2,endAngle:endAngle,clockwise:false)
                cg.strokePath()
                let tipX=core.x+cos(endAngle)*energyR,tipY=core.y+sin(endAngle)*energyR
                cg.setFillColor((isLightTheme ? activeInk:NSColor.white).cgColor)
                cg.fillEllipse(in:r(tipX-2.0,tipY-2.0,4.0,4.0))
            } else if p.orbWorking {
                cg.setStrokeColor(mint.withAlphaComponent(0.78).cgColor)
                cg.setLineWidth(2.6)
                cg.addArc(center:core,radius:energyR,startAngle:-CGFloat.pi/2,endAngle:CGFloat.pi*0.4,clockwise:false)
                cg.strokePath()
            }
            cg.restoreGState()
        }

        // Layer 1b: Spherical Liquid Glass Lens rim around 58pt core (black hole texture lives in orbCoreLayer)
        let coreBox=r(core.x-29,core.y-29,58,58)
        let corePath=CGPath(ellipseIn:coreBox,transform:nil)
        OrbitGlass.paintSurface(cg,path:corePath,bounds:coreBox,frost:rgb(0x030710,0.46),lightStrength:1.15,directional:true,darkOverride:true)
        orbCoreBox=coreBox
        tap(coreBox){[unowned self] in controller.show(controller.page.expanded ? .mini:.desk)}
    }

    // Paint Layer 3: Independent Right Vertical Telemetry Capsule (Rate / Quota top + Mac Memory bottom)
    func paintOrbHud(_ box:NSRect) {
        let p=controller.presentation
        // Top telemetry pod
        if let speed=controller.liveText() {
            let parts=speed.split(separator:" ",maxSplits:1)
            let num=parts.first.map(String.init) ?? speed
            let unit=parts.count>1 ? String(parts[1]).replacingOccurrences(of:"tok/min",with:"tok/m") : "tok/s"
            fill(r(box.midX-2,box.minY+7,4,4),mint,2)
            rateLabel(num,r(box.minX+3,box.minY+12,box.width-6,15),11,.center)
            label(unit,r(box.minX+3,box.minY+26,box.width-6,11),8.2,.medium,muted,.center,true)
        } else if let active=p.orbActiveCard,let limit=p.fiveHour(active) ?? p.weekly(active) ?? p.otherLimit(active) {
            let ink=limit.left==0 ? danger:limit.left<=10 ? gold:accent(active)
            let tag=p.fiveHour(active) != nil ? "5h":p.weekly(active) != nil ? "7d":"QUOTA"
            fill(r(box.midX-2,box.minY+7,4,4),ink,2)
            label(Self.edgePercent(limit.left),r(box.minX+2,box.minY+12,box.width-4,15),11,.semibold,ink,.center,true)
            label(tag,r(box.minX+2,box.minY+26,box.width-4,11),8.5,.medium,muted,.center,true)
        } else {
            symbol("sparkles",r(box.midX-7,box.minY+9,14,14),mint.withAlphaComponent(0.85),10.5)
            label(tr("待机","IDLE"),r(box.minX+2,box.minY+24,box.width-4,13),8.8,.medium,muted,.center)
        }
        // Center hairline divider
        fill(r(box.minX+9,box.midY,box.width-18,0.6),rule)
        // Bottom Mac Memory pod
        if let m=controller.memory {
            let tint=m.pressure==4 ? rgb(0xFF908C):m.pressure==2 ? gold:mint
            symbol("memorychip",r(box.midX-8,box.midY+6,16,13),tint,10)
            let shortMem=m.value.split(separator:"/").first.map{String($0).trimmingCharacters(in:.whitespaces)+"G"} ?? m.value
            label(shortMem,r(box.minX+2,box.midY+20,box.width-4,15),10,.semibold,sub,.center,true)
        } else {
            symbol("memorychip",r(box.midX-8,box.midY+12,16,16),muted,10.5)
        }
    }

    // Core Black Hole with GPU-composited starfield twinkle & rotating photon corona shimmer (0% CPU).
    func syncOrbCore() {
        guard orbMini,let box=orbCoreBox,let parent=layer else {
            if let old=orbCoreLayer {
                old.removeAllAnimations()
                old.sublayers?.forEach{$0.removeAllAnimations();$0.contents=nil}
                old.removeFromSuperlayer()
                orbCoreLayer=nil
            }
            return
        }
        let frame=convertToLayer(box)
        if let existing=orbCoreLayer,existing.superlayer === parent {
            if existing.frame != frame {existing.frame=frame}
            return
        }
        let root=CALayer()
        root.frame=frame
        root.cornerRadius=box.width/2
        root.masksToBounds=true
        root.contentsScale=parent.contentsScale
        let local=CGRect(origin:.zero,size:box.size)

        // Base Gargantua Black Hole texture
        let disk=CALayer()
        disk.frame=local
        disk.contentsScale=parent.contentsScale
        disk.contents=image(in:local) {
            guard let cg=NSGraphicsContext.current?.cgContext else {return}
            let cx=local.midX,cy=local.midY
            if let bg=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                 colors:[rgb(0x060E1D,0.92).cgColor,rgb(0x010308,0.96).cgColor] as CFArray,
                                 locations:[0,1]) {
                cg.drawRadialGradient(bg,startCenter:CGPoint(x:cx-6,y:cy-8),startRadius:2,
                                      endCenter:CGPoint(x:cx,y:cy),endRadius:29,options:[.drawsAfterEndLocation])
            }
            // Tilted Gargantua accretion disk + photon ring
            cg.saveGState()
            cg.translateBy(x:cx,y:cy)
            cg.rotate(by:-0.26)
            if let corona=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                     colors:[rgb(0x64B8FF,0.44).cgColor,rgb(0xC2DAFF,0.18).cgColor,NSColor.clear.cgColor] as CFArray,
                                     locations:[0,0.52,1]) {
                cg.drawRadialGradient(corona,startCenter:.zero,startRadius:8,endCenter:.zero,endRadius:24,options:[])
            }
            let flare=CGPath(ellipseIn:CGRect(x:-25,y:-2.5,width:50,height:5.0),transform:nil)
            cg.saveGState()
            cg.addPath(flare);cg.clip()
            gradient(cg,[.clear,rgb(0x5BB2FF,0.72),rgb(0xEFF8FF,0.98),rgb(0xF3CDE0,0.70),.clear],
                     [0,0.24,0.5,0.76,1],CGPoint(x:-25,y:0),CGPoint(x:25,y:0))
            cg.restoreGState()
            let ring=CGPath(ellipseIn:CGRect(x:-10.2,y:-10.2,width:20.4,height:20.4),transform:nil)
            cg.saveGState()
            cg.addPath(ring);cg.setLineWidth(2.1);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[rgb(0x5AB0FF,0.98),rgb(0xFFFFFF,0.98),rgb(0xF2CFE2,0.94)],
                     [0,0.48,1],CGPoint(x:-11,y:0),CGPoint(x:11,y:0))
            cg.restoreGState()
            cg.setFillColor(NSColor.black.cgColor)
            cg.fillEllipse(in:CGRect(x:-8.8,y:-8.8,width:17.6,height:17.6))
            cg.restoreGState()
            // Top-left spherical optical glass highlight
            if let glint=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                    colors:[rgb(0xFFFFFF,0.34).cgColor,rgb(0xE0F2FF,0.06).cgColor,NSColor.clear.cgColor] as CFArray,
                                    locations:[0,0.45,1]) {
                cg.drawRadialGradient(glint,startCenter:CGPoint(x:cx-10,y:cy-12),startRadius:1,
                                      endCenter:CGPoint(x:cx-6,y:cy-8),endRadius:18,options:[])
            }
        }
        root.addSublayer(disk)

        // Two out-of-phase twinkling star & photon-sparkle sublayers
        func starLayer(seed initSeed:UInt32,count:Int,sparkle:Bool)->CALayer {
            let layer=CALayer()
            layer.frame=local
            layer.contentsScale=parent.contentsScale
            layer.contents=image(in:local) {
                guard let cg=NSGraphicsContext.current?.cgContext else {return}
                let cx=local.midX,cy=local.midY
                var seed=initSeed
                func unit()->CGFloat {seed=seed &* 1664525 &+ 1013904223;return CGFloat(seed)/4294967296}
                for _ in 0..<count {
                    let sx=unit()*44+7,sy=unit()*44+7
                    let d=hypot(sx-cx,sy-cy)
                    guard d>12.5 && d<26 else {continue}
                    let sr=0.45+unit()*0.75
                    cg.setFillColor(rgb(sparkle ? 0xFFF4E0:0xD4F0FF,0.65+unit()*0.35).cgColor)
                    cg.fillEllipse(in:r(sx-sr,sy-sr,sr*2,sr*2))
                    if sparkle && sr>0.85 {
                        cg.setStrokeColor(rgb(0xFFFFFF,0.55).cgColor)
                        cg.setLineWidth(0.55)
                        cg.move(to:CGPoint(x:sx-2.6,y:sy));cg.addLine(to:CGPoint(x:sx+2.6,y:sy))
                        cg.move(to:CGPoint(x:sx,y:sy-2.6));cg.addLine(to:CGPoint(x:sx,y:sy+2.6))
                        cg.strokePath()
                    }
                }
                if sparkle {
                    // Subtle opposing photon-ring glint nodes on accretion plane
                    cg.setFillColor(rgb(0x9CE8FF,0.82).cgColor)
                    cg.fillEllipse(in:r(cx-12.5,cy+1.2,2.6,2.6))
                    cg.setFillColor(rgb(0xFFE0F0,0.78).cgColor)
                    cg.fillEllipse(in:r(cx+10.0,cy-3.8,2.4,2.4))
                }
            }
            return layer
        }
        let twinkleA=starLayer(seed:41,count:10,sparkle:false)
        let twinkleB=starLayer(seed:97,count:8,sparkle:true)
        root.addSublayer(twinkleA)
        root.addSublayer(twinkleB)

        // Rotating cosmic corona shimmer crescent around event horizon
        let shimmer=CALayer()
        shimmer.frame=local
        shimmer.contentsScale=parent.contentsScale
        shimmer.opacity=0.62
        shimmer.contents=image(in:local) {
            guard let cg=NSGraphicsContext.current?.cgContext else {return}
            let cx=local.midX,cy=local.midY
            cg.setLineCap(.round);cg.setLineWidth(1.5)
            cg.setStrokeColor(rgb(0x88E8FF,0.78).cgColor)
            cg.addArc(center:CGPoint(x:cx,y:cy),radius:11.6,startAngle:-0.7,endAngle:0.65,clockwise:false)
            cg.strokePath()
            cg.setStrokeColor(rgb(0xE8C4FF,0.52).cgColor)
            cg.setLineWidth(1.1)
            cg.addArc(center:CGPoint(x:cx,y:cy),radius:13.2,startAngle:2.3,endAngle:3.3,clockwise:false)
            cg.strokePath()
        }
        root.addSublayer(shimmer)

        #if !VERIFY
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let breathe=CABasicAnimation(keyPath:"transform.scale")
            breathe.fromValue=0.965;breathe.toValue=1.035
            breathe.duration=2.8;breathe.autoreverses=true;breathe.repeatCount = .infinity
            breathe.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            disk.add(breathe,forKey:"orbBreathe")

            let pulseA=CABasicAnimation(keyPath:"opacity")
            pulseA.fromValue=0.22;pulseA.toValue=1.0
            pulseA.duration=2.1;pulseA.autoreverses=true;pulseA.repeatCount = .infinity
            pulseA.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            twinkleA.add(pulseA,forKey:"twinkleA")

            let pulseB=CABasicAnimation(keyPath:"opacity")
            pulseB.fromValue=1.0;pulseB.toValue=0.16
            pulseB.duration=3.1;pulseB.autoreverses=true;pulseB.repeatCount = .infinity
            pulseB.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            twinkleB.add(pulseB,forKey:"twinkleB")

            let spin=CABasicAnimation(keyPath:"transform.rotation.z")
            spin.fromValue=0;spin.toValue=2*Double.pi
            spin.duration=5.8;spin.repeatCount = .infinity
            shimmer.add(spin,forKey:"coronaSpin")

            let glow=CABasicAnimation(keyPath:"opacity")
            glow.fromValue=0.32;glow.toValue=0.82
            glow.duration=2.4;glow.autoreverses=true;glow.repeatCount = .infinity
            glow.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            shimmer.add(glow,forKey:"coronaGlow")
        }
        #endif
        root.zPosition=1
        parent.addSublayer(root)
        orbCoreLayer=root
    }

    func syncOrbDetail() {
        guard orbMini,let (item,core)=orbDetailSpec,let parent=layer else {
            orbDetailLayer?.removeAllAnimations()
            orbDetailLayer?.contents=nil
            orbDetailLayer?.removeFromSuperlayer()
            orbDetailLayer=nil
            orbDetailKey=nil
            orbDetailRect = .zero
            orbBridgeRect = .zero
            return
        }
        let data=EdgeSummary(controller,card:item,extras:true)
        let box=orbDetailBox(core:core,height:orbDetailHeight(data))
        orbDetailRect=box
        let leftSide=controller.presentation.orbDetailLeft
        orbBridgeRect=leftSide
            ? r(box.maxX-4,min(box.minY,core.y-76),core.x-box.maxX+8,max(box.height,152))
            : r(core.x-4,min(box.minY,core.y-76),box.minX-core.x+8,max(box.height,152))
        let itemLayer=orbDetailLayer ?? CALayer()
        let changed=orbDetailKey != item.key || itemLayer.superlayer !== parent
        itemLayer.contentsScale=parent.contentsScale
        itemLayer.frame=convertToLayer(box.integral)
        itemLayer.contents=image(in:box.integral) {
            self.paintOrbDetail(item,data:data,box:box)
        }
        itemLayer.zPosition=4
        if itemLayer.superlayer !== parent {parent.addSublayer(itemLayer)}
        orbDetailLayer=itemLayer
        orbDetailKey=item.key
        #if !VERIFY
        if changed && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=0;fade.toValue=1;fade.duration=0.14
            fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
            itemLayer.add(fade,forKey:"orbDetailFade")
        }
        #endif
    }

    private func paintOrbDetail(_ item:ServiceCard,data:EdgeSummary,box:NSRect) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let path=OrbitGlass.continuousPath(box.insetBy(dx:0.5,dy:0.5),radius:20)
        OrbitGlass.paintSurface(cg,path:path,bounds:box,frost:glassInk,lightStrength:1.0,directional:true)
        let ink=accent(item)
        let x=box.minX+15,b=box.width-30
        var y=box.minY+13
        edgeIcon(item,in:r(x,y,20,20))
        label(item.name,r(x+27,y-1,b-128,22),14.5,.semibold)
        tap(r(x-3,y-3,130,26)){[unowned self] in controller.openClient(item)}
        if let plan=controller.balance(item) ?? data.plan {label(plan,r(x+b-102,y,78,20),11,.semibold,ink,.right)}
        let close=r(x+b-20,y,20,20)
        symbol("xmark",close,muted,10,.semibold)
        tap(close.insetBy(dx:-4,dy:-4)){[unowned self] in controller.presentation.selectOrb(nil)}
        let subtitle=controller.contextText(item) ?? data.updated.map{tr("更新于 ","Updated ")+edgeAge($0)} ?? tr("本机记录","Local activity")
        label(subtitle,r(x,y+23,b-86,15),10.5,.medium,muted)
        if let speed=controller.liveText(item) {
            rateLabel(speed,r(x+b-84,y+23,84,15),10.5,.right)
        }
        y=box.minY+60
        if !data.limits.isEmpty {
            let width=data.limits.count>1 ? (b-12)/2:b
            for (i,q) in data.limits.prefix(2).enumerated() {
                let xx=x+CGFloat(i)*(width+12)
                let color=q.left==0 ? danger:q.left<=10 ? gold:ink
                label(q.title,r(xx,y,width-44,16),11,.medium,sub)
                label(Self.edgePercent(q.left),r(xx+width-45,y,45,16),11.5,.semibold,
                      q.left<=10 ? color:text,.right,true)
                fill(r(xx,y+21,width,4.5),ringTrack,2.25)
                if q.left>0 {fill(r(xx,y+21,max(3,width*CGFloat(min(100,q.left)/100)),4.5),color,2.25)}
                if let reset=q.reset {
                    label(tr("重置 ","Reset ")+shortRemaining(reset),r(xx,y+29,width,16),10,.medium,muted,.left,true)
                }
            }
            y+=58
        }
        fill(r(x,y,b,0.6),rule)
        y+=8
        for (i,n) in [data.today,data.month].enumerated() {
            let cell=r(x+CGFloat(i)*(b+8)/2,y,(b-8)/2,48)
            fill(cell,cardWell,10)
            label(i==0 ? tr("今日 Token","Today"):tr("本月 Token","This month"),
                  r(cell.minX+10,cell.minY+6,cell.width-16,14),10,.medium,sub)
            label(edgeNumber(n),r(cell.minX+10,cell.minY+21,cell.width-16,22),15.5,.semibold,text,.left,true)
            tap(cell){[unowned self] in
                controller.selectSpan(i==0 ? .today:.month)
                controller.show(.tokens)
            }
        }
    }
}
