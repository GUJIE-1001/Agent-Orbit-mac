import AppKit

// The strip stays under the pointer while the selected service opens beside
// it. Both surfaces share a single window and one backing image.
struct EdgeLayout {
    let size:NSSize,rail:NSRect,step:CGFloat,left:Bool
    let header:CGFloat,footer:CGFloat
    init(count:Int,available:CGFloat,fraction:CGFloat,left:Bool,detail:Bool) {
        self.left=left
        let rows=CGFloat(max(1,count))
        let tight=available<rows*55+278
        header=tight ? 58:74
        footer=tight ? 78:118
        step=min(74,floor((available-header-footer-92)/rows))
        let height=header+rows*step+footer
        let total=height+92
        let width:CGFloat=detail ? 394:72
        let h=detail ? max(total,min(394,available)):total
        size=NSSize(width:width,height:h)
        rail=r(left ? 0:width-72,((h-total)*(1-fraction)).rounded()+28,72,height)
    }
    var arrow:NSRect {r(rail.midX+2,rail.maxY-34,26,24)}
    var settings:NSRect {r(rail.midX-28,rail.maxY-34,26,24)}
    var button:NSRect {r(rail.midX-18,rail.maxY+24,36,36)}
    func cell(_ i:Int)->NSRect {r(rail.minX,rail.minY+header+CGFloat(i)*step,72,step)}
    func detail(at i:Int,height:CGFloat)->NSRect {
        let y=min(size.height-height,max(0,cell(i).midY-height/2))
        return r(left ? 90:0,y.rounded(),304,height)
    }
}

