import AppKit

// White original for the dark panel. AppKit tints the same vector mask
// automatically when it appears in the menu bar.
enum OrbitGlyph {
    private static var images=[String:NSImage]()
    static func image(size:CGFloat=18,color:NSColor?=nil)->NSImage {
        let tone:String
        if let color {
            let b=color.usingColorSpace(.sRGB)?.brightnessComponent ?? 1
            tone=b<0.5 ? "d":"w"
        } else {tone="t"}
        let key="\(Int(size*2)):"+tone
        if let image=images[key] {return image}
        let fill=color ?? .white
        let image=NSImage(size:NSSize(width:size,height:size),flipped:false) { rect in
            guard let c=NSGraphicsContext.current?.cgContext else {return false}
            c.saveGState()
            defer {c.restoreGState()}
            c.translateBy(x:rect.midX,y:rect.midY)
            c.scaleBy(x:rect.width/20,y:rect.height/20)
            c.rotate(by:0.36)
            c.setFillColor(fill.cgColor)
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
        image.isTemplate = color == nil
        if images.count<16 {images[key]=image}
        return image
    }

    private static var cachedAntigravity:NSImage?
    private static var cachedMenuIcons=[String:NSImage]()
    private static var cachedBundled=[String:NSImage]()
    private static var cachedDarkBundled=[String:NSImage]()
    private static let monochromeNames:Set<String>=["openai-white","grok","kimi","cursor","copilot","opencode","hermes"]

    static func bundledIcon(named name:String,darkInk:Bool=false)->NSImage? {
        if darkInk && monochromeNames.contains(name) {
            if let cached=cachedDarkBundled[name] {return cached}
            guard let base=bundledIcon(named:name,darkInk:false) else {return nil}
            let sz=base.size.width>0 ? base.size:NSSize(width:64,height:64)
            let tinted=NSImage(size:sz,flipped:false) { rect in
                guard let cg=NSGraphicsContext.current?.cgContext,
                      let mask=base.cgImage(forProposedRect:nil,context:nil,hints:nil) else {return false}
                cg.clip(to:rect,mask:mask)
                cg.setFillColor(NSColor(srgbRed:15.0/255,green:23.0/255,blue:42.0/255,alpha:1).cgColor)
                cg.fill(rect)
                return true
            }
            cachedDarkBundled[name]=tinted
            return tinted
        }
        if let cached=cachedBundled[name] {return cached}
        guard let u=Bundle.main.url(forResource:name,withExtension:"png"),
              let im=NSImage(contentsOf:u) else {return nil}
        cachedBundled[name]=im
        return im
    }

    static func providerImage(for id:ProviderID,size:CGFloat=64)->NSImage? {
        bundledIcon(named:id.rawValue)
    }

    static func antigravityImage()->NSImage {
        if let cached=cachedAntigravity {return cached}
        if let im=bundledIcon(named:"antigravity") {
            cachedAntigravity=im;return im
        }
        if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:Agent.gemini.bundle) {
            let base="Contents/Resources/AntigravityLogo.bundle/Assets.xcassets/logo_antigravity_color.imageset/"
            for name in ["logo_antigravity_color_3x.png","logo_antigravity_color_2x.png"] {
                if let im=NSImage(contentsOf:app.appendingPathComponent(base+name)) {
                    cachedAntigravity=im;return im
                }
            }
        }
        let fallback=image(size:64)
        cachedAntigravity=fallback
        return fallback
    }

    static func antigravityCGImage()->CGImage? {
        antigravityImage().cgImage(forProposedRect:nil,context:nil,hints:nil)
    }

    private static var cachedCollapse:NSImage?
    static func menuCollapseImage(size:CGFloat=18)->NSImage {
        if let cached=cachedCollapse {return cached}
        let conf=NSImage.SymbolConfiguration(pointSize:13,weight:.semibold)
        let sym=NSImage(systemSymbolName:"chevron.up",accessibilityDescription:"Close")?.withSymbolConfiguration(conf)
        let rendered=NSImage(size:NSSize(width:size,height:size),flipped:false) { rect in
            guard let sym else {return false}
            let w=sym.size.width,h=sym.size.height
            sym.draw(in:NSRect(x:(rect.width-w)/2,y:(rect.height-h)/2,width:w,height:h),
                     from:.zero,operation:.sourceOver,fraction:1)
            return true
        }
        rendered.isTemplate=true
        cachedCollapse=rendered
        return rendered
    }

    static func menuImage(for card:ServiceCard?,size:CGFloat=18)->NSImage {
        guard let card else {return image(size:size)}
        if let cached=cachedMenuIcons[card.key] {return cached}
        let source:NSImage?
        let template:Bool
        switch card {
        case .native(.openAI):
            source=bundledIcon(named:"openai-white")
            template=true
        case .native(.antigravity):
            source=antigravityImage()
            template=false
        case .native(let a):
            source=bundledIcon(named:a.rawValue.lowercased())
            template=false
        case .provider(let id):
            source=bundledIcon(named:id.rawValue)
            template=[.grok,.kimi,.cursor,.copilot,.opencode,.hermes].contains(id)
        }
        guard let source else {return image(size:size)}
        let inset:CGFloat=1
        let rendered=NSImage(size:NSSize(width:size,height:size),flipped:false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(in:rect.insetBy(dx:inset,dy:inset),from:.zero,operation:.sourceOver,fraction:1)
            return true
        }
        rendered.isTemplate=template
        cachedMenuIcons[card.key]=rendered
        return rendered
    }
}
