import AppKit

enum RecapArt:String,CaseIterable {
    case gpt,claude,gemini,kimi,deepseek,grok,qwen,cube,doubao,minimax,yuanbao,meta,glm,chart
    var name:String {
        switch self {
        case .gpt:return "GPT"
        case .claude:return "Claude"
        case .gemini:return "Gemini"
        case .kimi:return "Kimi"
        case .deepseek:return "DeepSeek"
        case .grok:return "Grok"
        case .qwen:return tr("千问","Qwen")
        case .cube:return tr("文心","ERNIE")
        case .doubao:return tr("豆包","Doubao")
        case .minimax:return "MiniMax"
        case .yuanbao:return tr("元宝","Yuanbao")
        case .meta:return "Meta"
        case .glm:return "GLM"
        case .chart:return tr("图表","Chart")
        }
    }
    // Title lockups follow the negative space of each illustration.
    var layout:(String,String,CGFloat,CGFloat,CGFloat,Int,Int) {
        switch self {
        case .gpt:return ("CHAT","GPT",15,141,140,0x765799,0x181228)
        case .claude:return ("CLA","UDE",36,129,130,0xA64A1D,0x281710)
        case .gemini:return ("GEM","INI",28,138,119,0x7244BE,0x16132C)
        case .kimi:return ("KI","MI",43,150,119,0x5F5E9A,0x131830)
        case .deepseek:return ("DEEP","SEEK",29,131,129,0x2353A3,0x071637)
        case .grok:return ("GR","OK",31,132,126,0x981332,0x200D18)
        case .qwen:return ("QW","EN",23,138,130,0x4055A0,0x131936)
        case .cube:return ("ER","NIE",26,137,129,0x354FA9,0x14142A)
        case .doubao:return ("DOU","BAO",21,135,137,0x5C40AA,0x120D37)
        case .minimax:return ("MINI","MAX",28,134,115,0xCF4F36,0x351523)
        case .yuanbao:return ("YUAN","BAO",18,109,138,0x9C252B,0x101C2B)
        case .meta:return ("ME","TA",30,139,119,0x3663B2,0x17223E)
        case .glm:return ("GLM","Z.AI",26,139,123,0x42477C,0x10101F)
        case .chart:return ("","",0,0,0,0,0)
        }
    }
    // One resident image at a time, independent of how many cards were viewed.
    private static let cache:NSCache<NSString,NSImage> = {
        let c=NSCache<NSString,NSImage>();c.countLimit=1;return c
    }()
    var image:NSImage? {
        guard self != .chart else {return nil}
        let key="recap-"+rawValue
        if let image=Self.cache.object(forKey:key as NSString) {return image}
        guard let url=Bundle.main.url(forResource:key,withExtension:"jpg"),let image=NSImage(contentsOf:url) else {return nil}
        Self.cache.setObject(image,forKey:key as NSString)
        return image
    }
    static func releaseImages(){cache.removeAllObjects()}
}

