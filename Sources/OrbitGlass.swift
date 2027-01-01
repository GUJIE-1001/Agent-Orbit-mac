import AppKit

// Hosts stay below the drawing surface. Only the visible islands get a
// material, so the gap between the edge dock and its popover stays clear.
final class OrbitGlass {
    private var panes=[NSView]()
    var count:Int {panes.count}
    func remove() {
        panes.forEach{$0.removeFromSuperview()}
        panes.removeAll()
    }
    func install(in view:IslandView) {
        let p=view.controller.presentation
        guard p.mode != .notch,let parent=view.superview,!view.bounds.isEmpty,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {remove();return}
        var frames=[(view.bounds,view.glassRadius)]
        if view.edgeMini,!p.expanded {frames=[(view.bounds.insetBy(dx:0,dy:16),20)]}
        if view.edgeMini,p.expanded {
            let dock=p.dock
            frames=[(dock.rail,21),(dock.button,18)]
            if let selected=p.selection,let index=p.edgeCards.firstIndex(of:selected) {
                let info=EdgeSummary(view.controller,card:selected,extras:true)
                frames.append((dock.detail(at:index,height:info.cardHeight),19))
            }
        }
        while panes.count>frames.count {panes.removeLast().removeFromSuperview()}
        for (i,pair) in frames.enumerated() {
            let (rect,radius)=pair,frame=view.convert(rect,to:parent)
            if i>=panes.count {
                let pane:NSView
                if #available(macOS 26,*) {
                    let glass=NSGlassEffectView()
                    glass.style = .clear
                    glass.contentView=NSView()
                    pane=glass
                } else {
                    let fallback=NSVisualEffectView()
                    fallback.blendingMode = .behindWindow
                    fallback.material = .hudWindow
                    fallback.state = .active
                    fallback.alphaValue=0.72
                    pane=fallback
                }
                pane.appearance=NSAppearance(named:.darkAqua)
                pane.setAccessibilityElement(false)
                panes.append(pane)
            }
            let pane=panes[i]
            if pane.superview !== parent {parent.addSubview(pane,positioned:.below,relativeTo:view)}
            if #available(macOS 26,*),let glass=pane as? NSGlassEffectView {
                if glass.cornerRadius != radius {glass.cornerRadius=radius}
            } else if let effect=pane as? NSVisualEffectView,effect.frame.size != frame.size || effect.maskImage==nil {
                let side=radius*2+2
                let mask=NSImage(size:NSSize(width:side,height:side),flipped:false){ rect in
                    NSColor.white.setFill()
                    NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius).fill()
                    return true
                }
                mask.capInsets=NSEdgeInsets(top:radius,left:radius,bottom:radius,right:radius)
                mask.resizingMode = .stretch
                effect.maskImage=mask
            }
            if pane.frame != frame {pane.frame=frame}
        }
    }
}

extension IslandView {
    var glassRadius:CGFloat {
        if edgeMini {return 20}
        if controller.presentation.mode == .window {return 22}
        return page == .banner ? 19:25
    }
    // A flat, translucent scrim protects light text against bright windows.
    // The system itself renders refraction, blur and specular reflections.
    var glassInk:NSColor {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {return rgb(0x17202A)}
        return rgb(0x050D19,NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 0.86:0.68)
    }
}
