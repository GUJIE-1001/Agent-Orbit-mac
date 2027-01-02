import AppKit

final class UsageReview {
    static let queue=DispatchQueue(label:"local.orbit.review",qos:.utility)
    enum Tab:CaseIterable {
        case trend,projects,value,recap
        var title:String {
            switch self {
            case .trend:return tr("趋势","Trends")
            case .projects:return tr("按项目","Projects")
            case .value:return tr("订阅","Value")
            case .recap:return tr("战报","Recap")
            }
        }
    }
    // Build the selected report on the review queue. Value and recap never
    // retain individual path-bearing rows after the calculation.
    struct Report {
        var facts=[UsageFact]()
        var rows=[ProjectRow]()
        var values=[ServiceCard:ModelPricing.Value]()
        var summary:RecapSummary?
        var highlights:RecapHighlights?
        init(_ input:[UsageFact],tab:Tab,filter:ServiceCard?,period:RecapPeriod,fees:[ServiceCard:Double]=[:],
             billing:SubscriptionPeriod = .month) {
            switch tab {
            case .projects:facts=UsageFact.projects(input);rows=ProjectRow.group(facts,selected:filter)
            case .value:values=ModelPricing.values(input,countMonths:billing == .year || billing == .all)
            case .recap:
                highlights=RecapHighlights(UsageFact.projects(input))
                summary=RecapSummary(input,period:period,fee:{fees[$0]})
            case .trend:break
            }
        }
    }
    var tab=Tab.trend
    var facts=[UsageFact]()
    var rows=[ProjectRow]()
    var values=[ServiceCard:ModelPricing.Value]()
    var selection:ProjectRow?
    var recapPeriod=RecapPeriod.week
    var billingPeriod=SubscriptionPeriod.month
    var recapTheme=OrbitTheme.glass
    var summary:RecapSummary?
    var highlights:RecapHighlights?
    var art:RecapArt = .gpt
    var includeValue=false
    var includeAPI=false
    var includeGit=false
    var git:RecapGit?
    var gitRequest:Operation?
    var message:String?
    var offset=0
    var request:Operation?
    var range:DateInterval?
    var filter:ServiceCard?
    func reset() {
        request?.cancel();request=nil
        gitRequest?.cancel();gitRequest=nil;git=nil;includeGit=false
        if tab == .recap {RecapArt.releaseImages()}
        summary=nil;highlights=nil;includeValue=false;includeAPI=false;message=nil
        tab = .trend;range=nil;facts=[];rows=[];values=[:];selection=nil;offset=0;filter=nil
    }
    func select(_ project:ProjectRow?) {
        selection=project;offset=0
        if let project {rows=ProjectRow.details(facts,path:project.path,selected:filter)}
        else {rows=ProjectRow.group(facts,selected:filter)}
    }
}