extension IslandView {
    var edgeArrow:NSRect {
        let p=controller.presentation
        if p.expanded {return p.dock.arrow}
        return .zero
    }
    func accent(_ item:ServiceCard?)->NSColor {
        switch OrbitTheme.current {
        case .light:
            switch item {
            case .native(.openAI):return rgb(0x16A34A)
            case .native(.claude):return rgb(0xEA6A3A)
            case .native(.gemini),.provider(.deepseek),.provider(.doubao):return rgb(0x2563EB)
            case .native(.antigravity):return rgb(0x4F46E5)
            case .provider(.minimax):return rgb(0xE11D48)
            case .provider(.qwen),.provider(.glm):return rgb(0x7C3AED)
            case .provider(.kimi),.provider(.grok),.provider(.cursor):return rgb(0x374151)
            case .provider(.hermes):return rgb(0xC27803)
            case .provider(.openclaw):return rgb(0xDC2626)
            case .provider(.opencode):return rgb(0x0D9488)
            case .provider(.copilot):return rgb(0x0284C7)
            case .provider(.workbuddy):return rgb(0x059669)
            default:return mint
            }
        case .warm:
            switch item {
            case .native(.openAI):return rgb(0x3DA62B)
            case .native(.claude):return rgb(0xE06D2B)
            case .native(.gemini),.provider(.deepseek),.provider(.doubao):return rgb(0x3D7A8A)
            case .native(.antigravity):return rgb(0x6D63A8)
            case .provider(.minimax):return rgb(0xC85A53)
            case .provider(.qwen),.provider(.glm):return rgb(0x8A6298)
            case .provider(.kimi),.provider(.grok),.provider(.cursor):return rgb(0x464B47)
            case .provider(.hermes):return rgb(0xC48A1E)
            case .provider(.openclaw):return rgb(0xD9412C)
            case .provider(.opencode):return rgb(0x2F855A)
            case .provider(.copilot):return rgb(0x3B7EA1)
            case .provider(.workbuddy):return rgb(0x4C9A38)
            default:return mint
            }
        case .dark:
            switch item {
            case .native(.openAI):return rgb(0x4ADE80)
            case .native(.claude):return rgb(0xEE7852)
            case .native(.gemini),.provider(.deepseek),.provider(.doubao):return rgb(0x60A5FA)
            case .native(.antigravity):return rgb(0x9CA6FF)
            case .provider(.minimax):return rgb(0xF472B6)
            case .provider(.qwen),.provider(.glm):return rgb(0xA78BFA)
            case .provider(.kimi),.provider(.grok),.provider(.cursor):return rgb(0xD1D5DB)
            case .provider(.hermes):return rgb(0xF3CC56)
            case .provider(.openclaw):return rgb(0xF87171)
            case .provider(.opencode):return rgb(0x5EEAD4)
            case .provider(.copilot):return rgb(0x7DD3FC)
            case .provider(.workbuddy):return rgb(0x34D399)
            default:return mint
            }
        case .glass:
            switch item {
            case .native(.openAI):return rgb(0x6CE0D4)
            case .native(.claude):return rgb(0xFFA779)
            case .native(.gemini),.provider(.deepseek),.provider(.doubao):return rgb(0x78ABFF)
            case .native(.antigravity):return rgb(0x9CA6FF)
            case .provider(.minimax):return rgb(0xFF91A9)
            case .provider(.qwen),.provider(.glm):return rgb(0xB09AFF)
            case .provider(.kimi),.provider(.grok),.provider(.cursor):return rgb(0xE2EFFF)
            case .provider(.hermes):return rgb(0xFBBF24)
            case .provider(.openclaw):return rgb(0xF87171)
            case .provider(.opencode):return rgb(0x5EEAD4)
            case .provider(.copilot):return rgb(0x7DD3FC)
            case .provider(.workbuddy):return rgb(0x01C886)
            default:return mint
            }
        }
    }
    func edgeIcon(_ card:ServiceCard?,in box:NSRect) {
        switch card {
        case .native(let a):logo(a,box.minX,box.minY,box.width)
        case .provider(let id):providerLogo(id,box.minX,box.minY,box.width)
        case nil:orbitMark(box)
        }
    }
    // Exact sweeping S-curve silhouette shared between Edge Dock's painted glass
    // and OrbitGlass's masked NSVisualEffectView so concave bends have zero seam.
    func edgeAttachedPath(box:NSRect,radius:CGFloat)->(CGPath,NSRect) {
        let left=controller.presentation.left
        let outer=left ? box.minX-3:box.maxX+3
        let dir:CGFloat=left ? 1:-1
        let near=left ? box.maxX-0.5:box.minX+0.5
        let t=box.minY,b=box.maxY
        let sweep:CGFloat=min(28,max(20,radius*0.95))
        let rad=min(radius,(b-t)*0.42,abs(near-outer)*0.72)
        let k=rad*0.64
        let path=CGMutablePath()
        path.move(to:.init(x:outer,y:t-sweep))
        path.addCurve(to:.init(x:outer+dir*sweep,y:t),
                      control1:.init(x:outer,y:t-sweep*0.32),
                      control2:.init(x:outer+dir*sweep*0.26,y:t))
        path.addLine(to:.init(x:near-dir*rad,y:t))
        path.addCurve(to:.init(x:near,y:t+rad),
                      control1:.init(x:near-dir*(rad-k),y:t),
                      control2:.init(x:near,y:t+rad-k))
        path.addLine(to:.init(x:near,y:b-rad))
        path.addCurve(to:.init(x:near-dir*rad,y:b),
                      control1:.init(x:near,y:b-rad+k),
                      control2:.init(x:near-dir*(rad-k),y:b))
        path.addLine(to:.init(x:outer+dir*sweep,y:b))
        path.addCurve(to:.init(x:outer,y:b+sweep),
                      control1:.init(x:outer+dir*sweep*0.26,y:b),
                      control2:.init(x:outer,y:b+sweep*0.32))
        path.closeSubpath()
        let clipRect=r(max(0,min(box.minX,near)),max(0,t-sweep),
                       min(bounds.width,max(box.maxX,near))-max(0,min(box.minX,near)),
                       min(bounds.height,b+sweep)-max(0,t-sweep))
        return (path,clipRect)
    }

    func edgeHandlePath()->(CGPath,NSRect) {
        let left=controller.presentation.left
        let lip:CGFloat=16
        let outer:CGFloat=left ? -3:w+3
        let near:CGFloat=left ? lip:w-lip
        let topY:CGFloat=22,botY:CGFloat=h-22
        let path=CGMutablePath()
        path.move(to:.init(x:outer,y:topY-20))
        path.addCurve(to:.init(x:near,y:topY+14),
                      control1:.init(x:outer,y:topY-4),
                      control2:.init(x:near,y:topY-2))
        path.addLine(to:.init(x:near,y:botY-14))
        path.addCurve(to:.init(x:outer,y:botY+20),
                      control1:.init(x:near,y:botY+2),
                      control2:.init(x:outer,y:botY+4))
        path.closeSubpath()
        return (path,bounds)
    }

    func edgeAttachedContour()->(NSRect,CGPath) {
        let p=controller.presentation
        if !p.expanded {
            if p.edgeRetracted {
                let (path,rect)=edgeHandlePath()
                return (rect,path)
            }
            let radius:CGFloat=p.edgePeek ? 34:28
            let (path,rect)=edgeAttachedPath(box:bounds.insetBy(dx:0,dy:24),radius:radius)
            return (rect,path)
        }
        let (path,rect)=edgeAttachedPath(box:p.dock.rail,radius:26)
        return (rect,path)
    }

