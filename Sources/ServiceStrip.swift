import AppKit

// The strip is a single clipped Retina layer. Dragging only changes its
// position. Header, memory, trend and other tabs stay completely still.
final class ServiceStrip {
    unowned let view:IslandView
    init(_ view:IslandView) {self.view=view}
    private var services:ServiceList {view.controller.services}
    private let clip=CALayer(),row=CALayer()
    private var hits=[(NSRect,()->Void)]()
    var painting=false
    private var startPoint:CGPoint?
    private var dragged=false
    private var distance:CGFloat=0
    private var scrollEnd:Timer?
    private var chartDelta:CGFloat=0
    private var lastScroll:TimeInterval=0
    private var position:CGFloat {CGFloat(services.start)*span}
    var box:NSRect {r(28,view.top+11,view.w-56,218)}
    var span:CGFloat {box.width/CGFloat(min(3,max(1,services.cards.count)))}
    var offset:CGFloat {max(0,min(position+distance,CGFloat(services.limit)*span))}
    func add(_ rect:NSRect,_ f:@escaping ()->Void) {hits.append((rect,f))}
    func draw(_ paint:()->Void) {
        guard let parent=view.layer else {return}
        let length=ceil(span*CGFloat(max(1,services.cards.count)))
        let surface=r(box.minX,box.minY,length,box.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if clip.superlayer==nil {
            clip.masksToBounds=true
            parent.addSublayer(clip)
            clip.addSublayer(row)
        }
        // Crop the separators just outside the three fully aligned cards.
        clip.frame=view.convertToLayer(box.insetBy(dx:3,dy:0))
        row.contentsScale=parent.contentsScale
        row.anchorPoint = .zero
        row.bounds=r(0,0,length,box.height)
        row.position=CGPoint(x:-offset-3,y:0)
        hits.removeAll(keepingCapacity:true)
        painting=true
        row.contents=view.image(in:surface,paint)
        painting=false
        CATransaction.commit()
    }
    func reset() {
        scrollEnd?.invalidate();scrollEnd=nil
        startPoint=nil;dragged=false;distance=0;chartDelta=0;lastScroll=0
        hits.removeAll()
        row.removeAllAnimations();row.contents=nil;clip.removeFromSuperlayer()
    }
    func cursors() {
        guard view.page == .desk else {return}
        if services.limit>0 {view.addCursorRect(box,cursor:.openHand)}
        for (rect,_) in hits {
            let frame=rect.offsetBy(dx:-position,dy:0).intersection(box)
            if !frame.isEmpty {view.addCursorRect(frame,cursor:.pointingHand)}
        }
    }
    func hit(_ p:CGPoint)->Bool {
        guard view.page == .desk,box.contains(p) else {return false}
        let location=CGPoint(x:p.x+position,y:p.y)
        for (rect,run) in hits.reversed() where rect.contains(location) {run();break}
        return true
    }
    func press(_ p:CGPoint)->Bool {
        guard view.page == .desk,box.contains(p),services.limit>0 else {return false}
        if scrollEnd != nil {finish()}
        startPoint=p;dragged=false;services.frozen=true
        return true
    }
    func drag(_ p:CGPoint) {
        guard let startPoint,view.page == .desk else {return}
        if !dragged && hypot(p.x-startPoint.x,p.y-startPoint.y)<5 {return}
        dragged=true
        NSCursor.closedHand.set()
        distance=startPoint.x-p.x
        move()
    }
    func release(_ p:CGPoint) {
        guard let from=startPoint else {return}
        startPoint=nil
        if dragged {
            finish();dragged=false
            NSCursor.arrow.set()
        } else {
            services.frozen=services.start>0
            if hypot(p.x-from.x,p.y-from.y)<5 {view.click(from)}
        }
    }
    private func move(animated:Bool=false) {
        let start=row.presentation()?.position.x ?? row.position.x
        row.removeAnimation(forKey:"slide")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        row.position=CGPoint(x:-offset-3,y:0)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let slide=CABasicAnimation(keyPath:"position.x")
            slide.fromValue=start;slide.toValue = -offset-3
            slide.duration=0.19
            slide.timingFunction=CAMediaTimingFunction(name:.easeOut)
            row.add(slide,forKey:"slide")
        }
        CATransaction.commit()
    }
    func finish(cancelled:Bool=false) {
        scrollEnd?.invalidate();scrollEnd=nil
        let travel=offset-position
        let steps=max(1,Int((abs(travel)/span).rounded()))
        if !cancelled && abs(travel)>=min(40,span*0.17) {
            services.start=min(services.limit,max(0,services.start+(travel>0 ? steps:-steps)))
        }
        distance=0
        services.frozen=services.start>0
        move(animated:true)
        view.window?.invalidateCursorRects(for:view)
        view.controller.refreshAccessibility()
    }
    @discardableResult
    func scroll(at p:CGPoint,dx:CGFloat,dy:CGFloat,precise:Bool,phase:NSEvent.Phase=[],momentum:Bool=false,now:TimeInterval)->Bool {
        let chart=view.page == .tokens && p.x>=view.w-269 && p.y>view.top+82
        guard services.limit>0,startPoint==nil,(view.page == .desk && (box.contains(p) || scrollEnd != nil)) || chart else {return false}
        if momentum {return true}
        services.frozen=true
        let amount = -(abs(dx)>abs(dy) ? dx:dy)
        if chart {
            if now-lastScroll>0.25 || phase.contains(.began) {chartDelta=0}
            lastScroll=now
            chartDelta+=precise ? amount:(amount==0 ? 0:amount>0 ? 43:-43)
            if abs(chartDelta)>=42 {
                services.chartStart=max(0,min(services.limit,services.chartStart+(chartDelta>0 ? 1:-1)))
                chartDelta=0
                view.controller.redraw()
            }
            return true
        }
        if precise {
            if phase.contains(.began) && scrollEnd != nil {finish()}
            distance=min(CGFloat(services.limit-services.start)*span,max(-position,distance+amount))
            move()
            if phase.contains(.ended) || phase.contains(.cancelled) {finish(cancelled:phase.contains(.cancelled))}
            else {
                scrollEnd?.invalidate()
                let timer=Timer(timeInterval:0.14,repeats:false){[weak self] _ in self?.finish()}
                RunLoop.main.add(timer,forMode:.common);scrollEnd=timer
            }
        } else if amount != 0 {
            distance=amount>0 ? span:-span
            finish()
        }
        return true
    }
}