extension IslandView {
    func reviewTabs() {
        guard review.tab != .recap else {return}
        let options=UsageReview.Tab.allCases.filter{$0 != .recap}
        let width=min(CGFloat(options.count)*77+4,speedRect.minX-300)
        let bar=r(286,38,width,32)
        segmentedBar(bar)
        let step=(bar.width-4)/CGFloat(options.count)
        for (i,t) in options.enumerated() {
            let item=r(bar.minX+2+step*CGFloat(i),40,step,28)
            segmentedPill(item,active:review.tab==t)
            label(t.title,item,11.5,.semibold,review.tab==t ? mint:sub,.center)
            tap(item){ [unowned self] in openReview(t) }
        }
    }
    func openReview(_ tab:UsageReview.Tab,period recapPeriod:RecapPeriod?=nil) {
        if tab == .recap {
            if review.tab != .recap {
                review.recapTheme=OrbitTheme.current
                review.art=controller.orbitProfile.current?.art ?? .gpt
            }
            review.recapPeriod=recapPeriod ?? .month
        }
        let keepAPI=review.tab == .recap && tab == .recap && review.includeAPI
        review.reset();review.tab=tab;review.includeAPI=keepAPI
        guard tab != .trend else {controller.selectSpan(controller.span);return}
        let period:DateInterval
        switch tab {
        case .value:period=review.billingPeriod.range()
        case .recap:period=review.recapPeriod.range()
        default:period=ReviewLedger.period(controller.span)
        }
        let ticket=Operation(),selected=reviewService,recap=review.recapPeriod,billing=review.billingPeriod
        review.request=ticket;review.range=period
        let fees=tab == .recap && recap == .month ? controller.recapFees():[:]
        controller.reviewUsage(period,request:ticket,prepare:{
            UsageReview.Report($0,tab:tab,filter:selected,period:recap,fees:fees,billing:billing)
        }){[weak self] report in
            guard let self,self.review.request===ticket else {return}
            self.review.request=nil
            self.review.facts=report.facts
            self.review.rows=report.rows
            self.review.values=report.values
            self.review.summary=report.summary
            self.review.highlights=report.highlights
            if tab == .recap {self.readGitRecap()}
            self.review.filter=self.reviewService
            if self.review.filter != selected {self.review.select(nil)}
            self.needsDisplay=true
        }
        controller.redraw()
    }
    var reviewService:ServiceCard? {
        controller.providers.chartFilter.map(ServiceCard.provider) ?? controller.filter.map(ServiceCard.native)
    }
    func reviewBody() {
        let b=workBody,tab=review.tab
        if tab == .recap {recapPanel();return}
        if review.filter != reviewService {review.filter=reviewService;review.select(nil)}
        let refresh=r(b.maxX-32,b.minY,32,32)
        let range=r(refresh.minX-348,b.minY,340,32)
        segmentedBar(range)
        if tab == .value {
            let step=(range.width-4)/CGFloat(SubscriptionPeriod.allCases.count)
            for (i,p) in SubscriptionPeriod.allCases.enumerated() {
                let box=r(range.minX+2+CGFloat(i)*step,range.minY+2,step,28)
                let active=review.billingPeriod==p
                segmentedPill(box,active:active)
                label(p.title,box,11.5,.semibold,active ? mint:sub,.center)
                tap(box){[unowned self] in
                    guard review.billingPeriod != p else {return}
                    review.billingPeriod=p
                    openReview(.value)
                }
            }
        } else {
            let step=(range.width-4)/5
            for (i,span) in TokenSpan.allCases.enumerated() {
                let box=r(range.minX+2+CGFloat(i)*step,range.minY+2,step,28)
                segmentedPill(box,active:controller.span==span)
                label(span.label,box,11.5,.semibold,controller.span==span ? mint:sub,.center)
                tap(box){[unowned self] in controller.selectSpan(span);openReview(tab)}
            }
        }
        fill(refresh,pillBg,16,rule)
        symbol("arrow.clockwise",refresh,review.request==nil ? sub:muted,13)
        if review.request==nil {tap(refresh){[unowned self] in openReview(tab)}}
        let name=reviewService?.name ?? tr("全部服务","All services")
        label(name+tr(" · 本机账本"," · Local ledger"),r(b.minX+3,b.minY,range.minX-b.minX-6,32),14,.semibold,sub)
        let card=r(b.minX,b.minY+46,b.width,b.height-46)
        pane(card)
        if review.request != nil {
            label(tr("正在核对本机记录…","Reconciling local records…"),card,13,.medium,sub,.center)
            return
        }
        if tab == .value {valuePanel(card)} else {projectTable(card)}
    }
    func reviewPager(_ rect:NSRect,count:Int,capacity:Int) {
        let limit=max(0,count-capacity)
        review.offset=min(limit,max(0,review.offset))
        guard limit>0 else {return}
        let page="\(review.offset+1)–\(min(count,review.offset+capacity)) / \(count)"
        label(page,r(rect.maxX-173,rect.minY,105,rect.height),11,.medium,sub,.right,true)
        for i in 0...1 {
            let item=r(rect.maxX-62+CGFloat(i)*31,rect.minY,30,rect.height)
            let enabled=i==0 ? review.offset>0:review.offset<limit
            symbol(i==0 ? "chevron.up":"chevron.down",item,enabled ? mint:rule,11)
            if enabled {tap(item){[unowned self] in review.offset+=i==0 ? -capacity:capacity;needsDisplay=true}}
        }
    }
    private func projectTable(_ b:NSRect) {
        let x=b.minX+18,y=b.minY+12,width=b.width-36
        let unknown=tr("未归类","Unassigned")
        let detail=review.selection != nil
        let rows=review.rows
        let total=rows.isEmpty ? nil:rows.reduce(0){$0+$1.tokens}
        let title=detail ? (review.selection?.path ?? unknown):tr("项目用量","Project usage")
        let inset:CGFloat=detail ? 30:0
        if detail {
            let back=r(x-6,y,30,30)
            symbol("chevron.left",back,mint,13)
            tap(back){[unowned self] in review.select(nil);needsDisplay=true}
        }
        label(title,r(x+inset,y,width-218-inset,30),15,.semibold)
        crispLabel(exact(total)+" tokens",r(x+width-218,y,218,30),15,.semibold,mint,.right,true)
        setAccessibilityLabel(title+" · "+exact(total)+" tokens")
        let headers=[detail ? tr("服务","Service"):tr("工作目录","Workspace"),"Tokens",tr("命中率","Cache hits"),tr("活跃时长","Active time"),tr("参与服务","Agents")]
        let cols:[CGFloat]=[0,0.35,0.55,0.68,0.83,1]
        func field(_ i:Int,_ top:CGFloat,_ height:CGFloat)->NSRect {
            r(x+cols[i]*width,top,(cols[i+1]-cols[i])*width-8,height)
        }
        for i in 0..<(detail ? 4:5) {
            label(headers[i],field(i,y+37,22),11,.medium,muted,i==0 ? .left:.right)
        }
        let capacity=max(1,Int((b.height-120)/49))
        reviewPager(r(x,b.maxY-39,width,29),count:rows.count,capacity:capacity)
        for (i,row) in rows.dropFirst(review.offset).prefix(capacity).enumerated() {
            let top=y+64+CGFloat(i)*49
            let cell=r(x,top,width,48)
            fill(r(x,top,width,0.7),rule)
            let first=field(0,top,48)
            if let service=row.service {
                edgeIcon(service,in:r(x,top+15,18,18))
                label(service.name,first.insetBy(dx:27,dy:0),12.5,.semibold)
            } else {
                let name=row.path.map{($0 as NSString).lastPathComponent} ?? unknown
                label(name,r(x,top+5,first.width,20),12.5,.semibold)
                let parent=row.path.map{($0 as NSString).deletingLastPathComponent} ?? tr("缺少可核验路径","No verified path")
                label(parent,r(x,top+25,first.width,17),10.5,.medium,muted)
                symbol("chevron.right",r(cell.maxX-11,top,12,48),muted,9)
                tap(cell){[unowned self] in review.select(row);needsDisplay=true}
            }
            label(exact(row.tokens),field(1,top-2,48),12,.semibold,text,.right,true)
            let track=field(1,top+35,3)
            fill(track,wash,1.5)
            let length=track.width*CGFloat(row.tokens)/CGFloat(max(1,total ?? 1))
            fill(r(track.maxX-length,track.minY,length,3),mint,1.5)
            label(row.cache.percent,field(2,top,48),12,.medium,sub,.right,true)
            label(row.active.map(elapsed) ?? "—",field(3,top,48),12,.medium,sub,.right,true)
            if !detail {
                let maxIcons=min(4,max(1,Int((field(4,top,48).width-20)/21)))
                let count=min(maxIcons,row.agents.count)
                for (j,a) in row.agents.prefix(count).enumerated() {
                    edgeIcon(a,in:r(cell.maxX-17-CGFloat(count-j)*21,top+16,16,16))
                }
            }
        }
        if rows.isEmpty {label(tr("本期无本机记录","No local records in this period"),b,13,.medium,muted,.center)}
        label(tr("时长仅合并有起止记录的区间 · 不叠加账号用量","Timed intervals only · Account totals excluded"),
              r(x,b.maxY-39,width-175,29),10.5,.medium,muted)
    }
}