    private func edgeGlass(_ box:NSRect,_ radius:CGFloat,tail:CGFloat?=nil,attached:Bool=false) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let left=controller.presentation.left
        let path=CGMutablePath()
        let paintBounds:NSRect
        if attached {
            let (attachedCurve,clipBounds)=edgeAttachedPath(box:box,radius:radius)
            path.addPath(attachedCurve)
            paintBounds=clipBounds
        } else if let tail {
            // Trace the inward edge with a smooth organic pointer toward the active ring.
            let k:CGFloat=0.62*radius
            let a=left ? box.maxX:box.minX,b=left ? box.minX:box.maxX
            let t=box.minY+0.5,d=box.maxY-0.5
            let dir:CGFloat=left ? -1:1,rr=dir*radius,kk=dir*k
            let y=max(t+radius+14,min(d-radius-14,tail))
            path.move(to:.init(x:a+rr,y:t))
            func line(_ x:CGFloat,_ y:CGFloat){path.addLine(to:.init(x:x,y:y))}
            func curve(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat,_ e:CGFloat,_ f:CGFloat) {
                path.addCurve(to:.init(x:e,y:f),control1:.init(x:x,y:y),control2:.init(x:u,y:v))
            }
            line(b-rr,t);curve(b-rr+kk,t,b,t+radius-k,b,t+radius)
            line(b,y-14);curve(b,y-5.5,b+dir*6.5,y-2,b+dir*11,y)
            curve(b+dir*6.5,y+2,b,y+5.5,b,y+14);line(b,d-radius)
            curve(b,d-radius+k,b-rr+kk,d,b-rr,d)
            line(a+rr,d);curve(a+rr-kk,d,a,d-radius+k,a,d-radius)
            line(a,t+radius);curve(a,t+radius-k,a+rr-kk,t,a+rr,t)
            path.closeSubpath()
            paintBounds=box
        } else {
            let cont=OrbitGlass.continuousPath(box.insetBy(dx:0.5,dy:0.5),radius:radius)
            path.addPath(cont)
            paintBounds=box
        }
        OrbitGlass.paintSurface(cg,path:path,bounds:paintBounds,frost:glassInk,lightStrength:1.0,directional:true)
    }
    func edgeRing(_ item:ServiceCard?,center:NSPoint,radius:CGFloat,remaining:Double?) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let ink=remaining.map{$0==0 ? danger:$0<=10 ? gold:accent(item)} ?? muted
        cg.saveGState()
        cg.setLineWidth(radius>=18 ? 3.6:2.6);cg.setLineCap(.round)
        cg.setStrokeColor(ringTrack.cgColor)
        cg.strokeEllipse(in:r(center.x-radius,center.y-radius,radius*2,radius*2))
        if let remaining {
            cg.setStrokeColor(ink.cgColor)
            let ratio=remaining==0 ? 1:max(0.01,min(1,remaining/100))
            cg.addArc(center:center,radius:radius,startAngle: -.pi/2,
                      endAngle: -.pi/2+CGFloat(ratio)*2 * .pi,clockwise:false)
            cg.strokePath()
        }
        cg.restoreGState()
        let size=(radius*1.1).rounded()
        let box=r(center.x-size/2,center.y-size/2,size,size)
        if remaining==0 {symbol("exclamationmark",box,ink,size*0.79,.bold)}
        else {edgeIcon(item,in:box)}
    }
    func edgeNumber(_ n:Int?)->String {
        guard let n else {return "—"}
        for (limit,unit) in [(1_000_000_000,"B"),(1_000_000,"M"),(1_000,"K")] where n>=limit {
            return String(format:"%.1f",Double(n)/Double(limit))+unit
        }
        return String(n)
    }
    private func edgeCaption(_ value:(left:Double,reset:Date?)?)->String {
        guard let value else {return "—"}
        if value.left==0 {return value.reset.map(shortRemaining) ?? tr("已用完","Limit")}
        return Self.edgePercent(value.left)
    }
    private func edgeHandle() {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let left=controller.presentation.left
        let (path,_)=edgeHandlePath()
        OrbitGlass.paintSurface(cg,path:path,bounds:bounds,frost:glassInk,lightStrength:1.05,directional:true)
        let barX:CGFloat=left ? 6.5:w-9.1
        let bar=r(barX,(h-28)/2,2.6,28)
        fill(bar,mint.withAlphaComponent(0.86),1.3)
        tap(bounds){[unowned self] in controller.presentation.toggleList()}
    }
    private func edgeBlackHolePeek(_ cards:[ServiceCard]) {
        let box=bounds.insetBy(dx:0,dy:24)
        edgeGlass(box,34,attached:true)
        edgePeekBox=r(box.minX+6,box.minY+6,box.width-12,box.height-30)
        edgePeekCards=Array(cards.prefix(6))
        let caption=cards.isEmpty ? "Orbit":tr("点击展开","Open")
        label(caption,r(8,box.maxY-24,w-16,16),10,.medium,sub,.center)
        tap(bounds){[unowned self] in controller.presentation.toggleList()}
    }
    private func stackedRate(_ rate:String,in box:NSRect,valueSize:CGFloat,unitSize:CGFloat) {
        let parts=rate.split(separator:" ",maxSplits:1).map(String.init)
        let num=parts.first ?? rate
        let unit=parts.count>1 ? parts[1]:""
        let safe=box.insetBy(dx:6,dy:0)
        let font=NSFont.monospacedDigitSystemFont(ofSize:valueSize,weight:.bold)
        let natural=(num as NSString).size(withAttributes:[.font:font]).width
        let actual=min(valueSize,valueSize*max(1,safe.width-2)/max(natural,1))
        if unit.isEmpty {
            label(num,safe,actual,.bold,mint,.center,true)
            return
        }
        let unitFont=NSFont.systemFont(ofSize:unitSize,weight:.semibold)
        let unitNatural=(unit as NSString).size(withAttributes:[.font:unitFont]).width
        let unitActual=min(unitSize,unitSize*max(1,safe.width-2)/max(unitNatural,1))
        let topH=ceil(box.height*0.56)
        label(num,r(safe.minX,box.minY,safe.width,topH),actual,.bold,mint,.center,true)
        label(unit,r(safe.minX,box.minY+topH-1,safe.width,box.height-topH+1),unitActual,.semibold,muted,.center)
    }
    func edgeDock() {
        let p=controller.presentation
        let cards=p.edgeCards,arrow=edgeArrow
        if p.expanded {
            drawRail(p.dock,cards)
        } else if p.edgeRetracted {
            edgeHandle()
        } else if p.edgePeek {
            edgeBlackHolePeek(cards)
        } else {
            let box=bounds.insetBy(dx:0,dy:24)
            edgeGlass(box,26,attached:true)
            let item=cards.first,rate=item.flatMap{controller.liveText($0)}
            let limit=item.flatMap{p.fiveHour($0) ?? p.weekly($0) ?? p.otherLimit($0)}
            let x=w/2
            let radius:CGFloat=p.hovering ? 21:18
            let ringY=rate == nil ? box.midY-9 : box.minY+(p.hovering ? 31:27)
            edgeRing(item,center:.init(x:x,y:ringY),radius:radius,remaining:limit?.left)
            let caption=limit==nil ? item.flatMap{controller.balance($0)} ?? "—":edgeCaption(limit)
            label(item==nil ? "Orbit":caption,r(4,ringY+(p.hovering ? 23:20),w-8,17),10.5,.semibold,
                  limit?.left==0 ? danger:sub,.center,true)
            if let rate {
                let sepY=ringY+(p.hovering ? 42:39)
                fill(r(14,sepY,w-28,0.5),rule)
                stackedRate(rate,in:r(0,sepY+4,w,box.maxY-sepY-10),valueSize:p.hovering ? 12.5:11.5,unitSize:8.8)
            }
            tap(bounds){[unowned self] in controller.presentation.toggleList()}
        }
        if !arrow.isEmpty {
            let gear=p.dock.settings
            fill(gear,wash,12)
            symbol("gearshape",gear,sub,11,.semibold)
            tap(gear){[unowned self] in controller.show(.preferences)}
            fill(arrow,wash,12)
            let inward=p.left != companionRail
            symbol(inward ? "chevron.right":"chevron.left",arrow,mint,11,.semibold)
            tap(arrow){[unowned self] in
                if companionRail {controller.show(.mini);controller.presentation.toggleList();return}
                deskChoice=controller.presentation.selection ?? controller.presentation.edgeCards.first
                controller.show(.desk)
                revealChoice()
            }
        }
    }
    func paintRailRate(_ box:NSRect) {
        let rate=controller.liveText()
        let tall=box.height>42
        if tall || rate==nil {
            let name=tr("进行中","Active")+"  "+String(controller.runningCount)
            let y=rate == nil ? box.midY-9:box.minY+4
            label(name,r(box.minX,y,box.width,18),10,.semibold,sub,.center)
        }
        guard let rate else {return}
        if tall {
            stackedRate(rate,in:r(box.minX,box.minY+24,box.width,34),valueSize:13,unitSize:9.2)
        } else {
            stackedRate(rate,in:r(box.minX,box.minY,box.width,box.height),valueSize:11,unitSize:8.5)
        }
    }
    private func drawRail(_ dock:EdgeLayout,_ cards:[ServiceCard]) {
        let p=controller.presentation,rail=dock.rail
        let today=controller.usage(.today).count(nil)
        let x=rail.minX
        edgeGlass(rail,26,attached:true)
        let compactHeader=dock.header<64
        label(tr("今日","TODAY"),r(x+2,rail.minY+(compactHeader ? 6:9),68,13),9,.semibold,muted,.center)
        label(edgeNumber(today),r(x+2,rail.minY+(compactHeader ? 18:22),68,17),12.5,.bold,text,.center,true)
        tap(r(x,rail.minY,72,compactHeader ? 36:40)){[unowned self] in controller.presentation.toggleList()}
        if let m=controller.memory {
            let memY=rail.minY+(compactHeader ? 37:44)
            let memBox=r(x+7,memY,58,19)
            let dot=m.pressure==4 ? rgb(0xFF908C):m.pressure==2 ? gold:mint
            fill(memBox,wash,9.5)
            fill(r(memBox.minX+6,memBox.midY-2.2,4.4,4.4),dot,2.2)
            let shortMem=m.value.split(separator:"/").first.map{String($0).trimmingCharacters(in:.whitespaces)+"G"} ?? m.value
            label(shortMem,r(memBox.minX+13,memBox.minY,memBox.width-16,memBox.height),9.5,.semibold,sub,.center,true)
            tap(memBox){[unowned self] in controller.toggleMemory()}
        }
        let selected=p.selection
        if cards.isEmpty {
            orbitMark(r(x+24,dock.cell(0).midY-20,24,24))
            label(tr("待机","Idle"),r(x,dock.cell(0).midY+6,72,18),11,.medium,muted,.center)
        }
        for (index,item) in cards.enumerated() {
            let row=dock.cell(index)
            let isSelected=selected==item
            if isSelected {fill(row.insetBy(dx:5,dy:1),accent(item).withAlphaComponent(0.14),15)}
            let session=p.fiveHour(item)
            let limit=session ?? p.weekly(item) ?? p.otherLimit(item)
            let tiny=dock.step<47
            let radius=min(19,floor((dock.step-(tiny ? 9:26))/2))
            edgeRing(item,center:.init(x:rail.midX,y:row.midY-(tiny ? 0:9)),radius:radius,remaining:limit?.left)
            if !tiny {
                let weekly=session==nil && p.weekly(item) != nil
                let caption=controller.balance(item).flatMap{limit==nil ? $0:nil} ?? ((weekly && limit?.left != 0 ? tr("周 ","W "):"")+edgeCaption(limit))
                label(caption,r(x+2,row.midY+radius-5,68,17),caption.count>5 ? 10.5:12.5,.bold,
                      limit?.left==0 ? danger:isSelected ? accent(item):text,.center,true)
            }
            edgeCells.append((row,item))
            tap(row){[unowned self] in controller.openClient(item)}
        }
        let bottom=rail.maxY-dock.footer
        fill(r(x+15,bottom+3,42,0.6),rule)
        railRateBox=r(x+2,bottom+5,68,dock.footer-42)
        edgeGlass(dock.button,18)
        orbitShortcut(dock.button.insetBy(dx:6,dy:6))
        if let selected,let idx=cards.firstIndex(of:selected) {
            edgeDetailSpec=(selected,dock,idx)
        }
    }
}

