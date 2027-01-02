import AppKit

extension IslandView {
    func workColumn(_ index:Int)->NSRect {
        let b=taskBody
        if wide {
            let width=(b.width-14)/2
            return r(b.minX+CGFloat(index)*(width+14)+8,b.minY+49,width-16,b.height-58)
        }
        let first=min(123,max(64,CGFloat(controller.runningCount)*rowHeight),floor((b.height-118)/2))
        if menuWorkspace {
            // Dot-style bottom-newest order: recent history sits above, active running tasks anchor at bottom.
            let recentH=b.height-first-80
            if index==1 {return r(b.minX,b.minY+34,b.width,recentH)}
            return r(b.minX,b.minY+recentH+78,b.width,first)
        }
        if index==0 {return r(b.minX,b.minY+34,b.width,first)}
        return r(b.minX,b.minY+first+78,b.width,b.height-first-80)
    }
    func workspaceTasks() {
        if wide {taskTabs();approvalInbox();if timeline.open {parallelPanel(taskBody);return}}
        for i in 0...1 {
            let frame=workColumn(i),recent=i==1
            if wide {pane(r(frame.minX-8,taskBody.minY,frame.width+16,taskBody.height))}
            let count=recent ? controller.recentCount:controller.runningCount
            let title=recent ? tr("最近结束","Recent"):tr("进行中","Running")
            let y=frame.minY-32
            let n=label(title,r(frame.minX+10,y,113,22),13,.semibold)
            label("\(count)",r(frame.minX+n+17,y,39,22),12,.medium,mint)
            label(recent ? "Tokens":tr("已用时间","Elapsed"),r(frame.maxX-105,y,89,22),11,.medium,muted,.right)
            if count==0 {
                label(recent ? tr("还没有已结束的任务","No recent tasks"):tr("当前没有进行中的任务","No tasks running"),frame,12,.medium,muted,.center)
            }
        }
    }
    func workspaceTokens() {
        if wide {reviewTabs();if review.tab != .trend {reviewBody();return}}
        let b=workBody
        let a=controller.filter,span=controller.span,hub=controller.providers,id=hub.chartFilter
        let series=controller.usage(span,filtered:true,daily:chartStyle == .heat || chartStyle == .skyline)
        let total=id == nil ? series.count(a):id.flatMap{series.providers[$0]?.tokens}
        let busy=id==nil && ((controller.pendingAccount && (a==nil || a == .openAI)) || (controller.tokensBusy && !(a == .openAI && series.profile != nil)))
        let name=id?.name ?? a?.rawValue ?? tr("全部服务","All services")
        let title=busy ? "…":exact(total)
        var summary=span.label+" · "+name+" · "+title+" tokens"
        if !wide {picker(b.minY)}
        let headerY=b.minY+(wide ? 0:46)
        // Unified segmented pill control matching chartControls (Law of Similarity)
        let range=r(wide ? b.maxX-340:b.minX,headerY,wide ? 340:b.width,32)
        segmentedBar(range,radius:12)
        let step=(range.width-4)/5
        for (i,s) in TokenSpan.allCases.enumerated() {
            let rect=r(range.minX+2+CGFloat(i)*step,range.minY+2,step,28)
            segmentedPill(rect,active:span==s,radius:10)
            label(s.label,rect,11.5,.semibold,s==span ? mint:sub,.center)
            tap(rect){[unowned self] in controller.selectSpan(s)}
        }
        let y=range.maxY+(wide ? 15:10)
        let tag=series.profile != nil ? tr(" · 含账号"," · Profile"):""
        label(name+tag,r(b.minX+3,wide ? headerY:y,wide ? b.width-350:b.width,wide ? 32:19),wide ? 16:11.5,.semibold,sub)
        crispLabel(title,r(b.minX+1,y+(wide ? 0:19),b.width-(wide ? 261:114),wide ? 53:38),wide ? (title.count>17 ? 26:35):title.count>13 ? 18:25,.semibold,text,.left,true)
        let showAPI = !wide && span == .today
        if showAPI {
            let card=id.map(ServiceCard.provider) ?? a.map(ServiceCard.native)
            summary+=" · "+todayAPILabel(card,in:r(b.minX+3,y+53,b.width-4,15))
        }
        setAccessibilityLabel(summary)
        chartControls(at:r(b.maxX-(wide ? 256:112),y+(wide ? 6:20),wide ? 256:112,30))
        let provider=id.flatMap{series.providers[$0]}
        let hasSplit=(provider?.input ?? series.nativeInput) != nil && (provider?.output ?? series.nativeOutput) != nil
        let input=provider?.input ?? series.nativeInput ?? 0,output=provider?.output ?? series.nativeOutput ?? 0
        if hasSplit,input+output==total {
            label(tr("输入 ","Input ")+exact(input)+tr("    输出 ","    Output ")+exact(output),
                  r(b.minX+3,y+(showAPI ? 67:55),b.width-4,17),wide ? 12:10.5,.medium,sub,.left,true)
        }
        let lower=r(b.minX,b.maxY-(wide ? 96:68),b.width,wide ? 96:68)
        pane(lower)
        let cache=series.cache
        let nameCache=series.localCodexCache ? tr("本机命中率","Local hit rate"):tr("缓存命中率","Cache hits")
        let fields=[(nameCache,cache.percent),(tr("命中","Hit"),cache.rate==nil ? "—":edgeNumber(cache.hit)),(tr("未命中","Miss"),cache.rate==nil ? "—":edgeNumber(cache.miss))]
        for (i,spec) in fields.enumerated() {
            let width=b.width/3,x=lower.minX+CGFloat(i)*width
            if i>0 {fill(r(x,lower.minY+15,0.6,lower.height-30),rule)}
            label(spec.0,r(x,lower.midY-22,width,18),wide ? 12:10.5,.medium,sub,.center)
            crispLabel(spec.1,r(x,lower.midY-3,width,wide ? 34:25),wide ? 23:15,.semibold,i==0 ? mint:text,.center,true)
        }
        let chartCard=r(b.minX,y+(wide ? 78:85),b.width,max(70,lower.minY-y-(wide ? 92:100)))
        if wide {pane(chartCard)}
        let area=wide ? chartCard.insetBy(dx:14,dy:12):chartCard
        let graph=r(area.minX+48,area.minY+4,area.width-66,max(26,area.height-28))
        if !busy,total != nil,series.shown>0,series.dailyOnly==0 || series.dailyOnly != total {
            let color=accent(id.map(ServiceCard.provider) ?? a.map(ServiceCard.native))
            usagePlot(series,color:color,graph:graph,area:area,steps:wide ? 6:3)
        } else {
            let daily=series.dailyOnly>0
            let more=id.flatMap{hub.totals[$0]} != nil && span != .all
            let caption=busy ? tr("读取中…","Reading…"):daily ? tr("按日汇总 · 查看近 7 天","Daily usage · View week"):more ? tr("本期无记录 · 查看全部","No data · All time"):tr("暂无用量记录","No usage data")
            label(caption,area,12,.medium,daily || more ? mint:muted,.center)
            if !busy && (daily || more) {tap(area){[unowned self] in controller.selectSpan(daily ? .week:.all)}}
        }
    }
}
