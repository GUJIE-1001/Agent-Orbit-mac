import AppKit

private extension RankingScope {
    var title:String {
        switch self {
        case .all:return tr("全部模型","All")
        case .weights:return tr("开放权重","Open weights")
        case .permissive:return tr("开源许可","Open license")
        }
    }
}

private extension RankingField {
    var title:String {
        switch self {
        case .overall:return tr("综合","Overall")
        case .coding:return tr("编程","Coding")
        case .webdev:return tr("前端","WebDev")
        case .hard_prompts:return tr("复杂问题","Hard prompts")
        case .agent:return "Agent"
        case .chinese:return tr("中文","Chinese")
        case .math:return tr("数学","Math")
        case .vision:return tr("视觉","Vision")
        }
    }
}

private extension RankingQuery {
    var method:String {
        switch field {
        case .overall:
            return epoch ? tr("跨基准能力指数 · 无投票","Multi-benchmark index · No votes"):
                tr("匿名文本对比投票","Blind text comparisons")
        case .coding:
            return agent ? tr("Arena · 编程会话指数","Arena · Coding session index"):
                tr("Arena · 编程回答对比投票","Arena · Coding answer votes")
        case .agent:return tr("Arena · 多步任务表现 · 真实会话指数","Arena · Multi-step tasks · Session index")
        case .webdev:return tr("Arena · 前端页面生成 · 用户对比投票","Arena · Web page generation · User votes")
        case .hard_prompts:return tr("Arena · 复杂问题回答 · 用户对比投票","Arena · Hard prompts · User votes")
        case .chinese:return tr("Arena · 中文回答 · 用户对比投票","Arena · Chinese responses · User votes")
        case .math:return tr("Arena · 数学回答 · 用户对比投票","Arena · Math responses · User votes")
        case .vision:return tr("Arena · 读图回答 · 用户对比投票","Arena · Visual questions · User votes")
        }
    }
}

private extension RankingSnapshot.Entry {
    var access:String {
        switch license {
        case "Proprietary":return tr("专有许可",license)
        case "Limited access":return tr("有限访问",license)
        case "Open weights (unrestricted)":return tr("开放权重（无限制）",license)
        case "Open weights (restricted use)":return tr("开放权重（限制用途）",license)
        case "Open weights (non-commercial)":return tr("开放权重（非商业）",license)
        case "API access":return tr("API 访问",license)
        case "Hosted access (no API)":return tr("托管访问（无 API）",license)
        case "Unreleased":return tr("尚未发布",license)
        case "Unknown":return tr("未知",license)
        default:return license
        }
    }
    var developer:String {
        switch organization.lowercased() {
        case "openai":return "OpenAI"
        case "nvidia":return "NVIDIA"
        case "deepseek":return "DeepSeek"
        case "bytedance":return "ByteDance"
        case "xai":return "xAI"
        case "zai":return "Z.ai"
        case "ibm":return "IBM"
        case "minimax":return "MiniMax"
        case "stepfun":return "StepFun"
        default:return organization==organization.lowercased() ? organization.capitalized:organization
        }
    }
    var brand:ServiceCard? {
        switch organization.lowercased() {
        case "openai":return .native(.openAI)
        case "google","google deepmind":return .native(.gemini)
        case "anthropic":return .native(.claude)
        case "deepseek":return .provider(.deepseek)
        case "alibaba","qwen":return .provider(.qwen)
        case "moonshot","moonshot ai":return .provider(.kimi)
        case "xai":return .provider(.grok)
        case "zai","z.ai","zhipu","zhipu ai":return .provider(.glm)
        case "minimax":return .provider(.minimax)
        case "tencent":return .provider(.tencent)
        case "baidu":return .provider(.baidu)
        default:return nil
        }
    }
}

