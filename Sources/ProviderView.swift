import AppKit

func shortTokens(_ n:Int?) -> String {
    guard let n else {return "—"}
    return n<100_000 ? exact(n):million(n)
}
private func usedQuota(_ value:Double)->String {
    if value>=1_000_000 {return shortTokens(Int(value))}
    return value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier:"en_US")))
}

extension ProviderHub {
    func status(_ id:ProviderID)->String {
        guard let mode=modes[id] else {return tr("选择来源以启用","Choose a source to connect")}
        if busy.contains(id) {return tr("正在刷新…","Refreshing…")}
        if mode == .web,problems[id] != nil {return tr("在订阅页点击星轨扩展后刷新","Click Orbit on your plan page")}
        if mode == .local {
            if id == .kimi,taskSources.contains(id),totals[id]==nil {return tr("已同步任务","Tasks synced")}
            return problems[id]==nil ? id.localName:tr("未发现本机用量","No local usage found")
        }
        if let error=problems[id] {
            switch error {
            case .missingKey:return id == .deepseek ? tr("添加 Key 查询余额","Add a key to check balance"):tr("请添加订阅 Key","Add your plan key")
            case .missingCLI:return tr("请安装并登录 ","Set up ")+id.source
            case .unauthorized:return tr("请核对密钥或登录状态","Check key or sign-in")
            case .invalidResponse:return tr("未识别用量格式","Unknown usage format")
            case .network:
                if let date=readings[id]?.date {return tr("连接失败 · 上次 ","Offline · Last ")+hm(date)}
                return tr("连接失败，请重试","Connection failed")
            case .unsupported:return tr("该来源暂不可用","Unsupported source")
            case .unavailable:return tr("暂无数据，请检查登录","No data · Check sign-in")
            }
        }
        let source=mode == .web ? "Chrome":id.source
        if let date=readings[id]?.date {return source+"  ·  "+hm(date)}
        return source
    }
    func detail(_ id:ProviderID)->String {
        switch modes[id] {
        case .web:return tr("在 Chrome 订阅页点击星轨扩展，保持该页打开。","Click Orbit on your plan page in Chrome. Keep the tab open and refresh here.")
        case .local:return tr("自动同步本机记录，已导入的用量仍计入合计。","Local sessions sync automatically. Totals include imported usage.")
        case .plan,nil:
            switch id {
            case .deepseek:return tr("Key 仅查余额。用量来自本机记录、转发或导入。","Key for balance only. Usage comes from local logs, relay or imports.")
            case .grok:return tr("登录 Grok Build 查询额度。Token 仅统计本机会话。","Sign in to Grok Build to check quota. Token counts cover local sessions only.")
            case .kimi:return tr("Kimi Code 订阅或 Moonshot API 余额。","Kimi Code plan or Moonshot API balance.")
            case .minimax:return tr("M Plan 或 API Key，支持国内及国际版。也可登录 mmx。","M Plan or API key (China / Global), or sign in to mmx.")
            case .qwen:return tr("登录百炼 bl，优先查询 Token Plan。Token 来自本机 Qwen Code。","Sign in to bl. Token Plan takes priority. Tokens come from local Qwen Code.")
            case .glm:return tr("智谱或 Z.ai 套餐与余额，国内另查今昨 Token。","BigModel / Z.ai plan and balance. China also reports token usage for two days.")
            case .doubao:return tr("登录 arkcli。仅 Agent Plan 提供近 7 天的 Token 明细。","Sign in to arkcli. Only Agent Plan shows token details for the last 7 days.")
            case .tencent:return tr("TokenHub 用 tccli，CodeBuddy 自动读取本机会话。","TokenHub via tccli; CodeBuddy reads local sessions automatically.")
            case .baidu:return tr("在百度千帆控制台的用量页点击星轨 Chrome 扩展。","Click the Chrome extension on the Qianfan usage page.")
            case .hermes:return tr("读取 ~/.hermes/state.db 本机会话与多模型 Token 统计。","Reads local ~/.hermes/state.db sessions and multi-model token counts.")
            case .openclaw:return tr("读取 ~/.openclaw 会话日志的实时 Token 与任务状态。","Reads local ~/.openclaw session JSONL tokens and task activity.")
            case .opencode:return tr("读取 OpenCode 本地数据库与历史消息的 Token 和生成耗时。","Reads OpenCode SQLite and legacy message tokens with request timing.")
            case .cursor:return tr("只读统计本机 Cursor Agent 会话记录，不读取登录凭据。","Read-only local Cursor Agent transcripts. Never accesses auth tokens.")
            case .copilot:return tr("只读统计 ~/.copilot/session-state 本机 Copilot 会话用量。","Read-only local ~/.copilot/session-state usage and cache logs.")
            case .workbuddy:return tr("添加个人访问令牌查询 WorkBuddy 积分，并自动同步 ~/.workbuddy 会话用量。","Add a personal access token for WorkBuddy credits, or sync local ~/.workbuddy sessions.")
            }
        }
    }
}

