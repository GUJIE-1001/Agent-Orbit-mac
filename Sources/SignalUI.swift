import AppKit

extension ServiceCard {
    var signal:OutputWindow.Source {
        switch self {
        case .native(let a):return .native(a)
        case .provider(let id):return .provider(id)
        }
    }
}

extension Controller {
    func burnText(_ item:ServiceCard?=nil)->String? {
        guard let n=output.perMinute(item?.signal),n>0 else {return nil}
        return Self.speedNumber(Double(n))+" tok/min"
    }
    static func speedNumber(_ value:Double)->String {
        for (scale,unit) in [(1e12,"T"),(1e9,"B"),(1e6,"M"),(1e3,"k")] where value>=scale*0.9995 {
            let count=value/scale
            return String(format:count>=99.95 ? "%.0f":"%.1f",count)+unit
        }
        return String(format:value<10 ? "%.1f":"%.0f",value)
    }
    func contextText(_ item:ServiceCard)->String? {
        guard let value=output.context(item.signal),value.limit>0 else {return nil}
        let pct=max(0,min(100,Int((Double(value.free)*100/Double(value.limit)).rounded(.down))))
        return tr("上下文剩余 ","Context left ")+String(pct)+"%"
    }
    func balance(_ card:ServiceCard)->String? {
        guard case .provider(let id)=card,let reading=providers.readings[id],let n=reading.balance else {return nil}
        return reading.money(n)
    }
    func cost(_ card:ServiceCard)->String? {
        guard case .provider(let id)=card else {return nil}
        return providers.todayCost(id)
    }
}

extension IslandView {
    func rateLabel(_ value:String,_ box:NSRect,_ size:CGFloat,_ alignment:NSTextAlignment = .center,darkSurface:Bool=false) {
        let font=NSFont.monospacedDigitSystemFont(ofSize:size,weight:.semibold)
        let width=(value as NSString).size(withAttributes:[.font:font]).width
        let actual=min(size,size*(box.width-3)/max(width,1))
        label(value,box,actual,.semibold,darkSurface ? rgb(0x70E6DC):mint,alignment,true)
    }
    // All overview surfaces reserve this space for allowance or balance.
    func allowanceRings(_ item:ServiceCard,_ info:EdgeSummary,in area:NSRect) {
        let balance=controller.balance(item)
        let limits=info.limits.prefix(2)
        if limits.isEmpty {
            if let balance {
                label(tr("可用余额","Balance"),r(area.minX+6,area.midY-28,area.width-12,19),12,.medium,sub)
                label(balance,r(area.minX+5,area.midY-8,area.width-12,39),25,.semibold,text,.left,true)
            } else {
                symbol("gauge.with.dots.needle.0percent",r(area.midX-14,area.midY-30,28,28),muted,20)
                label(tr("暂无额度数据","No quota data"),r(area.minX,area.midY+3,area.width,24),12.5,.medium,sub,.center)
            }
            return
        }
        let row=area.insetBy(dx:4,dy:0),single=limits.count==1
        let width=row.width/CGFloat(limits.count)
        let height=row.height-(balance==nil ? 0:18)
        for (i,q) in limits.enumerated() {
            let x=row.minX+CGFloat(i)*width,y=row.minY
            let radius=min(single ? 41:30,min(height/2-5,(width-(single ? 100:68))/2-8))
            let cx=x+radius+(single ? 16:5),cy=y+height/2
            let color=q.left<=10 ? gold:accent(item)
            if let cg=NSGraphicsContext.current?.cgContext {
                cg.saveGState();cg.setLineCap(.round);cg.setLineWidth(single ? 5.5:4.5)
                cg.setStrokeColor(ringTrack.cgColor)
                cg.strokeEllipse(in:r(cx-radius,cy-radius,radius*2,radius*2))
                if q.left>0 {
                    cg.addArc(center:.init(x:cx,y:cy),radius:radius,startAngle: -.pi/2,endAngle: -.pi/2+CGFloat(q.left)*2 * .pi/100,clockwise:false)
                    cg.setStrokeColor(color.cgColor);cg.strokePath()
                }
                cg.restoreGState()
            }
            label(Self.edgePercent(q.left),r(cx-radius,cy-12,2*radius,24),min(radius*0.49,single ? 19:13),.semibold,text,.center,true)
            let tx=cx+radius+(single ? 21:10)
            label(q.title,r(tx,cy-21,x+width-tx,20),single ? 14:12,.semibold,text)
            label(q.reset.map(shortRemaining) ?? "—",r(tx,cy+1,x+width-tx,20),single ? 13:11,.medium,sub,.left,true)
        }
        if let balance {
            label(tr("余额 ","Balance ")+balance,r(row.minX+5,row.maxY-18,row.width-10,18),11,.medium,sub,.left,true)
        }
    }
}