extension RecapCard {
    func logos(on v:IslandView,x:CGFloat,y:CGFloat,side:CGFloat) {
        for (i,name) in summary.logoNames.enumerated() {
            let frame=r(x+CGFloat(i)*(side+5),y,side,side)
            v.fill(frame,.white.withAlphaComponent(0.94),side/2)
            OrbitGlyph.bundledIcon(named:name,darkInk:true)?.draw(in:frame.insetBy(dx:side*0.16,dy:side*0.16),
                from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
    }

    private func title(_ line:String,x:CGFloat,y:CGFloat,width:CGFloat,color:NSColor) {
        let font=NSFont(name:"Didot-Bold",size:64) ?? NSFont(name:"TimesNewRomanPS-BoldMT",size:64) ?? .boldSystemFont(ofSize:64)
        let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color,.kern:-4.0]
        let measure=(line as NSString).size(withAttributes:attrs)
        guard let cg=NSGraphicsContext.current?.cgContext,measure.width>0 else {return}
        cg.saveGState();defer {cg.restoreGState()}
        cg.translateBy(x:x,y:y)
        cg.scaleBy(x:width/(measure.width+4),y:1.04)
        (line as NSString).draw(at:.zero,withAttributes:attrs)
    }
    func drawPoster(on v:IslandView,box:NSRect,scale:CGFloat,cg:CGContext) {
        let (first,last,x,y,width,tint,shade)=art.layout
        cg.saveGState();defer {cg.restoreGState()}
        cg.translateBy(x:box.midX-scale*270,y:box.midY-scale*480)
        cg.scaleBy(x:scale,y:scale)
        let frame=r(0,0,540,960)
        cg.clip(to:frame)
        cg.interpolationQuality = .high
        art.image?.draw(in:frame,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        let accent=rgb(tint),dark=rgb(shade),light=NSColor.white.withAlphaComponent(0.86)
        title(first,x:x,y:y,width:width,color:rgb(0x15111A))
        title(last,x:x,y:y+48,width:width,color:accent)
        v.fill(r(x+2,y+120,width-5,1.2),accent)
        v.label(summary.period.title+tr(" · 战报"," · RECAP"),r(x,y+126,width,21),13,.semibold,dark,.center)

        gradient(cg,[dark.withAlphaComponent(0),dark.withAlphaComponent(0.82),dark.withAlphaComponent(0.98)],
                 [0,0.50,1],CGPoint(x:0,y:615),CGPoint(x:0,y:960))
        let date=DateFormatter()
        date.locale=Locale(identifier:"en_US_POSIX");date.dateFormat="yyyy.MM.dd"
        let dates=date.string(from:summary.start)+"  —  "+date.string(from:summary.end)
        v.label("T O K E N S",r(30,718,170,23),15,.bold,.white)
        v.label(dates,r(188,718,322,23),14,.medium,light,.right,true)
        let amount=exact(summary.tokens)
        v.label(amount,r(27,741,487,65),min(55,765/CGFloat(max(1,amount.count))),.bold,.white,.left,true)
        v.fill(r(30,811,480,0.8),light.withAlphaComponent(0.42))
        var metrics=[(tr("活跃天数","Active days"),String(summary.activeDays)),
                     (tr("最长连续","Best streak"),String(summary.streak)+tr(" 天","d"))]
        if let n=projectCount,n>0 {metrics.append((tr("参与项目","Projects"),String(n)))}
        if includeAPI {metrics.append((tr("API 价格","API price"),ModelPricing.money(summary.dollars)))}
        let step=482/CGFloat(metrics.count)
        for (i,metric) in metrics.enumerated() {
            let left=30+step*CGFloat(i)
            v.label(metric.0,r(left,820,step-4,21),13,.medium,light)
            let points=min(24,(step-5)/CGFloat(max(1,metric.1.count))*1.56)
            v.label(metric.1,r(left,842,step-4,33),points,.bold,.white,.left,true)
        }
        let line=gitLine
        if !line.isEmpty {
            v.label(line,r(30,879,482,23),line.count>55 ? 11:13,.medium,light)
            if includeValue,let multiple=summary.multiple {
                v.label(tr("月费 ","Fee ")+String(format:"%.2f×",multiple),r(200,918,171,30),14,.medium,.white,.center)
            }
        }
        else if includeValue,let multiple=summary.multiple {
            v.label(tr("API 价格 / 月费  ","API price / monthly fees  ")+String(format:"%.2f×",multiple),
                    r(30,879,482,23),15,.semibold,.white)
        }
        v.fill(r(30,910,480,0.8),light.withAlphaComponent(0.32))
        logos(on:v,x:30,y:919,side:28)
        OrbitGlyph.image(size:22,color:.white).draw(in:r(383,922,22,22),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        v.label("Agent Orbit",r(408,918,102,30),17,.semibold,.white,.right)
    }
    var gitLine:String {
        guard let git else {return ""}
        var fields=[String]()
        if let n=git.created {fields.append(tr("新建仓库 \(n)","\(n) new repos"))}
        if let n=git.commits,let count=git.repos {
            fields.append(tr("GitHub 提交 \(n) 次 · \(count) 个仓库","GitHub · \(n) commits in \(count) repos"))
        }
        return fields.isEmpty ? "":tr("本机","Local")+(git.partial ? tr("部分"," sample"):"")+"  /  "+fields.joined(separator:"   ·   ")
    }
}