extension IslandView {
    func providerLogo(_ id:ProviderID,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,darkSurface:Bool=false) {
        let rect=r(x,y,size,size)
        if let im=OrbitGlyph.bundledIcon(named:id.rawValue,darkInk:!darkSurface && isLightTheme) {
            im.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.high.rawValue])
        } else {label(String(id.name.prefix(1)),rect,size*0.68,.semibold,darkSurface ? .white:text,.center)}
    }
    func miniProvider(_ id:ProviderID) {
        let limit=controller.providers.readings[id]?.quotaWindows.sorted{($0.minutes==300 ? 0:$0.minutes)<($1.minutes==300 ? 0:$1.minutes)}.first
        providerLogo(id,19,top/2-9,18,darkSurface:true)
        let left=limit?.remaining ?? controller.balance(.provider(id)) ?? "—"
        label(left,r(39,0,wing-39,top),left.count>6 ? 10:12.5,.semibold,(limit?.left ?? 100)<=10 ? rgb(0xFFCA7D):.white,.center,true)
        let target=r(w-wing+4,0,wing-21,top)
        tap(bounds){[unowned self] in controller.show(.desk)}
        if let item=controller.pendingTurn,item.provider==id {
            let permission=item.state == .permission
            symbol(permission ? "lock.shield":"questionmark.circle",r(target.midX-31,0,18,top),rgb(0xFFCA7D),14)
            label(permission ? tr("授权","Review"):tr("回答","Reply"),r(target.midX-12,0,47,top),11.5,.semibold,rgb(0xFFCA7D),.center)
            tap(target){[unowned self] in controller.openTask(item)}
        } else if let speed=controller.liveText(.provider(id)) {
            rateLabel(speed,target,11,darkSurface:true)
            tap(target){[unowned self] in controller.show(.tasks)}
        } else if let reset=limit?.reset {
            label(shortRemaining(reset),target,12,.medium,rgb(0xE9EFFB,0.92),.center,true)
        } else if controller.journal.active.contains(where:{$0.provider==id}) {
            runningOrbit(r(target.midX-11,top/2-11,22,22))
        } else {label(tr("概览","Overview"),target,12,.medium,rgb(0xE9EFFB,0.88),.center)}
    }
    func providerCard(_ id:ProviderID,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ today:TokenSeries) {
        let hub=controller.providers
        let reading=hub.readings[id],windows=reading?.quotaWindows ?? []
        let current=today.providers[id]
        let total=hub.totals[id]
        let cache=(current ?? total)?.cache
        providerLogo(id,x,y+2,22)
        let n=label(id.name,r(x+29,y,width-61,26),16,.semibold)
        let badge=reading?.plan ?? (hub.modes[id] == .local ? tr("本机","Local"):"")
        let badgeBox=r(x+36+n,y+3,min(width-n-68,78),20)
        if !badge.isEmpty && badgeBox.width>=30 {
            fill(badgeBox,wash,6)
            label(badge,badgeBox,10,.medium,sub,.center)
        }
        if hub.modes[id]==nil {
            label(tr("本机已安装","On this Mac"),r(x,y+29,width,18),11,.medium,muted)
            let button=r(x+width/2-47,y+86,94,30)
            fill(button,wash,9)
            label(tr("连接服务","Connect"),button,12.5,.medium,mint,.center)
            tap(r(x-8,y-2,width+16,207)){[unowned self] in controller.providerSettings(id)}
            return
        }
        label(controller.contextText(.provider(id)) ?? hub.status(id),r(x,y+29,width,18),11,.medium,muted)
        tap(r(x-6,y-2,width+12,168)){[unowned self] in controller.providerSettings(id)}
        let refresh=r(x+width-24,y-1,28,28)
        symbol(hub.busy.contains(id) ? "ellipsis":"arrow.clockwise",refresh,sub,12)
        tap(refresh){hub.refresh(id,force:true)}
        let balance=controller.balance(.provider(id))
        let cost=hub.todayCost(id)
        let end:CGFloat=cost==nil ? 170:158
        let showCache=cache?.rate != nil && windows.count<4
        let room=end-52-(showCache ? 24:0)
        if !windows.isEmpty {
            let priority:(Int)->Int={n in n==300 ? 0:n==10080 ? 1:2}
            let rows=windows.sorted{priority($0.minutes)<priority($1.minutes)}.prefix(balance==nil ? 4:3)
            let area=room-(balance==nil ? 0:23)
            let step=min(CGFloat(51),area/CGFloat(rows.count))
            for (j,limit) in rows.enumerated() {
                let line=y+52+(area-CGFloat(rows.count)*step)/2+CGFloat(j)*step
                label(limit.label,r(x,line,53,21),11.5,.medium,sub)
                label(limit.reset.map(shortRemaining) ?? "—",r(x+53,line,width-110,21),11,.medium,muted,.center,true)
                label(limit.remaining,r(x+width-56,line,56,21),15,.semibold,limit.left<=10 ? gold:text,.right,true)
                if step>30 {
                    fill(r(x,line+25,width,3),rule,1.5)
                    if limit.left>0 {fill(r(x,line+25,width*limit.left/100,3),limit.left<=10 ? gold:mint,1.5)}
                }
            }
            if let balance {
                label(tr("余额","Balance"),r(x,y+52+area,width,21),12,.medium,sub)
                label(balance,r(x+60,y+52+area,width-60,21),13,.semibold,text,.right,true)
            }
        } else if let balance {
            label(tr("可用余额","Balance"),r(x,y+room/2+21,width,19),12,.medium,sub)
            label(balance,r(x-1,y+room/2+39,width+1,43),26,.medium,reading?.available==false ? gold:text,.left,true)
        } else {
            label(tr("暂无额度数据","No quota data"),r(x,y+room/2+39,width,25),12.5,.medium,muted,.center)
        }
        if showCache,let cache {
            label(current==nil ? tr("累计缓存命中率","All-time hit rate"):tr("今日缓存命中率","Today's hit rate"),r(x,y+end-25,width-70,22),11.5,.medium,sub)
            label(cache.percent,r(x+width-73,y+end-25,73,22),13,.medium,mint,.right,true)
        }
        fill(r(x,y+end,width,0.65),rule)
        let row=y+end+(cost==nil ? 9:2)
        label(tr("今日 Token","Tokens today"),r(x,row,width-93,22),12,.medium,sub)
        label(shortTokens(current?.tokens),r(x+width-104,row,104,22),15,.semibold,current==nil ? muted:text,.right,true)
        if let cost {
            label(tr("今日消费","Spent today"),r(x,row+21,width-95,20),11,.medium,sub)
            label(cost,r(x+width-117,row+21,117,20),12,.semibold,mint,.right,true)
        }
        tap(r(x-5,y+end,width+10,210-end)){[unowned self] in controller.selectProvider(id,period:.today);controller.show(.tokens)}
    }
    private func action(_ title:String,_ rect:NSRect,_ highlighted:Bool=false,_ perform:@escaping ()->Void) {
        fill(rect,highlighted ? mint.withAlphaComponent(0.14):wash,8,highlighted ? mint.withAlphaComponent(0.28):nil)
        label(title,rect.insetBy(dx:4,dy:0),12,.medium,highlighted ? mint:sub,.center)
        tap(rect,perform)
    }
    func connectionPanel() {
        let hub=controller.providers,id=hub.selected,mode=hub.modes[id],x:CGFloat=226,end=w-50,width=end-x,y=top+15
        label(tr("服务与用量","Connections"),r(48,y,110,22),15,.semibold)
        let cards=Agent.allCases.map(ServiceCard.native)+ProviderID.allCases.map(ServiceCard.provider)
        let selection=controller.nativeConnection.map(ServiceCard.native) ?? .provider(id)
        let capacity=13,maxOffset=max(0,cards.count-capacity)
        let offset=max(0,min(maxOffset,connectionOffset))
        if offset != connectionOffset {connectionOffset=offset}
        if maxOffset>0 {
            let up=r(156,y+1,16,20),down=r(173,y+1,16,20)
            symbol("chevron.up",up,offset>0 ? sub:muted.withAlphaComponent(0.35),10,.semibold)
            symbol("chevron.down",down,offset<maxOffset ? sub:muted.withAlphaComponent(0.35),10,.semibold)
            if offset>0 {tap(up){[unowned self] in connectionOffset=max(0,connectionOffset-3);needsDisplay=true}}
            if offset<maxOffset {tap(down){[unowned self] in connectionOffset=min(maxOffset,connectionOffset+3);needsDisplay=true}}
        }
        for (i,card) in cards.dropFirst(offset).prefix(capacity).enumerated() {
            let b=r(39,y+28+CGFloat(i)*26.2,149,24.5)
            if card==selection {fill(b,wash,8,rule)}
            edgeIcon(card,in:r(50,b.midY-8,16,16))
            label(card.name,r(74,b.minY,94,26),12.5,card==selection ? .semibold:.medium,card==selection ? text:sub)
            if controller.services.cards.contains(card) {fill(r(171,b.midY-2.5,5,5),mint,3)}
            tap(b){[unowned self] in
                switch card {
                case .native(let a):controller.nativeConnection=a
                case .provider(let key):controller.nativeConnection=nil;hub.selected=key
                }
                hub.message=nil;controller.redraw()
            }
        }
        fill(r(203,y+3,0.7,358),rule)
        if let a=controller.nativeConnection {
            let card=ServiceCard.native(a)
            let installed=controller.services.native.contains(a)
            logo(a,x,y+4,26)
            label(a == .openAI ? "ChatGPT / Codex":a.rawValue,r(x+36,y,width-148,32),18,.semibold)
            if installed {
                action(tr("刷新","Refresh"),r(end-93,y,93,30)){[unowned self] in controller.refresh(a)}
            }
            let notes:String
            switch a {
            case .openAI:notes=tr("共用账户额度，读取本机 Codex 会话。","Shared allowance and local Codex sessions.")
            case .gemini:notes=tr("通过 Chrome 同步会员额度，并读取本机 Gemini CLI 用量。","Chrome syncs quotas. Includes local Gemini CLI usage.")
            case .antigravity:notes=tr("读取 Antigravity 独立额度与本机任务、Token 记录。","Reads independent Antigravity quotas, tasks and tokens.")
            case .claude:notes=tr("读取 Claude 桌面额度和本机 Claude Code 会话。","Desktop quotas and local Claude Code sessions.")
            }
            label(notes,r(x,y+45,width,22),12,.medium,sub)
            let state=installed ? controller.membership(a) ?? tr("已识别","Detected"):tr("尚未检测到客户端","Client not detected")
            label(state,r(x,y+86,width,24),14,.semibold,installed ? mint:sub)
            let box=r(x,y+126,width,130)
            pane(box)
            allowanceRings(card,EdgeSummary(controller,card:card),in:box.insetBy(dx:18,dy:14))
            if installed {
                action(tr("打开客户端","Open app"),r(x,y+294,121,34)){[unowned self] in controller.openClient(card)}
                action(tr("用量趋势  ›","Token trend  ›"),r(end-123,y+294,123,34)){[unowned self] in choose(card,span:.all)}
            }
            return
        }
        providerLogo(id,x,y+4,26)
        label(id.name,r(x+36,y,width-260,32),19,.semibold)
        action(tr("官网 ↗","Web ↗"),r(end-66,y,66,29)){[unowned self] in controller.openProvider(id)}
        if mode != nil {
            action(hub.pinned==id ? tr("取消固定","Unpin"):tr("固定刘海","Pin"),r(end-158,y,83,29),hub.pinned==id){hub.pin(hub.pinned==id ? nil:id)}
            action(tr("停用","Disable"),r(end-235,y,68,29)){[unowned self] in controller.disableProvider(id)}
        }
        if mode==nil && controller.services.inventory.providers.contains(id) && !hub.hidden.contains(id) {
            action(tr("隐藏","Hide"),r(end-143,y,68,29)){[unowned self] in controller.disableProvider(id)}
        }
        label(hub.status(id),r(x,y+36,width-35,20),12,.medium,hub.problems[id]==nil ? muted:gold)
        if mode != nil {
            let refresh=r(end-28,y+30,30,30)
            symbol("arrow.clockwise",refresh,sub,13)
            tap(refresh){hub.message=nil;hub.refresh(id,force:true)}
        }
        for (i,item) in id.modes.enumerated() {
            action(item.name,r(x+CGFloat(i)*109,y+67,100,30),item==mode){[unowned self] in
                controller.connectProvider(id,item)
            }
        }
        if id.supportsKey && (mode == .plan || mode==nil) {
            action(tr("管理 Key","Edit key"),r(end-96,y+67,96,30)){[unowned self] in controller.editKey(id)}
        }
        label(hub.detail(id),r(x,y+104,width,23),11.5,.regular,sub)
        fill(r(x,y+139,width,0.7),rule)
        let usage=hub.totals[id]
        if id == .deepseek && mode != .local {
            let value=hub.readings[id]
            label(tr("可用余额","Balance"),r(x,y+151,90,20),12,.medium,sub)
            label(value?.money(value?.balance) ?? "—",r(x,y+173,171,33),25,.medium,value?.available==false ? gold:text,.left,true)
            label(tr("充值 ","Paid ")+(value?.money(value?.toppedUp) ?? "—")+"    "+tr("赠送 ","Grant ")+(value?.money(value?.granted) ?? "—"),r(x+175,y+147,width-175,19),12,.regular,sub,.right,true)
            label(tr("输入 ","Input ")+exact(usage?.input)+"    "+tr("输出 ","Output ")+exact(usage?.output),r(x+175,y+167,width-175,19),12,.regular,sub,.right,true)
            label(tr("命中 ","Hit ")+exact(usage?.measured==0 ? nil:usage?.cache.hit)+"    "+tr("未命中 ","Miss ")+exact(usage?.measured==0 ? nil:usage?.cache.miss),r(x+175,y+187,width-175,19),12,.regular,sub,.right,true)
            let running=hub.metering || hub.starting
            action(running ? tr("关闭转发","Stop relay"):tr("开启本机转发","Start relay"),r(x,y+217,114,30),hub.metering){[unowned self] in controller.relayPrompt()}
            if hub.metering {
                action(tr("复制地址","Copy URL"),r(x+122,y+217,92,30)){[unowned self] in controller.copyURL(DeepSeekMeter.baseURL)}
                action("Anthropic",r(x+222,y+217,90,30)){[unowned self] in controller.copyURL(DeepSeekMeter.anthropicURL)}
            }
            action(tr("导入用量","Import"),r(end-168,y+217,86,30)){[unowned self] in controller.importUsage()}
            action(tr("清空","Clear"),r(end-74,y+217,74,30)){[unowned self] in controller.clearUsage()}
            let note=hub.metering ? DeepSeekMeter.baseURL:tr("账单支持 ZIP、CSV。JSON、JSONL 需含时间、ID 和用量。","Statements (ZIP/CSV) or responses with a timestamp, ID and usage (JSON/JSONL).")
            label(hub.message ?? note,r(x,y+252,width,24),11.5,.medium,hub.message==nil ? muted:mint)
        } else if let value=hub.readings[id],!value.validWindows.isEmpty {
            for (j,limit) in value.validWindows.prefix(4).enumerated() {
                let row=y+149+CGFloat(j)*31
                label(limit.label,r(x,row,63,23),12,.medium,sub)
                label(tr("剩余 ","Left ")+limit.remaining,r(x+66,row,97,23),13,.semibold,limit.left<=10 ? gold:mint)
                let units:String
                if let total=limit.total,let used=limit.used {
                    let name:String
                    switch limit.unit?.lowercased() {
                    case "credits":name=tr("积分","credits")
                    case "messages":name=tr("条","msgs")
                    case "requests","mcp":name=tr("次","req")
                    default:name=limit.unit ?? ""
                    }
                    units=tr("已用 ","Used ")+usedQuota(used)+" / "+usedQuota(total)+" "+name
                }
                else {units=String(format:tr("已用 %.1f%%","Used %.1f%%"),limit.usedPercent)}
                label(units,r(x+166,row,width-318,23),11.5,.medium,sub,.left,true)
                label(limit.reset.map{tr(shortRemaining($0)+" 后重置","Resets in "+shortRemaining($0))} ?? tr("无重置时间","Reset unavailable"),r(end-150,row,150,23),11.5,.medium,sub,.right,true)
            }
        } else {
            let info=mode == .local ? id.localName:mode == .web ? "Chrome":id.source
            symbol(mode == .local ? "internaldrive":"link",r(x,y+166,width,30),mint,20)
            label(info,r(x,y+200,width,26),14,.semibold,text,.center)
            label(tr("切换来源不会清空已同步的 Token 记录。","Changing sources keeps synced token history."),r(x,y+230,width,23),11.5,.medium,muted,.center)
        }
        fill(r(x,y+286,width,0.7),rule)
        let aggregate=hub.readings[id]?.aggregate
        label(aggregate==nil ? tr("累计 Token","All tokens"):tr("套餐 Token","Plan tokens"),r(x,y+300,148,19),12,.medium,sub)
        label(shortTokens(aggregate?.total ?? usage?.tokens),r(x,y+321,158,30),19,.medium,text,.left,true)
        label(tr("缓存命中率","Cache hit rate"),r(x+170,y+300,143,19),12,.medium,sub)
        let rate=aggregate.map{CacheSample(hit:$0.hit ?? 0,miss:$0.miss ?? 0).percent} ?? usage?.cache.percent
        label(rate ?? "—",r(x+170,y+321,127,30),19,.medium,mint,.left,true)
        if mode != nil && controller.services.cards.contains(.provider(id)) {
            action(tr("用量趋势  ›","Token trend  ›"),r(end-119,y+309,119,33)){[unowned self] in controller.selectProvider(id,period:.all);controller.show(.tokens)}
        }
    }
}
