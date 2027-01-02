import AppKit
import UniformTypeIdentifiers

extension IslandView {
    func recapPanel() {
        let b=workBody,range=r(b.maxX-424,38,385,32)
        segmentedBar(range)
        let step=(range.width-4)/CGFloat(RecapPeriod.allCases.count)
        for (i,p) in RecapPeriod.allCases.enumerated() {
            let item=r(range.minX+2+CGFloat(i)*step,range.minY+2,step,28)
            segmentedPill(item,active:review.recapPeriod==p)
            label(p.title,item,12,.semibold,review.recapPeriod==p ? mint:sub,.center)
            if review.recapPeriod != p {tap(item){[unowned self] in openReview(.recap,period:p)}}
        }
        let box=r(b.maxX-32,range.minY,32,32)
        let busy=review.request != nil || review.gitRequest != nil
        symbol("arrow.clockwise",box,busy ? muted:sub,13)
        if !busy {tap(box){[unowned self] in openReview(.recap,period:review.recapPeriod)}}
        let left=r(b.minX,b.minY,floor(b.width*0.43),b.height)
        let right=r(left.maxX+13,b.minY,b.maxX-left.maxX-13,b.height)
        pane(left,radius:20)
        let preview=r(left.minX+12,left.minY+10,left.width-24,left.height-79)
        recapStyles(r(right.minX,right.minY,right.width,172))
        guard let recap=review.summary,recap.tokens != nil else {
            let message=review.request==nil ? tr("这段时间还没有本机用量","No local usage for this period"):tr("正在汇总本机记录…","Preparing local recap…")
            label(message,preview,13,.medium,sub,.center)
            setAccessibilityLabel(message)
            return
        }
        let highlights=review.highlights
        let card=RecapCard(summary:recap,theme:review.recapTheme,includeValue:review.includeValue,
                           art:review.art,includeAPI:review.includeAPI,projectCount:highlights?.paths.count,
                           git:review.includeGit ? review.git:nil)
        card.draw(on:self,box:preview)
        if review.art == .chart {
            let bar=r(preview.minX+2,preview.maxY-82,preview.width-4,32)
            segmentedBar(bar)
            let cell=(bar.width-4)/4
            for (i,t) in OrbitTheme.allCases.enumerated() {
                let item=r(bar.minX+2+CGFloat(i)*cell,bar.minY+2,cell,28)
                segmentedPill(item,active:review.recapTheme==t)
                label(t.title,item,10.5,.semibold,review.recapTheme==t ? mint:sub,.center)
                tap(item){[unowned self] in review.recapTheme=t;review.message=nil;needsDisplay=true}
            }
        }
        let caption=review.message ?? tr("已隐藏姓名、账号和项目名称","Name, accounts and project names hidden")
        label(caption,r(left.minX+5,left.maxY-66,left.width-10,18),10.5,.medium,sub,.center)
        for i in 0...1 {
            let w=(left.width-37)/2
            let action=r(left.minX+14+CGFloat(i)*(w+9),left.maxY-44,w,32)
            fill(action,i==1 ? mint.withAlphaComponent(0.16):wash,11,i==1 ? mint.withAlphaComponent(0.45):rule)
            label(i==0 ? tr("复制 PNG","Copy PNG"):tr("保存 PNG…","Save PNG…"),action,12,.semibold,i==0 ? sub:mint,.center)
            tap(action){[unowned self] in exportRecap(card,copy:i==0)}
        }
        recapStats(recap,highlights,in:r(right.minX,right.minY+183,right.width,right.height-183))
        setAccessibilityLabel(tr("本机脱敏战报","Private recap")+" · "+review.art.name+" · "+exact(recap.tokens)+" tokens")
    }

