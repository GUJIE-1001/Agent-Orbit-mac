import AppKit

enum Page {case mini, desk, preferences, banner}
enum Notice {
    case finished(ResultEvent)
    case low(Agent,WindowLimit)
    case ready(Agent,String)
    case over(Int)
}
final class IslandView:NSView {
    unowned let controller: Controller
    private var targets=[(NSRect,()->Void)]()
    private var icons=[String:NSImage]()
    private var drawnPage:Page?
    private var clockBoxes=[(NSRect,Date)]()
    private var clocks=[CALayer]()
    private var w:CGFloat {bounds.width}
    private var h:CGFloat {bounds.height}
    private var top:CGFloat {controller.top}
    private var wing:CGFloat {(w-controller.cutout)/2}
    private var glass:Bool {controller.glass}
    private var text:NSColor {glass ? rgb(0x102545):rgb(0xF5F6F9)}
    private var sub:NSColor {glass ? rgb(0x364E70):rgb(0xAFB6C5)}
    private var line:NSColor {glass ? .white.withAlphaComponent(0.65):rgb(0x292B32)}
    private var track:NSColor {glass ? rgb(0x8197BB,0.28):rgb(0x33353D)}
    private var mint:NSColor {glass ? rgb(0x008870):rgb(0x8FF2C9)}
    private var blue:NSColor {glass ? rgb(0x087CFF):rgb(0x86ABFF)}
    private var gold:NSColor {glass ? rgb(0xB94A00):rgb(0xFFBD48)}
    private var wash:NSColor {glass ? .white.withAlphaComponent(0.42):.white.withAlphaComponent(0.075)}
    private var graph:CGFloat {glass ? 211:197}
    private var snapshot:Snapshot {controller.data}
    private var focus: Agent {controller.focus}
    var radius:CGFloat {controller.page == .mini ? 13:controller.page == .banner ? 21:26}
    override var isFlipped: Bool {true}
    override var acceptsFirstResponder: Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    init(_ c:Controller) {
        controller=c
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder:NSCoder){fatalError()}
    override func accessibilityPerformPress()->Bool {controller.toggle();return true}
    override func mouseDown(with event:NSEvent) {
        click(convert(event.locationInWindow,from:nil))
    }
    func click(_ p:CGPoint) {
        if drawnPage != controller.page || targets.isEmpty {updateLayer()}
        for (r,action) in targets.reversed() where r.contains(p) {action();return}
    }
    override func rightMouseDown(with event:NSEvent) {controller.show(.preferences)}
    override func scrollWheel(with event:NSEvent) {
        guard controller.page == .desk, abs(event.scrollingDeltaY)>0 else {return}
        controller.move(event.scrollingDeltaY<0 ? 1:-1)
    }
    override func resetCursorRects() {
        for (rect,_) in targets {addCursorRect(rect,cursor:.pointingHand)}
    }
    private func tap(_ r:NSRect,_ f:@escaping ()->Void){targets.append((r,f))}
    private func rgb(_ hex:Int,_ alpha:CGFloat=1)->NSColor {
        NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:alpha)
    }
    private func r(_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat)->NSRect{NSRect(x:x,y:y,width:max(0,a),height:b)}
    private func fill(_ rect:NSRect,_ color:NSColor,_ rad:CGFloat=0,_ edge:NSColor?=nil) {
        let p=NSBezierPath(roundedRect:rect,xRadius:rad,yRadius:rad)
        color.setFill();p.fill()
        if let edge=edge {edge.setStroke();p.lineWidth=1;p.stroke()}
    }
    private func grad(_ rect:NSRect,_ a:NSColor,_ b:NSColor,_ radius:CGFloat) {
        NSGradient(starting:a,ending:b)?.draw(in:NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius),angle:90)
    }
    @discardableResult private func label(_ value:String,_ rect:NSRect,_ size:CGFloat,_ weight:NSFont.Weight = .regular,_ color:NSColor?=nil,_ align:NSTextAlignment = .left,_ digits:Bool=false) -> CGFloat {
        let font=digits ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight):NSFont.systemFont(ofSize:size,weight:weight)
        let p=NSMutableParagraphStyle()
        p.alignment=align
        p.lineBreakMode = .byTruncatingTail
        let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color ?? text,.paragraphStyle:p]
        let measure=(value as NSString).size(withAttributes:attrs)
        let box=r(rect.minX,(rect.midY-measure.height/2).rounded(.down),rect.width,ceil(measure.height)+2)
        (value as NSString).draw(in:box,withAttributes:attrs)
        return min(measure.width,rect.width)
    }
    private func symbol(_ name:String,_ box:NSRect,_ color:NSColor,_ size:CGFloat=15,_ weight:NSFont.Weight = .medium) {
        if name=="checkmark.circle.fill" || name=="exclamationmark.circle.fill" {
            let d=min(box.width,min(box.height,size+1))
            let disc=r(box.midX-d/2,box.midY-d/2,d,d)
            fill(disc,color,d/2)
            let ink:NSColor=glass ? .white:rgb(0x102326)
            if name=="exclamationmark.circle.fill" {
                label("!",disc,d*0.76,.bold,ink,.center)
            } else {
                let path=NSBezierPath()
                path.move(to:.init(x:disc.minX+d*0.265,y:disc.minY+d*0.50))
                path.line(to:.init(x:disc.minX+d*0.435,y:disc.minY+d*0.67))
                path.line(to:.init(x:disc.minX+d*0.745,y:disc.minY+d*0.34))
                path.lineWidth=1.45;path.lineCapStyle = .round;path.lineJoinStyle = .round
                ink.setStroke();path.stroke()
            }
            return
        }
        let conf=NSImage.SymbolConfiguration(pointSize:size,weight:weight).applying(.init(paletteColors:[color]))
        guard let im=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(conf) else {return}
        let scale=min(1,min(box.width/im.size.width,box.height/im.size.height))
        let a=im.size.width*scale,b=im.size.height*scale
        im.draw(in:r(box.midX-a/2,box.midY-b/2,a,b),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    private func logo(_ a:Agent,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ codex:Bool=false) {
        let rect=r(x,y,size,size)
        if codex {
            grad(rect,rgb(0x54ADFF),rgb(0x305AFF),size*0.27)
            let path=NSBezierPath()
            path.lineWidth=max(1.35,size*0.062)
            path.lineCapStyle = .round;path.lineJoinStyle = .round
            func pt(_ a:CGFloat,_ b:CGFloat)->NSPoint{NSPoint(x:x+a*size,y:y+b*size)}
            path.move(to:pt(0.25,0.29));path.line(to:pt(0.42,0.47));path.line(to:pt(0.25,0.64))
            path.move(to:pt(0.48,0.71));path.line(to:pt(0.74,0.71))
            NSColor.white.setStroke();path.stroke()
            return
        }
        let name=a == .openAI ? (glass ? "openai":"openai-white") : a.rawValue.lowercased()
        if icons[name]==nil,let u=Bundle.main.url(forResource:name,withExtension:"png") {icons[name]=NSImage(contentsOf:u)}
        if let im=icons[name] {
            im.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
        } else {label(String(a.rawValue.prefix(1)),rect,size*0.7,.bold,text,.center)}
    }
    private func strip(_ rect:NSRect,_ value:Double,_ tint:NSColor) {
        fill(rect,track,rect.height/2)
        if value>0 {
            let width=min(rect.width,max(rect.height,rect.width*CGFloat(value)))
            fill(r(rect.minX,rect.minY,width,rect.height),tint,rect.height/2)
        }
    }
    private func badge(_ title:String,_ x:CGFloat,_ mid:CGFloat,_ color:NSColor?=nil,_ font:CGFloat=11) {
        let width=(title as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:font,weight:.medium)]).width+14
        let rect=r(x,mid-font/2-4,width,font+8)
        fill(rect,glass ? rgb(0x417ACB,0.13):.white.withAlphaComponent(0.125),5)
        label(title,rect,font,.medium,color ?? text,.center)
    }
    private func button(_ title:String,_ rect:NSRect,warning:Bool=false) {
        if warning {fill(rect,glass ? .white.withAlphaComponent(0.80):rgb(0x332615),10)}
        else {grad(rect,glass ? rgb(0x319FFF):rgb(0x877BE4),glass ? rgb(0x1061EF):rgb(0x5950BC),10)}
        label(title,rect,13,.semibold,warning ? gold:.white,.center)
    }
    // Keep Core Animation to a single current image. An explicit bitmap avoids
    // retaining a GPU drawing pipeline and its texture pool on an idle menu utility.
    override var wantsUpdateLayer:Bool {true}
    override func updateLayer() {
        guard let layer=layer else {return}
        autoreleasepool {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contentsScale=window?.backingScaleFactor ?? 2
            layer.contents=surface(separateTimers:true)?.cgImage
            updateClocks()
            CATransaction.commit()
        }
    }
    func updateClocks() {
        guard let parent=layer else {return}
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while clocks.count>clockBoxes.count {clocks.removeLast().removeFromSuperlayer()}
        for (i,pair) in clockBoxes.enumerated() {
            let (rect,start)=pair
            if clocks.count<=i {let item=CALayer();parent.addSublayer(item);clocks.append(item)}
            let item=clocks[i]
            item.frame=convertToLayer(rect)
            item.contentsScale=parent.contentsScale
            item.contents=bitmap(rect.size) {
                self.label(elapsed(-start.timeIntervalSinceNow),NSRect(origin:.zero,size:rect.size),13,.regular,self.sub,.right,true)
            }?.cgImage
        }
        CATransaction.commit()
    }
    func surface(separateTimers:Bool=false) -> NSBitmapImageRep? {
        clockBoxes.removeAll(keepingCapacity:true)
        drawnPage=controller.page
        return bitmap(bounds.size) {
            self.paint()
            if !separateTimers {
                for (rect,start) in self.clockBoxes {
                    self.label(elapsed(-start.timeIntervalSinceNow),rect,13,.regular,self.sub,.right,true)
                }
            }
        }
    }
    private func bitmap(_ size:NSSize,_ content:()->Void) -> NSBitmapImageRep? {
        let scale=window?.backingScaleFactor ?? 2
        let width=Int(size.width*scale),height=Int(size.height*scale)
        guard width>0,height>0,let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let g=NSGraphicsContext(bitmapImageRep:rep) else {return nil}
        NSGraphicsContext.saveGraphicsState()
        let cg=g.cgContext
        cg.translateBy(x:0,y:CGFloat(height))
        cg.scaleBy(x:scale,y:-scale)
        NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
        content()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    private func paint() {
        guard let ctx=NSGraphicsContext.current?.cgContext else {return}
        targets.removeAll(keepingCapacity:true)
        ctx.saveGState()
        ctx.clear(bounds)
        let path=NSBezierPath(roundedRect:r(0,-radius,w,h+radius),xRadius:radius,yRadius:radius)
        path.addClip()
        if glass {
            grad(bounds,rgb(0xDCF0FF,0.62),rgb(0xBBD1F6,0.78),0)
            NSColor.white.withAlphaComponent(0.72).setStroke();path.lineWidth=2;path.stroke()
        } else if controller.page == .mini {fill(bounds,.black)}
        else {
            let stop=controller.page == .banner ? 0.30:0.11
            NSGradient(colors:[.black,.black,rgb(0x0C0D10),rgb(controller.page == .banner ? 0x171820:0x0B0C10)],atLocations:[0,stop,0.78,1],colorSpace:.sRGB)?.draw(in:bounds,angle:90)
        }
        switch controller.page {
        case .mini:mini()
        case .desk:desk()
        case .preferences:settings()
        case .banner:banner()
        }
        if controller.cutout>0 {
            fill(r(wing,-10,controller.cutout,top+10),.black,10)
        }
        ctx.restoreGState()
    }
    private func mini() {
        let a=focus, q=snapshot.quota(a), info=q?.first ?? q?.second
        logo(a,wing/2-25,top/2-8,16)
        let right=r(w-wing+2,0,wing-6,top)
        if let limit=info {
            let weekly=q?.first == nil
            label((weekly ? "周":"")+"\(limit.left)%",r(wing/2-5,0,42,top),weekly ? 11:14,.semibold,limit.left<=10 ? gold:text)
            label(shortRemaining(limit.reset),right,12.5,.medium,text,.center)
        } else {
            let count=controller.jobs.filter{$0.agent==a}.count
            let over=a == .gemini && snapshot.overview(a).contains("模式超限")
            label(over ? "超限":"—",r(wing/2-3,0,34,top),13,.semibold,over ? gold:text)
            label(count>0 ? "\(count) 进行中":"查看用量",right,12,.medium,text,.center)
        }
        tap(bounds){[unowned self] in controller.show(.desk)}
    }
    private func header(_ prefs:Bool) {
        let a=r(0,0,wing+1,top+5), b=r(w-wing,0,wing,top+5)
        if prefs {
            symbol("chevron.left",r(13,0,12,top+4),text,11)
            label("设置",r(29,0,52,top+5),13,.medium)
            label("完成",r(w-79,0,62,top+5),13.5,.semibold,mint,.right)
            tap(b){[unowned self] in controller.show(.desk)}
        } else {
            label("Agent Island",r(14,0,wing-18,top+5),12.5,.semibold)
            symbol(controller.loading ? "ellipsis":"arrow.clockwise",r(w-79,1,29,top+4),sub,13)
            symbol("gearshape",r(w-45,1,31,top+4),sub,15)
            tap(r(w-84,0,38,top+6)){[unowned self] in controller.refreshFocus()}
            tap(r(w-46,0,46,top+6)){[unowned self] in controller.show(.preferences)}
        }
        tap(a){[unowned self] in controller.show(prefs ? .desk:.mini)}
        fill(r(28,top+5,w-56,1),line)
    }
    private func dial(_ x:CGFloat,_ y:CGFloat,_ limit:WindowLimit?,_ title:String,_ tint:NSColor) {
        let rect=r(x-54,y-54,108,108)
        let base=NSBezierPath(ovalIn:rect)
        NSColor.white.withAlphaComponent(0.72).setStroke();base.lineWidth=8.5;base.stroke()
        if let t=limit, t.left>0 {
            let p=NSBezierPath()
            p.appendArc(withCenter:NSPoint(x:x,y:y),radius:54,startAngle:-90,endAngle:-90+CGFloat(t.left)*3.6,clockwise:false)
            (t.left<=10 ? gold:tint).setStroke();p.lineCapStyle = .round;p.lineWidth=8.5;p.stroke()
        }
        label(limit.map{"\($0.left)%"} ?? "—",r(x-51,y-29,102,40),29,.bold,text,.center)
        label(title+"剩余",r(x-50,y+9,100,21),12,.medium,sub,.center)
        label(limit.map{resetLabel($0)} ?? "暂无数据",r(x-80,y+65,160,24),focus == .gemini ? 11.5:13,.medium,sub,.center)
    }
    private func resetLabel(_ limit:WindowLimit)->String {
        guard focus == .gemini else {return shortRemaining(limit.reset)+" 后重置"}
        let day=Calendar.current.dateComponents([.month,.day],from:limit.reset)
        let prefix=limit.minutes==10080 ? "\(day.month!)/\(day.day!) ":""
        return shortRemaining(limit.reset)+" · "+prefix+hm(limit.reset)
    }
    private func hero(_ y:CGFloat) {
        let a=focus
        let q=snapshot.quota(a)
        logo(a,41,y+18,25)
        let length=label(a.rawValue,r(75,y+15,120,31),19,.semibold)
        badge(q?.plan ?? a.plan,85+length,y+30, nil,11.5)
        let at=q?.date ?? (a == .gemini ? snapshot.geminiSample:snapshot.claudeSample)
        let stamp=at.map{Calendar.current.isDateInToday($0) ? hm($0):"较早"} ?? ""
        let src=a == .gemini && q?.valid == true && !controller.hasUsageWindow ? "缓存":"更新"
        var detail=controller.loading && a == .openAI ? "更新中…" : (controller.refreshError && a == .openAI ? "查询失败 · 缓存":src+"  "+stamp)
        if a == .gemini {
            if let hint=controller.geminiHint {detail=hint}
            else if controller.sync.enabled && controller.sync.querying && controller.sync.lastReason == .manual {detail="正在同步…"}
            else if controller.sync.enabled,let error=controller.sync.error,!controller.hasUsageWindow {detail=error.description}
            else if q?.live == true {detail=(controller.sync.connected && controller.sync.enabled ? "Chrome  ":"缓存  ")+stamp}
        }
        if a == .claude && q == nil {detail="查看用量  ↗"}
        label(detail,r(w-181,y+17,137,26),11.5,.medium,sub,.right)
        tap(r(30,y+7,w-60,45)){a.usage()}
        if let q=q,q.valid {
            let p=q.first,s=q.second
            if glass {
                dial(w/2-90,y+112,p,p?.label ?? "5 小时",blue)
                dial(w/2+90,y+112,s,s?.label ?? "本周",rgb(0x00BCA6))
            } else {
                let fraction=p.map{"\($0.left)%"} ?? "—"
                let n=label(fraction,r(40,y+51,120,60),38,.bold,p?.left ?? 100 <= 10 ? gold:text)
                label((p?.label ?? "5 小时")+"剩余",r(51+n,y+62,98,36),13.5,.medium,sub)
                label(p.map{resetLabel($0)} ?? "待同步",r(w-174,y+62,131,36),a == .gemini ? 12:13,.medium,sub,.right)
                strip(r(42,y+112,w-84,8.5),Double(p?.left ?? 0)/100,(p?.left ?? 100)<=10 ? gold:mint)
                label((s?.label ?? "本周")+"剩余",r(42,y+134,69,28),13.5,.medium,sub)
                label(s.map{"\($0.left)%"} ?? "—",r(108,y+134,69,28),16,.semibold,(s?.left ?? 100)<=10 ? gold:text)
                label(s.map{resetLabel($0)} ?? "待同步",r(w-187,y+134,144,28),a == .gemini ? 11.5:13,.medium,sub,.right)
                strip(r(42,y+169,w-84,5),Double(s?.left ?? 0)/100,(s?.left ?? 100)<=10 ? gold:rgb(0xE2E6EF))
            }
        } else {
            let hint=snapshot.overview(a)
            let title=hint == "查看用量" ? "暂无可读额度":hint
            label(title,r(42,y+58,w-84,40),24,.semibold)
            let message=a == .gemini ? (controller.sync.enabled ? "请在 Chrome 登录同一 Gemini 账号后点刷新。":"打开 Gemini 的「设置 → 用量限额」同步。") :
                (a == .claude ? "此账号暂未提供可读取的用量百分比。":"点击右上角刷新，或打开官方用量页面。")
            label(message,r(42,y+98,w-84,25),13,.regular,sub)
            let b=r(42,y+138,114,34)
            fill(b,wash,10)
            label("查看用量  ↗",b,13,.semibold,glass ? blue:mint,.center)
            tap(b){a.usage()}
            let app=r(w-154,y+138,112,34)
            label("打开 "+a.rawValue,app,13,.medium,sub,.right)
            tap(app){a.openApp()}
        }
    }
    private func desk() {
        header(false)
        hero(top+6)
        var y=top+6+graph
        for a in Agent.allCases where a != focus {
            fill(r(42,y,w-84,1),line)
            logo(a,42,y+11,22)
            let n=label(a.rawValue,r(73,y+7,105,30),15,.semibold)
            badge(snapshot.quota(a)?.plan ?? a.plan,81+n,y+22,nil,10)
            let value=snapshot.overview(a)
            label(value,r(w-222,y+7,162,30),12.5,.medium,sub,.right)
            symbol("chevron.right",r(w-55,y+12,13,20),sub,10)
            tap(r(30,y,w-60,44)){[unowned self] in controller.changeFocus(a)}
            y+=44
        }
        fill(r(42,y,w-84,1),line)
        y+=12
        if let m=controller.memory {
            let press=m.pressure == 4 ? rgb(0xF35F57):m.pressure == 2 ? gold:mint
            symbol("memorychip",r(40,y,23,26),sub,14)
            label("系统内存",r(69,y,66,26),13.5,.semibold)
            if !m.state.isEmpty {
                fill(r(137,y+10,6,6),press,3)
                label(m.state,r(148,y,48,26),11.5,.medium,sub)
            }
            label(m.value,r(w-190,y,148,26),14,.semibold,text,.right,true)
            strip(r(42,y+33,w-84,5),m.used/m.total,glass ? blue:rgb(0x9FBFFF))
            if controller.detail {
                let info=String(format:"联动内存 %.1f GB     已压缩 %.1f GB",m.wired,m.compressed)
                label(info,r(42,y+41,w-84,20),11.5,.medium,sub)
            }
            tap(r(30,y,w-60,44)){[unowned self] in controller.detail.toggle();controller.layout()}
        }
        y+=controller.detail ? 72:55
        let jobs=controller.jobs
        let total=controller.totalRows
        let showing=controller.recentPage
        let head=r(29,y,w-58,31)
        fill(head,wash,10)
        label(showing ? "最近结束":"进行中",r(42,y,80,31),13,.semibold)
        if !controller.recent.isEmpty {
            label(showing ? "进行中  \(jobs.count)":"最近结束",r(w-184,y,96,31),11.5,.medium,sub,.right)
            tap(head){[unowned self] in controller.switchList()}
        }
        fill(r(w-67,y+6,25,19),wash,9)
        label("\(total)",r(w-67,y+6,25,19),12,.semibold,text,.center)
        y+=32
        if total == 0 {
            symbol("checkmark.circle",r(43,y+19,22,22),sub,15)
            label(controller.synced ? "暂无可检测到的任务":"正在读取本机状态…",r(75,y+8,w-120,42),13.5,.medium,sub)
            label("点右上角齿轮查看各客户端的读取范围",r(75,y+40,w-100,22),11.5,.regular,sub)
        }
        let offset=controller.offset
        for i in offset..<min(total,offset+2) {
            let result:ResultEvent? = showing ? controller.recent[i]:nil
            let j=result?.job ?? jobs[i]
            logo(j.agent,43,y+11,22,j.isCodex)
            let name=controller.hideTitles ? j.app+" 任务":j.title
            let n=label(name,r(76,y+4,w-209,36),13.5,.medium)
            if let e=result {
                label(e.end.rawValue,r(w-136,y+5,45,34),11,.medium,e.end == .done ? mint:sub,.right)
                label(hm(e.at),r(w-85,y+4,44,36),12,.regular,sub,.right,true)
            } else {
                let x=86+n
                for (i,bar) in [4.0,9,13,7,4].enumerated() {
                    fill(r(x+CGFloat(i)*3.2,y+22-bar/2,1.55,bar),j.uncertain ? sub:mint,1)
                }
                clockBoxes.append((r(w-123,y+4,81,36),j.start))
            }
            tap(r(29,y,w-58,44)){[unowned self] in controller.open(j.agent)}
            y+=44
        }
        if total>2 {
            let rail=r(w-28,h-95,3,80)
            fill(rail,track,1.5)
            let size=rail.height*2/CGFloat(total)
            fill(r(rail.minX,rail.minY+CGFloat(offset)*rail.height/CGFloat(total),3,size),sub,1.5)
        }
    }
    private func banner() {
        guard let message=controller.notice else {return}
        let y=top+12
        tap(bounds){[unowned self] in controller.dismissBanner()}
        switch message {
        case .finished(let result):
            let job=result.job
            logo(job.agent,22,y,35,job.isCodex)
            label(job.app+"  ·  "+result.end.rawValue+"  ·  "+elapsed(result.at.timeIntervalSince(job.start)),r(70,y-8,w-185,22),13,.medium,sub)
            let content=controller.hideTitles || job.uncertain ? (job.app+(job.isCodex ? " 任务":" 回复")+result.end.rawValue):job.title
            let icon=result.end == .done ? "checkmark.circle.fill":result.end == .fail ? "exclamationmark.circle.fill":"circle.fill"
            let n=label(content,r(70,y+13,w-223,28),16.5,.semibold)
            symbol(icon,r(77+n,y+14,21,24),result.end == .done ? mint:gold,14)
            let b=r(w-101,y,79,35)
            button("打开  ↗",b)
            tap(r(20,y-12,w-34,60)){[unowned self] in controller.open(job.agent)}
        case .low(let a,let quota):
            logo(a,22,y+1,33)
            let n=label(a.rawValue+" "+quota.label+"仅剩",r(67,y-7,172,26),15,.semibold)
            label("\(quota.left)%",r(73+n,y-7,60,26),16,.bold,gold)
            label(shortRemaining(quota.reset)+" 后重置",r(67,y+18,200,25),13,.medium,sub)
            let b=r(w-111,y,89,36)
            button("    提醒我",b,warning:true)
            symbol("bell",r(w-99,y+5,17,26),gold,13)
            tap(b){[unowned self] in controller.remind(a,quota)}
            tap(r(18,y-6,234,50)){[unowned self] in controller.changeFocus(a)}
            let step=(w-44)/20
            for i in 0..<20 {
                fill(r(22+step*CGFloat(i),y+52,step-3,6),i*5<quota.left ? gold:track,1.8)
            }
        case .ready(let a,let title):
            logo(a,22,y,35)
            label(title,r(70,y,w-191,35),15,.semibold)
            button("查看",r(w-101,y,79,35))
            tap(r(20,y-10,w-40,56)){[unowned self] in controller.changeFocus(a)}
        case .over(let n):
            logo(.gemini,22,y,35)
            label("Gemini 有 \(n) 个模式超限",r(70,y,w-190,35),15,.semibold,gold)
            button("查看",r(w-101,y,79,35),warning:true)
            tap(r(20,y-10,w-40,56)){[unowned self] in controller.changeFocus(.gemini)}
        }
    }
    private func sampleCard(_ x:CGFloat,_ y:CGFloat,_ light:Bool) {
        let width=(w-60)/2
        let selected=glass==light
        let area=r(x,y,width,129)
        fill(area,selected ? mint.withAlphaComponent(0.10):wash,15,selected ? mint:line)
        let a=r(x+7,y+7,width-14,79)
        grad(a,rgb(0x6399F2),rgb(0xCCDDFA),10)
        let b=r(x+30,y+7,width-60,71)
        fill(b,light ? rgb(0xDEE9FB,0.86):rgb(0x0C0D10),8)
        fill(r(b.midX-29,b.minY,58,9),.black,4)
        if light {
            for i in [0,1] {
                let dx=b.midX+CGFloat(i*44)-22
                let p=NSBezierPath()
                p.appendArc(withCenter:NSPoint(x:dx,y:y+43),radius:14,startAngle:-90,endAngle:i==0 ? 175:110)
                (i==0 ? rgb(0x007BFF):rgb(0x00BFAE)).setStroke()
                p.lineWidth=3;p.lineCapStyle = .round;p.stroke()
                label(i==0 ? "72%":"56%",r(dx-16,y+33,32,20),8,.bold,rgb(0x102545),.center)
            }
        } else {
            label("72%",r(b.minX+12,y+23,77,22),15,.bold,.white)
            fill(r(b.minX+12,y+49,b.width-24,3),rgb(0x303036),1.5)
            fill(r(b.minX+12,y+49,(b.width-24)*0.72,3),rgb(0x8FF2C9),1.5)
        }
        fill(r(b.minX+12,y+65,b.width-24,3),light ? rgb(0xA4BBDD):rgb(0x494D58),1.5)
        label(light ? "液态玻璃":"原生黑",r(x+13,y+87,width-47,39),13.5,.medium)
        symbol(selected ? "checkmark.circle.fill":"circle",r(area.maxX-34,y+95,24,24),selected ? mint:sub,15)
        tap(area){[unowned self] in controller.setGlass(light)}
    }
    private func settings() {
        header(true)
        let y=top+19
        label("外观",r(24,y,140,26),19,.semibold)
        label("\(Int(controller.cutout)) × \(Int(top)) pt  刘海预留",r(w-202,y,176,26),11,.medium,sub,.right)
        sampleCard(23,y+40,false)
        sampleCard(w/2+7,y+40,true)
        var pos=y+183
        func row(_ title:String,_ on:Bool,_ action:@escaping()->Void) {
            let box=r(26,pos,w-52,36)
            label(title,box,13,.medium)
            let toggle=r(w-62,pos+8,35,20)
            fill(toggle,on ? (glass ? rgb(0x019778):rgb(0x28B788)):track,10)
            fill(r(toggle.minX+(on ? 17:2),pos+10,16,16),.white,8)
            tap(box,action)
            pos+=36
        }
        row("任务完成提醒",controller.notifyTasks){[unowned self] in controller.pref("muteJobs")}
        row("额度仅剩 10% 时提醒",controller.notifyQuota){[unowned self] in controller.pref("muteQuota")}
        row("隐藏任务标题",controller.hideTitles){[unowned self] in controller.pref("private")}
        row("Gemini 任务期间自动刷新 · Chrome",controller.sync.enabled){[unowned self] in controller.toggleSync()}
        row("辅助功能 · 聊天状态和用量页",controller.visible.enabled){[unowned self] in controller.visible.toggle();controller.configureTimers();needsDisplay=true}
        pos+=9
        fill(r(26,pos,w-52,1),line)
        pos+=9
        var gem=snapshot.gemini?.valid == true ? "上次同步 "+hm(snapshot.gemini!.date):"打开「设置 → 用量限额」同步"
        if controller.sync.enabled {
            if let problem=controller.sync.error {gem=problem.description}
            else if controller.sync.connected {gem="Chrome 已连接 · 任务中每 8 秒同步"}
            else {gem=controller.hasUsageWindow ? "用量页已连接 · Chrome 未连接":"等待 Chrome 扩展连接"}
        }
        let claudeState=["idle":"空闲","busy":"生成中","finished":"回复已完成","stopped":"已停止"][controller.visible.state(.claude)] ?? "等待读取"
        let status=[("ChatGPT",snapshot.sqlAvailable ? "额度与任务 · 普通聊天仅部分状态":"暂无任务记录"),
                    ("Gemini",gem),
                    ("Claude",snapshot.claude?.valid == true ? "已读取用量":controller.visible.enabled ? "暂无可读用量 · "+claudeState:"暂无可读用量 · 聊天识别未授权")]
        for (a,value) in status {
            label(a,r(26,pos,80,23),12,.semibold)
            label(value,r(107,pos,w-132,23),11.5,.regular,sub,.right)
            pos+=23
        }
        let test=r(23,h-52,108,32), low=r(141,h-52,108,32), leave=r(w-128,h-52,105,32)
        fill(test,wash,9);label("测试完成",test,12.5,.medium,text,.center)
        fill(low,wash,9);label("测试低额度",low,12.5,.medium,text,.center)
        label("退出插件",leave,12.5,.medium,sub,.right)
        tap(test){[unowned self] in controller.demo(false)}
        tap(low){[unowned self] in controller.demo(true)}
        tap(leave){NSApp.terminate(nil)}
    }
}