extension IslandView {
    private var board:NSRect {
        let b=workBody,header:CGFloat=b.width<540 ? 146:116
        return r(b.minX,b.minY+header,b.width,max(100,b.height-header))
    }
    private func drawMethod(_ query:RankingQuery,above box:NSRect) {
        var left=box.minX+6
        if query.field.multiple {
            let segment=r(box.minX,box.minY-37,min(box.width*0.49,226),29)
            segmentedBar(segment,radius:14)
            let width=(segment.width-6)/2
            let titles=query.field == .overall ? ["Epoch ECI",tr("Arena 对话","Arena chat")]:
                [tr("编程任务","Coding tasks"),tr("回答偏好","Chat votes")]
            for i in 0...1 {
                let cell=r(segment.minX+3+CGFloat(i)*width,segment.minY+3,width,23)
                let selected=query.preference==(i==1)
                segmentedPill(cell,active:selected,radius:11)
                label(titles[i],cell,11.5,.semibold,selected ? mint:sub,.center)
                tap(cell){[unowned self] in rankings.select(query.field,rankings.scope,preference:i==1)}
            }
            left=segment.maxX+8
        }
        label(query.method,r(left,box.minY-37,box.maxX-left-6,29),11.5,.medium,sub,query.field.multiple ? .right:.left)
    }
    private var rankingCapacity:Int {max(1,Int((board.height-73)/44))}
    private func moveRankings(_ amount:Int) {
        let next=max(0,min(rankings.rows.count-rankingCapacity,rankings.offset+amount))
        if next != rankings.offset {rankings.offset=next;rankings.highlight=nil;needsDisplay=true}
    }
    func rankingScroll(_ event:NSEvent) {
        let delta=event.scrollingDeltaY
        guard delta != 0,event.momentumPhase.isEmpty else {return}
        if event.timestamp-wheelTime>0.3 {wheelTravel=0}
        wheelTime=event.timestamp
        wheelTravel-=delta
        if event.hasPreciseScrollingDeltas && abs(wheelTravel)<27 {return}
        moveRankings(wheelTravel>0 ? 1:-1)
        wheelTravel=0
    }
    func rankingHome() {
        rankings.show{[weak self] in self?.needsDisplay=true}
        let b=workBody,box=board
        let compact=b.width<540
        let segment=r(b.minX,b.minY,compact ? b.width:288,32)
        segmentedBar(segment,radius:16)
        let step=(segment.width-6)/3
        for (i,s) in RankingScope.allCases.enumerated() {
            let cell=r(segment.minX+3+CGFloat(i)*step,segment.minY+3,step,26)
            let selected=s==rankings.scope
            segmentedPill(cell,active:selected,radius:13)
            label(s.title,cell,11.5,.semibold,selected ? mint:sub,.center)
            tap(cell){[unowned self] in rankings.select(rankings.field,s)}
        }
        let refresh=r(b.maxX-32,b.minY+(compact ? 34:0),32,30)
        let left=compact ? b.minX:segment.maxX+6
        let query=rankings.query
        let date=rankings.snapshot.map{$0.published ?? $0.checked.formatted(Date.ISO8601FormatStyle(timeZone:.current).year().month().day())} ?? ""
        let caption=rankings.failed ? tr("缓存","Cached"):rankings.loading ? tr("更新中","Refreshing"):
            query.epoch ? tr("查询于","Checked"):tr("榜单发布","Published")
        let sourceName=query.epoch ? "Epoch AI":"Arena"
        let boardName=sourceName+" · "+rankings.scope.title+" · "+rankings.field.title+" · "+query.method
        if !date.isEmpty {
            label(caption+"  "+date,r(left,refresh.minY,refresh.minX-left-6,30),11.5,.medium,
                  rankings.failed ? gold:sub,.right,true)
        }
        symbol(rankings.loading ? "hourglass":"arrow.clockwise",refresh,sub,14,.semibold)
        tap(refresh){[unowned self] in rankings.refresh()}
        let columns=compact ? 4:8
        let row:CGFloat=compact ? 25:32
        let start=compact ? b.minY+62:b.minY+40
        // Unified frosted segmented bar for Row 2 category tabs so every label stays crystal clear on bright glass & light surfaces.
        if compact {
            for rIdx in 0..<2 {
                let bar=r(b.minX,start+CGFloat(rIdx)*(row+4),b.width,row)
                segmentedBar(bar,radius:11)
                let slot=(bar.width-6)/4
                for cIdx in 0..<4 {
                    let i=rIdx*4+cIdx
                    guard RankingField.allCases.indices.contains(i) else {continue}
                    let f=RankingField.allCases[i]
                    let cell=r(bar.minX+3+CGFloat(cIdx)*slot,bar.minY+2.5,slot,bar.height-5)
                    let selected=f==rankings.field
                    segmentedPill(cell,active:selected,radius:8.5)
                    let name=slot<80 && Language.english && f == .hard_prompts ? "Hard":f.title
                    label(name,cell,11.5,.semibold,selected ? (isLightTheme ? text:mint):sub,.center)
                    tap(cell){[unowned self] in rankings.select(f,rankings.scope)}
                }
            }
        } else {
            let bar=r(b.minX,start,b.width,row)
            segmentedBar(bar,radius:12)
            let slot=(bar.width-6)/CGFloat(columns)
            for (i,f) in RankingField.allCases.enumerated() {
                let cell=r(bar.minX+3+CGFloat(i)*slot,bar.minY+3,slot,bar.height-6)
                let selected=f==rankings.field
                segmentedPill(cell,active:selected,radius:9)
                let name=slot<80 && Language.english && f == .hard_prompts ? "Hard":f.title
                label(name,cell,11.5,.semibold,selected ? (isLightTheme ? text:mint):sub,.center)
                tap(cell){[unowned self] in rankings.select(f,rankings.scope)}
            }
        }
        drawMethod(query,above:box)
        pane(box)
        if query.epoch && rankings.scope == .permissive {
            let message=tr("ECI 未提供具体许可","ECI does not list individual licenses")
            let action=tr("查看 Arena 开源许可榜  ›","View Arena open-license ranking  ›")
            setAccessibilityLabel(boardName+" · "+message+" · "+action)
            label(message,r(box.minX,box.midY-39,box.width,24),13,.semibold,sub,.center)
            let button=r(box.midX-125,box.midY-5,250,32)
            fill(button,mint.withAlphaComponent(0.13),16,mint.withAlphaComponent(0.32))
            label(action,button,12,.semibold,mint,.center)
            tap(button){[unowned self] in rankings.select(.overall,.permissive,preference:true)}
        } else if !rankings.rows.isEmpty {
            rankings.offset=min(rankings.offset,max(0,rankings.rows.count-rankingCapacity))
            let visible=rankings.rows.dropFirst(rankings.offset).prefix(rankingCapacity)
            let scores=visible.enumerated().map { index,entry in
                let rank=rankings.position(rankings.offset+index)
                return "#\(rank) "+entry.name+" "+String(format:query.epoch ? "%.2f":"%.1f",entry.score)
            }
            setAccessibilityLabel(([boardName,caption+" "+date]+scores).joined(separator:" · "))
            drawRankingRows(box)
        } else {
            let loading=rankings.loading
            symbol(loading ? "chart.bar.xaxis":"network.slash",r(box.midX-20,box.midY-59,40,40),sub,24)
            let message=loading ? tr("正在获取榜单","Loading rankings"):
                rankings.failed ? tr("未能获取榜单，点此重试","Rankings unavailable. Click to retry."):
                tr("此分类暂无匹配模型","No matching models in this category")
            setAccessibilityLabel(boardName+" · "+message)
            label(message,r(box.minX,box.midY-12,box.width,24),13,.semibold,sub,.center)
            tap(box){[unowned self] in rankings.refresh()}
        }
        let source=r(box.minX+15,box.maxY-37,min(box.width-24,146),32)
        label(sourceName+"  ·  CC BY 4.0  ↗",source,11,.semibold,mint)
        tap(source){NSWorkspace.shared.open(query.source)}
    }
    private func drawRankingRows(_ box:NSRect) {
        let all=rankings.rows,capacity=rankingCapacity
        let offset=min(rankings.offset,max(0,all.count-capacity))
        let shown=all.dropFirst(offset).prefix(capacity)
        let y=box.minY+34
        let height=(box.height-73)/CGFloat(capacity)
        let votes=box.width>=483
        let x=box.minX+14
        let right=box.maxX-16
        let end=right-(votes ? (rankings.query.epoch ? 90:78):0)
        let wide=box.width>=580
        let plot=wide ? min(178,box.width*0.25):0
        let px=end-plot-66
        let modelX=x+33
        let modelWidth=px-modelX-8
        let low=shown.map{$0.low ?? $0.score}.min() ?? 0,high=shown.map{$0.high ?? $0.score}.max() ?? 1
        func point(_ score:Double)->CGFloat {px+6+CGFloat((score-low)/max(1,high-low))*(plot-12)}
        let epoch=rankings.query.epoch
        let title=epoch ? tr("模型发布","Released"):rankings.query.agent ? tr("会话","Sessions"):tr("票数","Votes")
        label("#",r(x,box.minY+1,26,32),11,.semibold,sub,.center)
        label(tr("模型","Model"),r(modelX,box.minY+1,modelWidth,32),11.5,.semibold,sub)
        if wide {label(tr("评分区间","Score interval"),r(px,box.minY+1,plot,32),11.5,.semibold,sub,.center)}
        label(epoch ? "ECI":tr("评分","Score"),r(end-64,box.minY+1,64,32),11.5,.semibold,sub,.right)
        if votes {label(title,r(right-76,box.minY+1,76,32),11.5,.semibold,sub,.right)}
        for (idx,entry) in shown.enumerated() {
            let rect=r(x-6,y+CGFloat(idx)*height,right-x+12,height)
            let cy=rect.midY
            let position=rankings.position(offset+idx)
            let tint=position==1 ? gold:position==2 ? (isLightTheme ? rgb(0x4F46E5):rgb(0xC6D9F9)):position==3 ? (isLightTheme ? rgb(0xEA580C):rgb(0xFFAB89)):mint
            fill(r(x,rect.minY,right-x,0.6),rule)
            let chosen=rankings.highlight==offset+idx
            if chosen {fill(rect.insetBy(dx:0,dy:2),wash,10,rule)}
            if position<=3 {fill(r(x+1,cy-12,24,24),tint.withAlphaComponent(0.17),8)}
            label(String(position),r(x,cy-10,26,20),12,.semibold,position<=3 ? tint:sub,.center,true)
            let icon=r(modelX+2,cy-10,20,20)
            if let brand=entry.brand {edgeIcon(brand,in:icon)}
            else {
                fill(icon,wash,7,rule)
                label(String((entry.organization.isEmpty ? entry.name:entry.organization).prefix(1)).uppercased(),icon,11,.semibold,sub,.center)
            }
            let name=r(modelX+31,cy-18,modelWidth-31,20)
            label(entry.name,name,12.5,.semibold,text)
            let origin=entry.developer.isEmpty ? entry.access:entry.developer+"  ·  "+entry.access
            label(origin,r(name.minX,cy+1,name.width,17),10.5,.medium,sub)
            if wide {
                fill(r(px+4,cy-1,plot-8,2),rule,1)
                if let a=entry.low,let b=entry.high {
                    fill(r(point(a),cy-2,max(2,point(b)-point(a)),4),tint.withAlphaComponent(0.50),2)
                }
                fill(r(point(entry.score)-4,cy-4,8,8),tint,4)
            }
            label(String(format:epoch ? "%.2f":"%.1f",entry.score),r(end-64,cy-13,64,26),13,.semibold,text,.right,true)
            if votes {label(entry.release ?? entry.samples.map{exact($0)} ?? "—",r(right-76,cy-13,76,26),11.5,.medium,sub,.right,true)}
            tap(rect){[unowned self] in rankings.highlight=chosen ? nil:offset+idx;needsDisplay=true}
        }
        let foot=box.maxY-39
        fill(r(x,foot,right-x,0.6),rule)
        let last=offset+shown.count
        label("\(offset+1)–\(last) / \(all.count)",r(right-134,foot+3,86,32),11,.medium,sub,.right,true)
        for i in 0...1 {
            let next=i==1
            let area=r(right-44+CGFloat(i)*24,foot+3,24,32)
            let enabled=next ? last<all.count:offset>0
            symbol(next ? "chevron.down":"chevron.up",area,enabled ? sub:rule,11,.semibold)
            if enabled {tap(area){[unowned self] in moveRankings(next ? capacity:-capacity)}}
        }
        let info:String
        if let selected=rankings.highlight,shown.indices.contains(selected) {
            let entry=all[selected]
            if let a=entry.low,let b=entry.high {
                info=String(format:epoch ? "ECI #%d  ·  %.2f – %.2f":"Arena #%d  ·  %.1f – %.1f",entry.rank,a,b)
            } else {info=tr("未发布区间","No interval published")}
        } else if epoch {
            info=tr("按 ECI 降序 · 同分并列","ECI score · Ties share rank")
        } else {
            switch rankings.scope {
            case .all:info=wide ? tr("按官方名次排列 · 点选查看评分区间","Official rank · Select a row for its interval"):tr("点选查看评分区间","Select for score range")
            case .weights:info=tr("按许可筛选 · 含社区协议","Includes community licenses")
            case .permissive:info=tr("仅 MIT、Apache 2.0 和 BSD 许可","MIT, Apache 2.0 or BSD")
            }
        }
        if box.width>=483 {label(info,r(x+139,foot+3,box.width-310,32),10.5,.medium,sub,.center)}
    }
}