extension IslandView {
    func edgeAge(_ date:Date)->String {
        let mins=Int(max(0,-date.timeIntervalSinceNow)/60)
        if mins<1 {return tr("刚刚","Just now")}
        if mins<60 {return tr("\(mins) 分钟前","\(mins)m ago")}
        if mins<1440 {return tr("\(mins/60) 小时前","\(mins/60)h ago")}
        return tr("\(mins/1440) 天前","\(mins/1440)d ago")
    }
    func syncEdgeDetail() {
        guard edgeMini,let (item,dock,index)=edgeDetailSpec,let parent=layer else {
            edgeDetailLayer?.removeAllAnimations()
            edgeDetailLayer?.contents=nil
            edgeDetailLayer?.removeFromSuperlayer()
            edgeDetailLayer=nil
            edgeDetailKey=nil
            edgeDetailRect = .zero
            edgeBridgeRect = .zero
            return
        }
        let data=EdgeSummary(controller,card:item,extras:true)
        let box=dock.detail(at:index,height:data.cardHeight)
        edgeDetailRect=box
        let left=controller.presentation.left
        edgeBridgeRect=left
            ? r(dock.rail.maxX-4,box.minY,box.minX-dock.rail.maxX+8,box.height)
            : r(box.maxX-4,box.minY,dock.rail.minX-box.maxX+8,box.height)
        let renderBox=left
            ? r(box.minX-12,box.minY-1,box.width+13,box.height+2).integral
            : r(box.minX-1,box.minY-1,box.width+13,box.height+2).integral
        let itemLayer=edgeDetailLayer ?? CALayer()
        let changed=edgeDetailKey != item.key || itemLayer.superlayer !== parent
        itemLayer.contentsScale=parent.contentsScale
        itemLayer.frame=convertToLayer(renderBox)
        itemLayer.contents=image(in:renderBox) {
            self.edgeDetail(item,dock,index,data:data,box:box)
        }
        if itemLayer.superlayer !== parent {parent.addSublayer(itemLayer)}
        edgeDetailLayer=itemLayer
        edgeDetailKey=item.key
        #if !VERIFY
        if changed && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade=CABasicAnimation(keyPath:"opacity")
            fade.fromValue=0;fade.toValue=1;fade.duration=0.14
            fade.timingFunction=CAMediaTimingFunction(name:.easeOut)
            itemLayer.add(fade,forKey:"detailFade")
            if let pane=glass.detailPane?.layer {
                pane.add(fade,forKey:"detailGlassFade")
            }
        }
        #endif
    }
    func syncEdgePeek() {
        guard edgeMini,let box=edgePeekBox,let parent=layer else {
            if let peek=edgePeekLayer {
                func stop(_ l:CALayer) {l.removeAllAnimations();l.contents=nil;l.sublayers?.forEach(stop)}
                stop(peek)
                peek.removeFromSuperlayer()
                edgePeekLayer=nil
                edgePeekSignature=""
            }
            return
        }
        let signature=edgePeekCards.map(\.key).joined(separator:",")+"@\(Int(box.width))x\(Int(box.height))"
        let frame=convertToLayer(box)
        if let existing=edgePeekLayer,existing.superlayer === parent,existing.frame==frame,edgePeekSignature==signature {
            return
        }
        if let old=edgePeekLayer {
            func stop(_ l:CALayer) {l.removeAllAnimations();l.sublayers?.forEach(stop)}
            stop(old)
            old.removeFromSuperlayer()
        }
        let root=CALayer()
        root.frame=frame
        root.masksToBounds=true
        root.contentsScale=parent.contentsScale
        let center=CGPoint(x:frame.width/2,y:frame.height/2)
        let localBounds=CGRect(origin:.zero,size:frame.size)
        let rx:CGFloat=35,ry:CGFloat=16,tilt:Double = -0.22,period=8.4

        // Transparent miniature Gargantua black hole: starfield, orbital track,
        // relativistic accretion flare, blue-to-pearl photon ring, and event horizon.
        let backdrop=CALayer()
        backdrop.frame=localBounds
        backdrop.contentsScale=parent.contentsScale
        backdrop.contents=image(in:localBounds) {
            guard let cg=NSGraphicsContext.current?.cgContext else {return}
            let cx=localBounds.midX,cy=localBounds.midY
            // Subtle distant stars
            var seed:UInt32=73
            func unit()->CGFloat {
                seed=seed &* 1664525 &+ 1013904223
                return CGFloat(seed)/4294967296
            }
            for _ in 0..<24 {
                let sx=unit()*(localBounds.width-12)+6
                let sy=unit()*(localBounds.height-12)+6
                guard hypot(sx-cx,sy-cy)>16 else {continue}
                let sr=0.45+unit()*0.75
                cg.setFillColor(rgb(0xCBE4FF,0.16+unit()*0.48).cgColor)
                cg.fillEllipse(in:r(sx-sr,sy-sr,sr*2,sr*2))
            }
            // Inclined orbital track with blue-to-pearl gradient
            cg.saveGState()
            cg.translateBy(x:cx,y:cy)
            cg.rotate(by:CGFloat(tilt))
            let track=CGMutablePath()
            track.addEllipse(in:CGRect(x:-rx,y:-ry,width:rx*2,height:ry*2))
            cg.saveGState()
            cg.addPath(track);cg.setLineWidth(1.15);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[rgb(0x61ADFF,0.52),rgb(0xB6D8FF,0.28),rgb(0xF2D4E0,0.48)],
                     [0,0.5,1],CGPoint(x:-rx,y:0),CGPoint(x:rx,y:0))
            cg.restoreGState()
            // Soft outer corona glow
            if let corona=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                                     colors:[rgb(0x74BCFF,0.34).cgColor,rgb(0xC5D8FF,0.14).cgColor,NSColor.clear.cgColor] as CFArray,
                                     locations:[0,0.48,1]) {
                cg.drawRadialGradient(corona,startCenter:.zero,startRadius:10,endCenter:.zero,endRadius:28,options:[])
            }
            // Relativistic horizontal accretion flare (fades smoothly to transparent)
            let flare=CGMutablePath()
            flare.addEllipse(in:CGRect(x:-42,y:-3.2,width:84,height:6.4))
            cg.saveGState()
            cg.addPath(flare);cg.clip()
            gradient(cg,[.clear,rgb(0x61ADFF,0.58),rgb(0xE8F6FF,0.92),rgb(0xF2D4E0,0.56),.clear],
                     [0,0.26,0.5,0.74,1],CGPoint(x:-42,y:0),CGPoint(x:42,y:0))
            cg.restoreGState()
            let beam=CGMutablePath()
            beam.addEllipse(in:CGRect(x:-36,y:-1.1,width:72,height:2.2))
            cg.saveGState()
            cg.addPath(beam);cg.clip()
            gradient(cg,[.clear,rgb(0x88CCFF,0.85),rgb(0xFFFFFF,0.98),rgb(0xF8DCE6,0.82),.clear],
                     [0,0.28,0.5,0.72,1],CGPoint(x:-36,y:0),CGPoint(x:36,y:0))
            cg.restoreGState()
            // Lensed photon ring
            let ringPath=CGMutablePath()
            ringPath.addEllipse(in:CGRect(x:-12.4,y:-12.4,width:24.8,height:24.8))
            cg.saveGState()
            cg.addPath(ringPath);cg.setLineWidth(2.4);cg.replacePathWithStrokedPath();cg.clip()
            gradient(cg,[rgb(0x66B4FF,0.96),rgb(0xFFFFFF,0.95),rgb(0xF2D4E0,0.92)],
                     [0,0.46,1],CGPoint(x:-14,y:0),CGPoint(x:14,y:0))
            cg.restoreGState()
            // Pure black event horizon
            cg.setFillColor(NSColor.black.cgColor)
            cg.fillEllipse(in:CGRect(x:-10.8,y:-10.8,width:21.6,height:21.6))
            // Thin bright inner photon edge
            cg.setStrokeColor(rgb(0xFFFFFF,0.68).cgColor)
            cg.setLineWidth(0.7)
            cg.strokeEllipse(in:CGRect(x:-11.2,y:-11.2,width:22.4,height:22.4))
            cg.restoreGState()
        }
        root.addSublayer(backdrop)

        #if !VERIFY
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate {
            let pulse=CABasicAnimation(keyPath:"transform.scale")
            pulse.fromValue=0.97;pulse.toValue=1.03
            pulse.duration=2.6;pulse.autoreverses=true;pulse.repeatCount = .infinity
            pulse.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            backdrop.add(pulse,forKey:"breathe")
        }
        #endif

        // Orbiting running client logos around the black hole.
        if !edgePeekCards.isEmpty {
            let turn=2*Double.pi
            #if VERIFY
            let steps=0
            #else
            let steps=animate ? 72:0
            #endif
            for (i,card) in edgePeekCards.enumerated() {
                let phase=Double(i)/Double(edgePeekCards.count)+0.10
                let sat=CALayer()
                sat.name=card.key
                let side:CGFloat=edgePeekCards.count>4 ? 15.5:17.5
                let iconBox=r(0,0,side,side)
                sat.bounds=iconBox
                sat.contentsScale=parent.contentsScale
                sat.contents=image(in:iconBox){self.edgeIcon(card,in:iconBox)}
                let tint=accent(card)
                sat.shadowColor=tint.cgColor;sat.shadowOpacity=0.55;sat.shadowRadius=4.5;sat.shadowOffset = .zero
                root.addSublayer(sat)
                var positions=[NSValue](),scales=[Double](),opacities=[Double]()
                for n in 0...steps {
                    let t=turn*(phase+Double(n)/72)
                    let z=sin(t),x=Double(rx)*cos(t),y=Double(ry)*z
                    let pt=CGPoint(x:Double(center.x)+x*cos(tilt)-y*sin(tilt),
                                   y:Double(center.y)+x*sin(tilt)+y*cos(tilt))
                    positions.append(NSValue(point:pt))
                    scales.append(0.84+0.16*z)
                    opacities.append(0.78+0.22*z)
                }
                sat.position=positions[0].pointValue
                sat.setAffineTransform(CGAffineTransform(scaleX:scales[0],y:scales[0]))
                sat.opacity=Float(opacities[0])
                #if !VERIFY
                if animate {
                    func loop(_ key:String,_ values:[Any]) {
                        let a=CAKeyframeAnimation(keyPath:key)
                        a.values=values;a.duration=period;a.repeatCount = .infinity
                        sat.add(a,forKey:key)
                    }
                    loop("position",positions)
                    loop("transform.scale",scales)
                    loop("opacity",opacities)
                }
                #endif
            }
        }
        parent.addSublayer(root)
        edgePeekLayer=root
        edgePeekSignature=signature
    }
    func edgeDetail(_ item:ServiceCard,_ dock:EdgeLayout,_ index:Int,data:EdgeSummary,box:NSRect) {
        let ink=accent(item)
        let count=max(1,data.sessions.count)
        let quotas:CGFloat=data.limits.isEmpty ? 0:65
        let x=box.minX+16,b=box.width-32
        var y=box.minY+14
        edgeGlass(box.insetBy(dx:0.5,dy:0),19,tail:dock.cell(index).midY-9)
        edgeIcon(item,in:r(x,y,21,21))
        label(item.name,r(x+29,y-1,b-141,23),15,.semibold)
        tap(r(x-3,y-3,130,27)){[unowned self] in controller.openClient(item)}
        if let plan=controller.balance(item) ?? data.plan {label(plan,r(x+b-111,y,84,21),11,.semibold,ink,.right)}
        let close=r(x+b-21,y,22,22)
        symbol("xmark",close,muted,10,.semibold)
        tap(close.insetBy(dx:-4,dy:-4)){[unowned self] in controller.presentation.selectEdge(nil)}
        let subtitle=controller.contextText(item) ?? data.updated.map{tr("更新于 ","Updated ")+edgeAge($0)} ?? tr("本机记录","Local activity")
        label(subtitle,r(x,y+24,b-95,16),11,.medium,muted)
        if let speed=controller.liveText(item) {
            rateLabel(speed,r(x+b-94,y+24,94,16),11,.right)
        }
        y=box.minY+65
        if !data.limits.isEmpty {
            let width=data.limits.count>1 ? (b-14)/2:b
            for (i,q) in data.limits.prefix(2).enumerated() {
                let xx=x+CGFloat(i)*(width+14)
                let color=q.left==0 ? danger:q.left<=10 ? gold:ink
                label(q.title,r(xx,y,width-48,17),11.5,.medium,sub)
                label(Self.edgePercent(q.left),r(xx+width-49,y,49,17),12,.semibold,
                      q.left<=10 ? color:text,.right,true)
                fill(r(xx,y+23,width,5),ringTrack,2.5)
                if q.left>0 {fill(r(xx,y+23,max(3,width*CGFloat(min(100,q.left)/100)),5),color,2.5)}
                if let reset=q.reset {
                    label(tr("重置 ","Reset ")+shortRemaining(reset),r(xx,y+32,width,18),10.5,.medium,muted,.left,true)
                }
            }
            y+=quotas
        }
        fill(r(x,y,b,0.7),rule)
        label(tr("最近任务","Recent tasks"),r(x,y+7,134,21),12,.semibold)
        label(tr("\(data.active) 个进行中","\(data.active) running"),r(x+136,y+7,b-136,21),11,.medium,data.active>0 ? ink:muted,.right,true)
        tap(r(x,y,b,34+CGFloat(count)*40)){[unowned self] in controller.show(.tasks)}
        y+=34
        if data.sessions.isEmpty {
            label(tr("尚无可读取的任务","No recorded tasks"),r(x,y,b,30),12,.medium,muted)
            y+=40
        }
        for task in data.sessions {
            symbol(task.symbol,r(x,y+1,14,15),task.symbol=="exclamationmark.circle" ? gold:task.running ? ink:muted,11)
            label(task.title,r(x+20,y,b-95,17),12,.medium)
            label(edgeNumber(task.tokens),r(x+b-73,y,73,17),12,.semibold,sub,.right,true)
            let when=task.running ? tr("开始于 ","Started ")+hm(task.time):edgeAge(task.time)
            label(when,r(x+20,y+17,b-130,15),10.5,.regular,muted)
            if let speed=task.rate {label(speed+" tok/s",r(x+b-108,y+17,108,15),10.5,.medium,muted,.right,true)}
            y+=40
        }
        if let cache=data.cache {
            label(tr("本月缓存命中率","Cache hits this month"),r(x,y,b-110,20),11,.medium,sub)
            label(cache,r(x+b-110,y,110,20),11,.semibold,ink,.right,true)
            y+=23
        }
        for (i,n) in [data.today,data.month].enumerated() {
            let cell=r(x+CGFloat(i)*(b+8)/2,y+5,(b-8)/2,56)
            fill(cell,cardWell,11)
            label(i==0 ? tr("今日 Token","Today"):tr("本月 Token","This month"),
                  r(cell.minX+12,cell.minY+7,cell.width-20,16),10.5,.medium,sub)
            label(edgeNumber(n),r(cell.minX+12,cell.minY+23,cell.width-20,24),17,.semibold,text,.left,true)
            tap(cell){[unowned self] in
                controller.selectSpan(i==0 ? .today:.month)
                controller.show(.tokens)
                switch item {
                case .native(let a):controller.selectAgent(a)
                case .provider(let id):controller.selectProvider(id)
                }
            }
        }
    }
}