    private func recapStyles(_ b:NSRect) {
        pane(b,radius:20)
        let x=b.minX+14,y=b.minY+10,width=b.width-28
        label(tr("卡面","Cover")+"  /  "+review.art.name,r(x,y,width-117,22),13,.semibold)
        label(review.art == .chart ? "1360 × 728":"1080 × 1920",r(b.maxX-125,y,110,22),11,.medium,muted,.right,true)
        let step=width/7
        for (i,art) in RecapArt.allCases.enumerated() {
            let region=r(x+step*CGFloat(i%7),y+25+CGFloat(i/7)*47,step,45)
            let face=r(region.midX-18,region.midY-18,36,36)
            let active=art==review.art
            fill(face.insetBy(dx:-3,dy:-3),active ? mint:wash,21,active ? mint:rule)
            if let avatar=art.avatar {
                OrbitProfile.draw(avatar,in:face)
            } else {
                fill(face,cardWell,18)
                symbol("chart.bar.fill",face,active ? mint:sub,16)
            }
            tap(region){[unowned self] in review.art=art;review.message=nil;needsDisplay=true}
        }
        func option(_ title:String,_ rect:NSRect,_ active:Bool,_ toggle:@escaping ()->Void) {
            symbol(active ? "checkmark.square":"square",r(rect.minX,rect.minY,17,rect.height),active ? mint:sub,13)
            label(title,r(rect.minX+21,rect.minY,rect.width-21,rect.height),11,.medium,sub)
            tap(rect,toggle)
        }
        let chart=review.art == .chart
        option(tr("API 价格","API price"),r(x,y+124,width*0.28,28),review.includeAPI){[unowned self] in
            review.includeAPI.toggle();review.message=nil;needsDisplay=true
        }
        if review.summary?.multiple != nil {
            option(tr("月费倍数","Fee multiple"),r(x+width*0.315,y+124,width*0.36,28),review.includeValue){[unowned self] in
                review.includeValue.toggle();review.message=nil;needsDisplay=true
            }
        }
        if !chart,let git=review.git,git.commits != nil || git.created != nil {
            option(tr("加上 Git","Git stats"),r(x+width*0.72,y+124,width*0.28,28),review.includeGit){[unowned self] in
                review.includeGit.toggle();review.message=nil;needsDisplay=true
            }
        }
    }

