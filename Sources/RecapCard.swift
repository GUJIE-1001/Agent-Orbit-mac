import AppKit

// The preview and PNG use the same vector drawing, without snapshotting the
// application window, its backdrop, accessibility strings or private UI.
struct RecapCard {
    let summary:RecapSummary
    let theme:OrbitTheme
    let includeValue:Bool
    var art:RecapArt = .chart
    var includeAPI=false
    var projectCount:Int?
    var git:RecapGit?
    var size:NSSize {art == .chart ? NSSize(width:680,height:364):NSSize(width:540,height:960)}
    private var colors:(Int,Int,Int,Int,Int,Int) {
        switch theme {
        case .glass:return (0x233C51,0x0C1726,0xFFFFFF,0xC6D9E5,0x85DCCE,0x9DB9F2)
        case .light:return (0xF4F6FA,0xE2EAF9,0x111827,0x52637C,0x2563EB,0x498B91)
        case .dark:return (0x222326,0x111214,0xF4F5F7,0xB6BBC5,0xEE7852,0xCEAC67)
        case .warm:return (0xF5E3D6,0xDDF3DC,0x161A17,0x556551,0x357D34,0xC96324)
        }
    }
    func png(on canvas:IslandView)->Data? {
        autoreleasepool {
            let size=self.size
            guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width)*2,pixelsHigh:Int(size.height)*2,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
                let cg=NSGraphicsContext(bitmapImageRep:bitmap)?.cgContext else {return nil}
            NSGraphicsContext.saveGraphicsState()
            defer {NSGraphicsContext.restoreGraphicsState()}
            cg.translateBy(x:0,y:size.height*2);cg.scaleBy(x:2,y:-2)
            NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
            draw(on:canvas,box:NSRect(origin:.zero,size:size))
            return bitmap.representation(using:.png,properties:[:])
        }
    }
    func draw(on v:IslandView,box:NSRect) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        let scale=min(box.width/size.width,box.height/size.height)
        if art != .chart {drawPoster(on:v,box:box,scale:scale,cg:cg);return}
        let (a,b,ink,muted,primary,second)=colors
        let text=rgb(ink),sub=rgb(muted),accent=rgb(primary),alternate=rgb(second)
        let bg=NSColor.white.withAlphaComponent(theme.isLight ? 0.78:0.065)
        cg.saveGState()
        defer {cg.restoreGState()}
        cg.translateBy(x:box.midX-scale*340,y:box.midY-scale*182)
        cg.scaleBy(x:scale,y:scale)
        cg.addPath(OrbitGlass.continuousPath(r(0,0,680,364),radius:24));cg.clip()
        gradient(cg,[rgb(a),rgb(b)],[0,1],.zero,CGPoint(x:642,y:364))
        OrbitGlyph.image(size:34,color:theme.isLight ? rgb(0x111827):.white).draw(in:r(24,14,34,34),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        v.label("Agent Orbit",r(65,13,134,35),17,.semibold,text)
        let format=DateFormatter()
        format.locale=Locale(identifier:"en_US_POSIX");format.dateFormat="yyyy.MM.dd"
        let dates=summary.period.title+"    "+format.string(from:summary.start)+" – "+format.string(from:summary.end)
        v.label(dates,r(207,14,448,34),13,.medium,sub,.right,true)
        v.fill(r(24,59,632,0.75),sub.withAlphaComponent(0.30))
        v.label(tr("本机 Token 总量","Local tokens"),r(26,73,262,23),13,.semibold,sub)
        let amount=exact(summary.tokens)
        v.label(amount,r(24,96,349,56),amount.count>16 ? 25:amount.count>13 ? 32:41,.bold,text,.left,true)
        let metrics=[(tr("最长连续 · 天","Best streak · days"),summary.tokens==nil ? "—":String(summary.streak)),
                     (tr("缓存命中率","Cache hits"),summary.cache.percent)]
        for (i,pair) in metrics.enumerated() {
            let x:CGFloat=385+CGFloat(i)*141
            v.label(pair.0,r(x,73,130,23),13,.semibold,sub)
            v.label(pair.1,r(x,98,130,50),28,.semibold,i==0 ? text:accent,.left,true)
        }
        let left=r(24,166,337,151),right=r(375,166,281,151)
        v.fill(left,bg,16);v.fill(right,bg,16)
        let active=summary.tokens==nil ? "—":String(summary.activeDays)
        v.label(tr("活跃天数","Active days")+"   "+active,r(40,176,168,24),13,.semibold,text)
        // A leap year starting Sunday touches 54 Monday-based weeks.
        // Compress only longer histories, keeping each column week-aligned.
        let days=summary.days,offset=summary.mondayOffset
        let slots=days.count+offset,capacity=54*7
        let group=max(1,(slots+capacity-1)/capacity)
        var items=[Int?](repeating:nil,count:(slots+group-1)/group)
        for (i,n) in days.enumerated() {
            guard let n else {continue}
            let index=(i+offset)/group
            items[index]=(items[index] ?? 0)+n
        }
        // Short periods use Monday–Sunday rows, including a partial week.
        // Outside-period cells stay blank. Missing days retain a neutral tile.
        let short=days.count<=31,weeks=max(1,(items.count+6)/7)
        let rows=short ? weeks:7,columns=short ? 7:weeks
        let width:CGFloat=305/CGFloat(columns),height=min(42,91/CGFloat(rows))
        let top=209+(91-height*CGFloat(rows))/2
        let peak=Double(max(1,items.compactMap{$0}.max() ?? 1))
        v.label(group==1 ? tr("每日","Daily"):tr("每格 \(group) 天","\(group) days / cell"),r(209,176,136,24),11,.medium,sub,.right)
        for (i,n) in items.enumerated() where i>=offset/group {
            let x=short ? i%7:i/7,y=short ? i/7:i%7
            let cell=r(40+CGFloat(x)*width,top+CGFloat(y)*height,width,height).insetBy(dx:min(1.5,width*0.13),dy:1.4)
            let alpha=n.map{0.20+0.80*sqrt(Double($0)/peak)}
            let color=alpha.map{accent.withAlphaComponent($0)} ?? sub.withAlphaComponent(0.09)
            v.fill(cell,color,min(4,cell.width/4))
        }
        v.label(tr("服务分布","Service mix"),r(391,176,242,24),13,.semibold,text)
        if summary.services.isEmpty {v.label("—",r(391,204,242,20),12,.medium,sub)}
        for (i,item) in summary.services.prefix(3).enumerated() {
            let y=204+CGFloat(i)*33
            let share=Double(item.tokens)/Double(max(1,summary.tokens ?? 1))
            v.label(item.card.name,r(391,y,177,20),12,.medium,text)
            v.label(String(format:"%.1f%%",share*100),r(570,y,70,20),12,.medium,sub,.right,true)
            v.fill(r(391,y+22,249,4),sub.withAlphaComponent(0.14),2)
            v.fill(r(391,y+22,249*share,4),i==0 ? accent:alternate.withAlphaComponent(i==1 ? 1:0.68),2)
        }
        logos(on:v,x:26,y:326,side:24)
        if includeAPI {
            v.label(tr("API 价格  ","API price  ")+ModelPricing.money(summary.dollars),r(180,325,238,26),13,.semibold,text)
        }
        let footer:String
        if includeValue,let multiple=summary.multiple {
            let ratio=multiple<0.01 ? "<0.01×":String(format:"%.2f×",multiple)
            footer=tr("API 价格 / 月费  ","API price / fee  ")+ratio
        } else {footer=tr("星轨  /  用量战报","USAGE RECAP")}
        v.label(footer,r(428,325,226,26),12,.semibold,accent,.right)
    }
}
