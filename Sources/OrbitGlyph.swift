import AppKit

// White original for the dark panel. AppKit tints the same vector mask
// automatically when it appears in the menu bar.
enum OrbitGlyph {
    private static var images=[CGFloat:NSImage]()
    static func image(size:CGFloat=18)->NSImage {
        if let image=images[size] {return image}
        let image=NSImage(size:NSSize(width:size,height:size),flipped:false) { rect in
            guard let c=NSGraphicsContext.current?.cgContext else {return false}
            c.saveGState()
            defer {c.restoreGState()}
            c.translateBy(x:rect.midX,y:rect.midY)
            c.scaleBy(x:rect.width/20,y:rect.height/20)
            c.rotate(by:0.36)
            c.setFillColor(NSColor.white.cgColor)
            // Lensed light bends around the top of the silhouette.
            c.move(to:CGPoint(x:-10,y:0))
            c.addCurve(to:CGPoint(x:-5.5,y:2.4),control1:CGPoint(x:-7.9,y:0.65),control2:CGPoint(x:-6.45,y:0.45))
            c.addCurve(to:CGPoint(x:5.7,y:2.1),control1:CGPoint(x:-3.24,y:7.8),control2:CGPoint(x:3.58,y:7.55))
            c.addCurve(to:CGPoint(x:10,y:0),control1:CGPoint(x:6.4,y:0.35),control2:CGPoint(x:8.45,y:0.5))
            c.addCurve(to:CGPoint(x:-10,y:0),control1:CGPoint(x:5.5,y:-3.3),control2:CGPoint(x:-6.6,y:-3.1))
            c.closePath()
            c.move(to:CGPoint(x:-4.3,y:-0.35))
            c.addCurve(to:CGPoint(x:4.3,y:-0.35),control1:CGPoint(x:-4.3,y:5.6),control2:CGPoint(x:4.3,y:5.6))
            c.addQuadCurve(to:CGPoint(x:-4.3,y:-0.35),control:CGPoint(x:0,y:-1))
            c.fillPath(using:.evenOdd)
            c.move(to:CGPoint(x:-5.6,y:-1.9))
            c.addCurve(to:CGPoint(x:5.6,y:-1.9),control1:CGPoint(x:-3.4,y:-7.7),control2:CGPoint(x:3.6,y:-7.7))
            c.addCurve(to:CGPoint(x:-5.6,y:-1.9),control1:CGPoint(x:2.8,y:-5.8),control2:CGPoint(x:-2.7,y:-5.3))
            c.fillPath()
            return true
        }
        image.isTemplate=true
        if images.count<5 {images[size]=image}
        return image
    }
}