    private func recapStats(_ recap:RecapSummary,_ info:RecapHighlights?,in b:NSRect) {
        pane(b,radius:20)
        let x=b.minX+15,y=b.minY+12,width=b.width-30
        let dollars=ModelPricing.money(recap.dollars)
        symbol("sparkles",r(x,y,18,23),gold,14)
        label(tr("个人纪录","Highlights"),r(x+23,y,width-170,23),14,.semibold)
        let top=tr("最长连续 \(recap.streak) 天","Best streak · \(recap.streak)d")
        label(top,r(b.maxX-175,y,160,23),11.5,.semibold,gold,.right)
        let projects=info.flatMap{$0.paths.isEmpty ? nil:$0.paths.count}
        let stats=[(tr("活跃天数","Active days"),String(recap.activeDays)),(tr("参与项目","Projects"),exact(projects)),
                   (tr("API 价格","API price"),dollars)]
        for (i,stat) in stats.enumerated() {
            let offset=[0.0,0.28,0.55][i]*width,space=(i==2 ? 0.45:0.27)*width
            label(stat.0,r(x+offset,y+34,space,16),11,.medium,muted)
            label(stat.1,r(x+offset,y+52,space,27),stat.1.count>12 ? 14:19,.semibold,i==2 ? mint:text,.left,true)
        }
        let date=DateFormatter()
        date.dateFormat="yyyy.MM.dd"
        let project=defaults.bool(forKey:"private") ? tr("已隐藏","Hidden"):info?.favorite
        let rows=[("cpu",tr("主力模型","Top model"),recap.topModel,recap.topTokens),
                  ("bolt.fill",tr("单日峰值","Peak day"),recap.peakDay.map{date.string(from:$0)},recap.peakTokens),
                  ("folder",tr("主力项目","Top project"),project,info?.favoriteTokens)]
        for (i,row) in rows.enumerated() {
            let t=y+88+CGFloat(i)*33
            fill(r(x,t,width,0.6),rule)
            symbol(row.0,r(x,t,15,32),sub,11)
            label(row.1,r(x+21,t,72,32),11,.medium,muted)
            label(row.2 ?? "—",r(x+97,t,width-192,32),12,.semibold)
            label(edgeNumber(row.3),r(x+width-91,t,91,32),11.5,.medium,mint,.right,true)
        }
        label(tr("服务、模型和项目按 Token 排名","Services, models and projects ranked by tokens"),
              r(x,y+187,width,21),10.5,.medium,muted)
        let t=b.maxY-97
        fill(r(x,t,width,0.7),rule)
        label(tr("GitHub 足迹","GitHub activity"),r(x,t+9,width-118,28),13,.semibold)
        let source=review.gitRequest != nil ? tr("正在读取…","Reading…"):tr("本机 Git","Local Git")
        label(source,r(x+width-112,t+10,112,26),11,.medium,muted,.right)
        let note:String
        if let git=review.git,git.created != nil || git.commits != nil {
            let scope=git.partial ? tr("部分 · ","Partial · "):""
            note=scope+tr("新建仓库 \(exact(git.created))   ·   提交 \(exact(git.commits)) 次   ·   涉及 \(exact(git.repos)) 个仓库",
                          "\(exact(git.created)) new repos  ·  \(exact(git.commits)) commits in \(exact(git.repos)) repos")
        } else {
            if projects==nil {note=tr("缺少可核验的项目目录","No project folders available")}
            else if review.gitRequest != nil {note=tr("正在核对新建仓库和个人提交…","Checking new repos and personal commits…")}
            else {note=tr("无法核验本地仓库或 Git 作者邮箱","Could not verify a local repo or Git author email")}
        }
        label(note,r(x,t+41,width,21),11.5,.medium,sub)
        label(tr("提交按作者时间和本机 GitHub 远端分支统计 · 离线","Local GitHub tracking branches · Author date · Offline"),
              r(x,t+64,width,18),10.5,.medium,muted)
    }

    // Called after the selected report has been delivered. Painting the view,
    // changing artwork or toggling export options must never launch a process.
    func readGitRecap() {
        guard review.tab == .recap,review.request==nil,review.gitRequest==nil,review.git==nil,
              let paths=review.highlights?.paths,!paths.isEmpty,let range=review.range else {return}
        let ticket=Operation()
        review.gitRequest=ticket
        needsDisplay=true
        RecapGit.queue.async { [weak self] in
            let result=RecapGit.scan(paths:paths,range:range,cancelled:{ticket.isCancelled})
            DispatchQueue.main.async {
                guard let self,!ticket.isCancelled,self.review.gitRequest===ticket else {return}
                self.review.gitRequest=nil
                self.review.git=result
                self.needsDisplay=true
            }
        }
    }
    private func exportRecap(_ card:RecapCard,copy:Bool) {
        let failure=tr("导出失败","Export failed")
        defer {needsDisplay=true}
        if copy {
            review.message=card.copy(on:self,to:.general) ? tr("已复制 PNG","PNG copied"):failure
        } else {
            let panel=NSSavePanel()
            panel.allowedContentTypes=[.png]
            panel.nameFieldStringValue="Agent-Orbit-"+card.art.name+"-"+card.summary.period.title+".png"
            guard panel.runModal() == .OK,let url=panel.url else {return}
            review.message=card.save(on:self,to:url) ? tr("已保存 PNG","PNG saved"):failure
        }
    }
}

extension RecapCard {
    func copy(on canvas:IslandView,to pasteboard:NSPasteboard)->Bool {
        guard let data=png(on:canvas) else {return false}
        pasteboard.clearContents()
        return pasteboard.setData(data,forType:.png)
    }
    func save(on canvas:IslandView,to url:URL)->Bool {
        guard let data=png(on:canvas) else {return false}
        do {try data.write(to:url,options:.atomic);return true}
        catch {return false}
    }
}
