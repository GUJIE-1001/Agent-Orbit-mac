#if VERIFY
extension Controller {
    func verify(_ args:[String]) {
        let folder=URL(fileURLWithPath:args[1])
        func check(_ test:Bool,_ what:String) {
            print(test ? "PASS":"FAIL",what)
            fflush(stdout)
            if !test {exit(2)}
        }
        func shot(_ name:String,_ source:NSView?=nil) {
            // Capture the real layer tree, including scrollers and dynamic overlays.
            let view=source ?? canvas
            if source==nil && !window.isVisible {window.orderFrontRegardless()}
            view.needsDisplay=true
            view.layoutSubtreeIfNeeded()
            view.window?.displayIfNeeded()
            guard let layer=view.layer else {exit(3)}
            let scale=layer.contentsScale
            let w=Int(view.bounds.width*scale),h=Int(view.bounds.height*scale)
            guard let pixels=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,
                samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
                let context=NSGraphicsContext(bitmapImageRep:pixels)?.cgContext else {exit(3)}
            context.scaleBy(x:scale,y:scale)
            if layer.isGeometryFlipped {
                context.translateBy(x:0,y:layer.bounds.height)
                context.scaleBy(x:1,y:-1)
            }
            layer.render(in:context)
            try! pixels.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
            if name=="34-Orbit" {
                // Both lower corners of the old rectangular texture extended
                // past the shell. Sample just inside its former bottom edge.
                let y=Int((view.bounds.height-9)*scale)
                let x=Int(31*scale)
                check([x,w-1-x].allSatisfy{pixels.colorAt(x:$0,y:y)?.alphaComponent==0} &&
                      pixels.colorAt(x:w/2,y:y)?.alphaComponent==1,"orbit corners are transparent outside the shell")
            }
            if name=="03-任务" {
                let frame=canvas.columnFrame(1)
                let x=Int((frame.minX+38)*scale),y=Int((frame.minY+18)*scale)
                let ink=(x..<x+220).contains{(pixels.colorAt(x:$0,y:y)?.redComponent ?? 0)>0.75}
                check(ink,"task text is visible on the first frame")
            }
            print(name,view.bounds.size)
        }
        func click(_ x:CGFloat,_ y:CGFloat) {
            let at=canvas.convert(CGPoint(x:x,y:y),to:nil)
            for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                if let e=NSEvent.mouseEvent(with:kind,location:at,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {if kind == .leftMouseDown {check(window.contentView?.hitTest(at) === canvas,"click routed to panel");canvas.mouseDown(with:e)}}
            }
        }
        func q(_ n:Int,_ week:Int,_ hours:Int)->Quota {
            Quota(primary:WindowLimit(left:n,reset:Date().addingTimeInterval(Double(hours)*3600+480),minutes:300),
                  week:WindowLimit(left:week,reset:Date().addingTimeInterval(371200),minutes:10080),
                  date:Date().addingTimeInterval(-360),live:true)
        }
        Language.english=false
        let now=Date()
        foreground = .openAI;exposed = .openAI
        data.codex=q(97,64,3);data.gemini=q(100,98,4);data.claude=q(76,46,1)
        data.codex?.plan="Plus";data.gemini?.plan="Ultra 20×";data.claude?.plan="Max"
        let labels=["整理调研记录与访谈摘要","Review pull request 1320","检查移动端的布局和导航","Update typography scale","复查颜色与对比度","Build release archive"]
        var sample=TokenBook()
        for i in 0..<12 {
            let job=Job(id:"sample-\(i)",agent:Agent.allCases[i%3],title:labels[i%labels.count],start:now.addingTimeInterval(-Double(65+i*378)),isCodex:i%6==3)
            if i<2 {data.jobs.append(job)}
            else {recent.append(ResultEvent(job:job,end:i==5 ? .stop:.done,at:now.addingTimeInterval(-Double(i*321))))}
            sample.turns[job.id]=(i+1)*1286934
        }
        let cal=Calendar.current
        let hour=cal.dateInterval(of:.hour,for:now)!.start
        for i in 0..<280 {
            let bucket=Int(cal.date(byAdding:.day,value:-i,to:hour)!.timeIntervalSince1970)
            for (j,a) in Agent.allCases.enumerated() {
                let v=[18,9,13,6,16,8,7,1,1,5,4,8,2,17][i%14]
                sample.hours[a,default:[:]][bucket]=v*1836712/(1+j*2)
            }
        }
        book=sample
        indexed=true
        synced=true
        show(.mini)
        check(page == .mini && showPanel,"mini visible")
        window.alphaValue=0;window.ignoresMouseEvents=true
        shot("01-刘海")
        if let s=WindowVisibility.islandScreen,let a=s.auxiliaryTopLeftArea,let b=s.auxiliaryTopRightArea {
            check(abs(a.maxX-window.frame.minX-90)<1 && abs(window.frame.maxX-b.minX-90)<1,"camera clearance")
        }
        check(!Page.mini.outline(canvas.bounds.size).contains(CGPoint(x:3,y:9)) && Page.mini.outline(canvas.bounds.size).contains(CGPoint(x:7,y:1)),"concave shoulders")
        click(45,top/2)
        check(page == .desk && memory != nil,"open from left wing")
        shot("02-概览")
        data.gemini?.plan="Ultra"
        redraw()
        shot("29-Ultra")
        check(membership(.gemini)=="Ultra","unresolved Ultra keeps its own badge")
        data.gemini?.plan="Ultra 20×"
        redraw()
        let width=canvas.w
        let swap=49+(width-56)/3*2-42-42
        data.gemini?.googleTag="account-A"
        let ordinaryQuota=data.gemini
        let today=book.series(.today)
        book.gravityHours[Int(hour.timeIntervalSince1970)]=2_342_000
        let beforeSwap=today.count(nil)
        self.gravity=q(84,39,2)
        self.gravity?.googleTag="account-A"
        self.gravity?.date=now.addingTimeInterval(-3600)
        self.gravity?.week=WindowLimit(left:39,reset:now.addingTimeInterval(620000),minutes:10080)
        click(swap,top+31)
        check(page == .desk && showingGravity && overviewQuota(.gemini)?.first?.left==84 &&
              overviewQuota(.gemini)?.date != data.gemini?.date && overviewQuota(.gemini)?.week != data.gemini?.week,
              "switch to independent Antigravity balances, update and reset")
        check(membership(.gemini)=="Ultra 20×" && overviewQuota(.gemini)?.plan==nil,
              "same Google account shares the badge without replacing quota fields")
        check(book.gravityToday(today)==2_342_000 && today.count(.gemini) != 2_342_000 &&
              book.series(.today).count(nil)==beforeSwap,"separate Antigravity today preserves combined totals")
        shot("23-Antigravity")
        self.gravity?.googleTag="account-B"
        check(membership(.gemini)==nil,"different Google account has no borrowed badge")
        shot("30-SeparateAccounts")
        self.gravity?.plan="Plus"
        check(membership(.gemini)=="Plus","independent subscription still visible for another account")
        self.gravity?.plan=nil;self.gravity?.googleTag=nil
        data.gemini?.googleTag=nil
        check(membership(.gemini)==nil,"two missing account tags never count as a match")
        data.gemini=ordinaryQuota
        click(swap+32,top+31)
        check(showingGravity && page == .desk && !sync.querying && data.gemini==ordinaryQuota,
              "Antigravity refresh is isolated")
        self.gravity=nil;gravityError = .signIn
        shot("24-SignIn")
        check(overviewQuota(.gemini)==nil && membership(.gemini)==nil,"signed-out CLI never borrows Gemini quota or plan")
        click(swap,top+31)
        check(!showingGravity && overviewQuota(.gemini)==ordinaryQuota,"switch back preserves chat data")
        gravityError=nil
        data.codex?.plan="Pro"
        data.gemini?.plan="Pro"
        data.claude=nil;claudePlan="Free"
        shot("25-Pro")
        check(overviewQuota(.openAI)?.limits(.openAI).count==1 &&
              Agent.allCases.compactMap(membership)==["Pro","Pro","Free"],"all three live membership badge positions")
        show(.mini)
        shot("26-ProMini")
        show(.desk)
        data.codex?.plan="Plus"
        data.claude=q(76,46,1);claudePlan=nil;data.claude?.plan="Max"
        shot("27-Mixed")
        let imageBefore=canvas.layer?.contents as AnyObject?
        click(width-150,top/2)
        check(imageBefore != nil && imageBefore === (canvas.layer?.contents as AnyObject?),"RAM updates leave the main image intact")
        canvas.updateTokens()
        check(imageBefore === (canvas.layer?.contents as AnyObject?),"token totals leave the main image intact")
        check(detail,"memory drill-down")
        click(width-150,top/2)
        click(154,top/2)
        check(page == .tasks,"tasks nav")
        shot("03-任务")
        let scrollers=canvas.subviews.compactMap{$0 as? NSScrollView}
        check(scrollers.count==2 && scrollers[1].documentView!.frame.height>scrollers[1].frame.height,"two independent native scroll views")
        scrollers[1].contentView.scroll(to:CGPoint(x:0,y:34.5))
        canvas.updateLayer()
        check(abs(scrollers[1].contentView.bounds.minY-34.5)<1 && scrollers[0].contentView.bounds.minY==0,"sub-row scroll survives redraw")
        let clip=scrollers[1].contentView
        let document=clip.documentView!
        var consistent=true
        for offset in [0.0,12.5,58.5,311.0,339.0,140.5,0.0] {
            clip.scroll(to:CGPoint(x:0,y:offset))
            let tiles=document.layer?.sublayers?.filter{$0.contents != nil} ?? []
            let visible=document.convertToLayer(clip.bounds).intersection(document.layer!.bounds)
            let frames=tiles.map(\.frame).sorted{$0.minY<$1.minY}
            var edge=visible.minY
            for frame in frames where frame.minY<=edge && frame.width==visible.width {edge=max(edge,frame.maxY)}
            consistent = consistent && tiles.count<=8 && edge>=visible.maxY
        }
        check(consistent,"rapid scrolling keeps the visible rows covered with at most eight tiles")
        click(232,top/2)
        check(page == .tokens,"token nav")
        shot("04-用量")
        check(canvas.subviews.allSatisfy{!($0 is NSScrollView)},"drop both lists on tab change")
        check(canvas.chart?.series.values.count==7,"seven days plotted")
        let probe=canvas.subviews.compactMap{$0 as? ChartProbe}.first!
        let chartImage=canvas.layer?.contents as AnyObject?
        for i in [0,3,6] {
            let at=canvas.convert(canvas.chart!.point(i),to:nil)
            let e=NSEvent.mouseEvent(with:.mouseMoved,location:at,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,
                                     context:nil,eventNumber:1,clickCount:0,pressure:0)!
            probe.mouseMoved(with:e)
            probe.displayIfNeeded()
            let patch=probe.layer?.sublayers?.first{$0.contents != nil}
            check(patch != nil && patch!.frame.width<=167 && chartImage === (canvas.layer?.contents as AnyObject?),
                  "hover updates just the label and pointer")
        }
        probe.reset()
        probe.displayIfNeeded()
        check(probe.layer?.sublayers?.isEmpty != false,"hover releases its pixels on exit")
        for (i,s) in TokenSpan.allCases.enumerated() {
            click(width-362+CGFloat(i)*67.8,top+45)
            canvas.updateLayer()
            check(span==s && canvas.chart != nil,"chart \(s)")
        }
        click(width-155,top+199)
        check(filter == .gemini,"filter by agent")
        shot("05-历史")
        click(width-95,top/2)
        check(page == .preferences,"settings")
        shot("06-设置")
        click(canvas.w-70,top+38)
        check(Language.english,"language control")
        shot("07-English")
        click(canvas.w-57,top/2)
        check(page == .tokens,"return to previous tab")
        click(74,top/2)
        check(page == .desk,"overview nav")
        data.claude=nil
        book.hours[.claude]=nil
        shot("08-Overview")
        click(366,top+205)
        check(page == .tokens && filter == .gemini && span == .today,"today row opens agent chart")
        let measured=book.series(.today).count(.gemini)!
        let sumBefore=book.series(.today).count(nil)!
        let ordinary=Job(id:"gem-123",agent:.gemini,title:"",start:now)
        let gravity=Job(id:"ag:123",agent:.gemini,title:"",start:now)
        let backup=recent
        let live=data.jobs
        data.jobs=[]
        book.turns[gravity.id]=measured
        data.gemini=q(72,88,3)
        data.gemini?.date=now
        data.gemini?.plan="Pro"
        seed([ordinary,gravity].map{ResultEvent(job:$0,end:.done,at:now)})
        shot("18-Gemini")
        check(canvas.chart?.series.count(.gemini)==measured+30_960_000 &&
              canvas.chart?.series.count(nil)==sumBefore+30_960_000,"Gemini chat and Antigravity share one chart and total")
        check(tokens(for:ordinary)==30_960_000 && tokens(for:gravity)==measured,"Gemini task sources stay separate")
        show(.tasks)
        shot("19-Chat")
        show(.tokens)
        for x in [136,204,279] {click(CGFloat(x),top+28)}
        check(tokens(for:ordinary)==30_960_000 && membership(.gemini)=="Pro" && tokens(for:gravity)==measured,
              "Token header cannot change the confirmed tier")
        let geminiHours=book.hours.removeValue(forKey:.gemini)
        show(.desk)
        canvas.updateLayer()
        click(366,top+205)
        canvas.updateLayer()
        check(page == .tokens && span == .today && canvas.chart?.series.count(.gemini)==30_960_000,
              "overview opens a normal daily chart with only chat data")
        book.hours[.gemini]=geminiHours
        recent=backup
        data.jobs=live
        selectAgent(.claude)
        shot("09-NoData")
        data.claude=q(86,65,2)
        redraw()
        canvas.updateLayer()
        check(canvas.chart==nil && book.series(.today).count(.claude)==nil,"unknown plan and no observed chat create no Claude tokens")
        let priorBook=book,priorRecent=recent
        let priorPlan=claudePlan
        claudePlan="Pro"
        data.claude?.plan="Pro"
        let end=now.addingTimeInterval(3600)
        func point(_ used:Double,_ seconds:Double)->ClaudeReading {
            ClaudeReading(["t":now.timeIntervalSince1970+seconds,
                           "u":["seven_day":["utilization":used,"resets_at":end.timeIntervalSince1970]]])!
        }
        let codeJob=Job(id:"cc:sample",agent:.claude,title:"",start:now)
        let chatJob=Job(id:"reply-sample",agent:.claude,title:"",start:now)
        let chatEvent=ResultEvent(job:chatJob,end:.done,at:now.addingTimeInterval(2))
        let codeEvent=ResultEvent(job:codeJob,end:.done,at:now.addingTimeInterval(1))
        data.claudeReadings=[point(34,-120)]
        recordClaude()
        book.hours[.claude]=[Int(hour.timeIntervalSince1970):360_000]
        book.codeTimes=[now:360_000]
        book.turns[codeJob.id]=360_000
        recent=[chatEvent,codeEvent]
        recordClaude([chatEvent])
        data.claudeReadings.append(point(35,5))
        recordClaude()
        redraw()
        shot("31-Claude")
        check(tokens(for:chatJob)==7_820_000 && tokens(for:codeJob)==360_000,
              "Claude task rows show separate amounts from a mixed sample")
        check(canvas.chart?.series.count(.claude)==8_180_000 && canvas.chart?.series.values.reduce(0,+)==8_180_000,
              "Claude chart combines chat and measured Code tokens exactly once")
        show(.tasks)
        shot("32-ClaudeTasks")
        show(.desk)
        shot("33-ClaudeOverview")
        check(book.series(.today).count(.claude)==8_180_000,"Claude total agrees with the chart in overview")
        book=priorBook;recent=priorRecent;claudePlan=priorPlan
        claudeLedger=ClaudeLedger()
        data.claudeReadings=[]
        data.claude=nil
        click(75,top/2)
        click(94,top+27)
        check(page == .mini,"agent title opens the app route")
        chooseLanguage(false)
        display(.finished(recent[0]))
        shot("10-完成")
        dismissBanner()
        display(.low(.openAI,WindowLimit(left:5,reset:now.addingTimeInterval(4300),minutes:300)))
        shot("11-低额度")
        click(370,top+27)
        check(page == .mini,"low quota is informational only")
        data.jobs=[];exposed=nil;foreground=nil
        updateJobs()
        check(!showPanel && !window.isVisible,"idle hides the normal panel")
        // Keep real clients out of fixtures. A test click must only consume
        // the selected request, never run an application action.
        let fakeWindow=AXUIElementCreateApplication(getpid())
        func request(_ a:Agent)->PermissionRequest {
            PermissionRequest(agent:a,pid:getpid(),window:fakeWindow,control:fakeWindow,link:nil,title:"整理调研记录与访谈摘要")
        }
        let open=request(.openAI),google=request(.gemini),anthropic=request(.claude)
        let beforeCount=recent.count
        permissions[.openAI]=[open];syncAttention()
        check(notice?.attention == .permission(open) && page == .banner,"permission wakes hidden notch")
        shot("35-Permission")
        syncAttention()
        check(queued.isEmpty,"repeat signal is silent")
        dismissBanner()
        check(page == .mini && pendingRequest == .permission(open) && showPanel,"permission stays reachable on the mini notch")
        shot("36-Pending")
        click(canvas.w-56,top/2)
        check(page == .mini && pendingRequest==nil && recent.count==beforeCount,"mini indicator opens only the request")
        syncAttention()
        check(page == .mini,"acknowledged approval does not repeat")
        permissions.removeAll();syncAttention()
        foreground = .gemini;exposed = .gemini
        permissions[.gemini]=[google];syncAttention()
        check(notice==nil,"do not interrupt the active client")
        foreground=nil;exposed=nil
        show(.tasks);syncAttention()
        permissions[.claude]=[anthropic];syncAttention()
        check(page == .tasks && queued.count==2,"distinct clients wait for the panel to close")
        permissions[.claude]=nil;syncAttention()
        show(.mini)
        check(notice?.attention == .permission(google) && queued.isEmpty,"resolved requests leave the queue")
        chooseLanguage(true);shot("37-Permission-EN")
        click(230,top+40)
        check(pendingRequest==nil && page == .mini,"permission banner click opens only its source")
        chooseLanguage(false)
        permissions.removeAll();syncAttention()
        display(.low(.openAI,WindowLimit(left:5,reset:now,minutes:300)))
        permissions[.claude]=[anthropic];syncAttention()
        check(notice?.attention == .permission(anthropic) && queued.count==1,"permission takes priority over a quota alert")
        permissions.removeAll();syncAttention()
        check(page == .banner && notice?.attention==nil && queued.isEmpty,"dismiss stale request and resume previous notice")
        dismissBanner()
        var qJob=Job(id:"turn-X",agent:.openAI,title:"选择一个发布方案",start:now,isCodex:true,threadID:UUID(),questionID:"call")
        data.jobs=[qJob];updateJobs()
        check(notice?.attention == .question(qJob,"call"),"question shows separately from permissions")
        shot("38-Question")
        let sameQuestion=notice?.attention
        updateJobs()
        check(queued.isEmpty && sameQuestion==pendingRequest,"do not repeat an unanswered question")
        qJob.questionID=nil;data.jobs=[qJob];updateJobs()
        check(page == .mini && pendingRequest==nil,"an answer clears the banner immediately")
        qJob.questionID="call-next";data.jobs=[qJob];updateJobs()
        click(230,top+40)
        check(page == .mini && pendingRequest==nil,"click consumes only the current question")
        qJob.questionID="call-last";data.jobs=[qJob];updateJobs()
        check(notice?.attention == .question(qJob,"call-last"),"another question in the same turn still alerts")
        data.jobs=[];updateJobs()
        check(!showPanel && !window.isVisible,"no pending request restores the idle notch")
        let camera=NSRect(x:400,y:500,width:221,height:38)
        let idle=idleNotch ?? IdleNotch(camera:camera){[weak self] in self?.show(.desk)}
        idleNotch=idle
        func animations(_ layer:CALayer?)->Int {
            guard let layer else {return 0}
            return (layer.animationKeys()?.count ?? 0)+(layer.sublayers ?? []).reduce(0){$0+animations($1)}
        }
        check(idle.camera.contains(idle.frame) && idle.body==nil,"idle tracking stays behind camera with no graphics")
        let outsidePoint=NSPoint(x:idle.camera.midX,y:idle.camera.minY-92)
        idle.update(outsidePoint)
        check(!idle.hovering && idle.body==nil,"approaching from below does not wake the notch")
        idle.enter(Agent.allCases,animate:true)
        let icons=idle.body?.sublayers?.suffix(3) ?? []
        check(idle.hovering && icons.count==3 && icons.allSatisfy{$0.contents != nil && $0.animation(forKey:"position")?.duration==9.6},
              "three upright logos follow a 9.6 second orbit")
        check(idle.body?.sublayers?.first?.contents != nil,"packaged disk texture loaded")
        check(icons.allSatisfy { icon in
            guard let a=icon.animation(forKey:"position") as? CAKeyframeAnimation,let points=a.values as? [NSValue],
                  let size=icon.animation(forKey:"transform.scale") as? CAKeyframeAnimation,
                  let scales=size.values as? [Double],points.count==97,scales.count==points.count else {return false}
            return zip(points,scales).allSatisfy{ point,scale in
                let p=point.pointValue,r=icon.bounds.width*scale/2
                return p.y-r>=2 && p.y+r<=idle.expanded.height-idle.camera.height-2 &&
                       p.x-r>=17 && p.x+r<=idle.expanded.width-17
            }
        },"every satellite clears the physical camera and panel edges")
        shot("34-Orbit",idle.contentView)
        idle.update(NSPoint(x:idle.camera.midX,y:idle.camera.minY-44))
        check(idle.hovering,"pointer can move down from camera into the orbit")
        idle.update(outsidePoint)
        check(!idle.hovering && idle.body==nil && animations(idle.contentView?.layer)==0 &&
              icons.allSatisfy{animations($0)==0},"leaving releases all animated layers")
        for _ in 0..<20 {
            idle.enter([.gemini],animate:true)
            idle.leave()
        }
        check(idle.body==nil && idle.camera.contains(idle.frame),"rapid crossings leave only a camera-sized sensor")
        idle.enter([.openAI,.claude],animate:false)
        check(animations(idle.body)==0 && idle.body?.sublayers?.count==4,"reduced motion is static with just the available clients")
        if let event=NSEvent.mouseEvent(with:.leftMouseDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:idle.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {
            idle.sendEvent(event)
        }
        check(page == .desk && idleNotch==nil && idle.body==nil,"click opens dashboard and stops orbit")
        show(.mini)
        idleNotch?.enter(Agent.allCases,animate:true)
        let beforeJob=idleNotch
        let item=Job(id:"new",agent:.claude,title:"",start:now)
        secondary=[item];updateJobs()
        check(showPanel && focus == item.agent,"background job wakes notch")
        check(idleNotch==nil && beforeJob?.body==nil,"background task replaces hover without an animation leak")
        secondary=[];updateJobs()
        let beforeFocus=idleNotch
        beforeFocus?.enter(Agent.allCases,animate:true)
        exposed = .gemini;resetFocus()
        check(idleNotch==nil && beforeFocus?.body==nil && focus == .gemini,"visible client immediately takes priority over orbit")
        secondary=[item]
        foreground = .openAI;exposed = .openAI;resetFocus()
        check(focus == .openAI,"foreground client takes priority")
        let event=ResultEvent(job:item,end:.done,at:now)
        let n=recent.count
        handle([event,event])
        check(page == .banner && recent.count==n+1 && queued.isEmpty,"deduplicate completions")
        dismissBanner()
        handle([ResultEvent(job:recent[2].job,end:.stop,at:now)])
        check(page == .mini,"cancel is silent")
        if args.contains("--local") {
            let c=CodexReader()
            data.codex=c.update()
            let logs=ClientLogs()
            logs.update(&data,chatSince:Date().addingTimeInterval(-7*86400))
            // The verification app has its own defaults. Read only the installed meter.
            data.gemini=UserDefaults(suiteName:"local.clearlove.AgentIsland").flatMap{GeminiUsage.cached(from:$0)}
            claudePlan=VisibleStatus.currentClaudePlan()
            if args.contains("--live") {
                if case let .ok(value)=UsageSocket().fetch() {data.gemini=value}
                if case let .success(value)=AntigravityUsage.read(matching:data.gemini?.googleTag) {self.gravity=value}
            }
            print("Local tiers",membership(.openAI) ?? "-",membership(.gemini) ?? "-",membership(.claude) ?? "-")
            book=TokenIndex(cache:nil).read()
            chat=GeminiLedger()
            let measured=book.series(.all).count(.gemini) ?? 0
            seed(c.historySeed+logs.takeHistory())
            let extra=book.chat.hours.values.reduce(0,+)
            print("Gemini",measured,"local +",extra,"chat =",book.series(.all).count(.gemini) ?? 0,
                  "today",book.series(.today).count(.gemini) ?? 0,"chats",book.chat.turns.count)
            check(book.series(.all).count(.gemini) ?? 0 == measured+extra,"all recorded and converted usage added once")
            if let week=data.gemini?.second,let basis=GeminiBasis.confirmed(data.gemini?.plan) {
                check(extra==basis.tokens(100-week.left),"chat sum matches the weekly reading")
            }
            check(!book.incomplete && book.series(.all).count(nil) != nil,"archive helper in bundle")
            print("local task matches",c.historySeed.filter{book.turns[$0.job.id] != nil}.count,"of",c.historySeed.count)
            show(.desk)
            shot("12-本机概览")
            if let g=self.gravity {
                selectGravity(true)
                let localDay=book.series(.today)
                let amount=book.gravityToday(localDay)
                print("Local Antigravity",membership(.gemini) ?? "-", "today",amount ?? -1)
                check((amount ?? 0)<=(localDay.count(.gemini) ?? 0),"live Antigravity day is a subset of Gemini")
                if let tag=g.googleTag,tag==data.gemini?.googleTag {
                    check(membership(.gemini)==data.gemini?.plan,"live same-account Antigravity membership")
                }
                shot("28-本机独立额度")
                check(overviewQuota(.gemini)==g && g.valid,"live Antigravity group visible in overview")
                selectGravity(false)
            }
            show(.tokens)
            selectAgent(nil);selectSpan(.all)
            shot("13-本机历史")
            if book.gravitySteps>0 {
                let combined=book.series(.all).count(nil)
                selectAgent(.gemini)
                shot("17-Antigravity")
                check(canvas.chart?.series.count(nil)==combined,"short Gemini history leaves the sidebar total intact")
                let chart=canvas.chart?.series
                check(chart?.values.reduce(0,+)==chart?.count(.gemini) && (chart?.count(.gemini) ?? 0)>=book.gravityTokens,
                      "Gemini chart matches chat, Antigravity and CLI usage")
                selectSpan(.today)
                shot("20-普通聊天")
                check(canvas.chart?.series.count(.gemini)==book.series(.today).count(.gemini),"daily chart follows overview")
                show(.tasks)
                shot("22-本机任务")
                show(.tokens)
                selectAgent(nil)
                selectSpan(.all)
            }
            if args.contains("--live") {
                let local=book.series(.today).count(.openAI)
                accountDue = .distantPast
                selectSpan(.today)
                check(!readingAccount,"today does not query the account")
                selectAgent(.openAI)
                selectSpan(.all)
                check(pendingAccount,"multi-day tab requests the account")
                let deadline=Date().addingTimeInterval(15)
                while readingAccount && deadline.timeIntervalSinceNow>0 {
                    RunLoop.main.run(until:Date().addingTimeInterval(0.05))
                }
                guard let account=book.account,let lifetime=account.lifetime else {
                    print("FAIL Codex usage RPC");exit(2)
                }
                shot("14-Codex")
                check(canvas.chart?.series.count(.openAI)==lifetime,"displayed all-time count matches Codex profile")
                check(book.series(.today).count(.openAI)==local,"account query leaves today unchanged")
                print("Codex lifetime",lifetime,"days",account.days.count,"daily sum",account.days.values.reduce(0,+))
                selectAgent(nil)
                shot("15-全部")
                selectSpan(.week)
                shot("16-本周")
                check(!readingAccount && accountDue>Date(),"period changes reuse the profile")
            }
        }
        show(.mini)
        canvas.updateLayer()
        check(canvas.subviews.isEmpty && (canvas.layer?.sublayers ?? []).isEmpty,"no expanded views or content layers while compact")
        check(deskTimer==nil && outside==nil,"sampling stopped on collapse")
        // Exercise the real CA path offscreen without changing other apps or sending input.
        window.alphaValue=0
        window.ignoresMouseEvents=true
        let mini=window.frame.offsetBy(dx:-10000,dy:0)
        let desk=NSRect(x:mini.midX-width/2,y:mini.maxY-top-310,width:width,height:top+310)
        window.display(canvas,page:.mini,at:mini,testing:false)
        page = .desk
        window.display(canvas,page:.desk,at:desk,testing:false)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            check(window.contentView?.layer?.mask?.animation(forKey:"shape") != nil,"compositor expansion installed")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.48) {
            check(self.window.contentView?.layer?.mask==nil,"expansion finishes")
            self.page = .mini
            self.window.display(self.canvas,page:.mini,at:mini,testing:false)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.36) {
                check(!self.window.closing && self.window.frame.size==mini.size,"collapse restores compact hit area")
                self.window.orderOut(nil)
                exit(0)
            }
        }
    }
}
#endif
