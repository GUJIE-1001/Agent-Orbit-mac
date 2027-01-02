#if VERIFY
extension Controller {
    func verify(_ args:[String]) {
        let folder=URL(fileURLWithPath:args[1])
        func check(_ test:Bool,_ what:String) {
            print(test ? "PASS":"FAIL",what)
            fflush(stdout)
            if !test {exit(2)}
        }
        routingTests(check)
        sessionTests(check)
        planFeeTests(check)
        recapGitTests(check)
        orbitProfileTests(check)
        guardTests(check)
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
            if ["66-EdgeOverview","67-Window","74-Menu"].contains(name),!NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                let alpha=pixels.colorAt(x:12,y:h/2)?.alphaComponent ?? 1
                let expected=canvas.glassInk.alphaComponent
                check(abs(alpha-expected)<0.08 && canvas.glass.count==1,"uniform clear glass host with transparent content: "+name)
            }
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
        // This is a simulated desktop to make the view's transparency visible.
        // WindowServer refraction is only present in the running macOS app.
        func backdrop(_ name:String) {
            guard let layer=canvas.layer else {exit(3)}
            let pad:CGFloat=32
            let size=NSSize(width:canvas.w+pad*2,height:canvas.h+pad*2)
            let scale:CGFloat=canvas.w>700 ? 1.5:2
            guard let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
                let cg=NSGraphicsContext(bitmapImageRep:image)?.cgContext else {exit(3)}
            cg.scaleBy(x:scale,y:scale)
            let x=size.width,y=size.height
            gradient(cg,[rgb(0x0B1935),rgb(0x275895),rgb(0x5D5999),rgb(0x101838)],[0,0.46,0.7,1],.zero,.init(x:x,y:y))
            func light(_ px:CGFloat,_ py:CGFloat,_ radius:CGFloat,_ hex:Int) {
                guard let g=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                          colors:[rgb(hex,0.88).cgColor,rgb(hex,0).cgColor] as CFArray,locations:[0,1]) else {return}
                let c=CGPoint(x:x*px,y:y*py)
                cg.drawRadialGradient(g,startCenter:c,startRadius:0,endCenter:c,endRadius:radius,options:[])
            }
            light(0.06,0.92,min(x,y)*0.84,0x151930)
            light(0.93,0.13,min(x,y)*0.71,0x16888F)
            light(0.13,0.0,min(x,y)*0.68,0x8B6EB8)
            cg.translateBy(x:pad,y:pad)
            if layer.isGeometryFlipped {cg.translateBy(x:0,y:canvas.h);cg.scaleBy(x:1,y:-1)}
            layer.render(in:cg)
            try! image.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        }
        func click(_ x:CGFloat,_ y:CGFloat) {
            let at=canvas.convert(CGPoint(x:x,y:y),to:nil)
            for kind in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                if let e=NSEvent.mouseEvent(with:kind,location:at,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1) {if kind == .leftMouseDown {check(window.contentView?.hitTest(at) === canvas,"click routed to panel");canvas.mouseDown(with:e)} else {canvas.mouseUp(with:e)}}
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
        data.codex=q(97,64,3);data.gemini=q(100,98,4);data.antigravity=q(84,39,2);data.claude=q(76,46,1)
        data.codex?.plan="Plus";data.gemini?.plan="Ultra 20×";data.antigravity?.plan="Pro";data.claude?.plan="Max"
        let labels=["整理调研记录与访谈摘要","Review pull request 1320","检查移动端的布局和导航","Update typography scale","复查颜色与对比度","Build release archive"]
        var sample=TokenBook()
        for i in 0..<12 {
            let job=Job(id:"sample-\(i)",agent:Agent.allCases[i%Agent.allCases.count],title:labels[i%labels.count],start:now.addingTimeInterval(-Double(65+i*378)),isCodex:i%6==3)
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
        let baselineCount=usage(.today).count(nil),baselineAPI=pulseUsage()
        book.hours[.openAI,default:[:]][Int(hour.timeIntervalSince1970),default:0]+=1000000
        check(usage(.today).count(nil)==baselineCount.map{$0+1000000} && pulseUsage() != baselineAPI,
              "usage and price refresh on the next local reading")
        book=sample
        check(usage(.today).count(nil)==baselineCount && pulseUsage()==baselineAPI,"replacing the ledger clears both summaries")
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
        let allApps=Agent.allCases.map(ServiceCard.native)+ProviderID.allCases.map(ServiceCard.provider)
        let egg=IdleNotch(camera:NSRect(x:0,y:0,width:211,height:38),cards:allApps){}
        egg.alphaValue=0;egg.ignoresMouseEvents=true
        egg.enter(cards:allApps,animate:false)
        check(egg.displayedCards==allApps,"all running services orbit the black hole")
        shot("61-OrbitAll",egg.contentView)
        egg.setCards([.provider(.kimi),.provider(.kimi),.provider(.deepseek)])
        check(egg.displayedCards==[.provider(.kimi),.provider(.deepseek)],"orbit removes closed agents and duplicate applications")
        egg.setCards([])
        check(egg.displayedCards.isEmpty,"no placeholder clients in orbit")
        egg.disarm()
        show(.preferences)
        click(172,top+126)
        presentation.previewApps([.native(.openAI),.native(.antigravity),.native(.gemini),.native(.claude),.provider(.kimi)])
        layout()
        check(presentation.mode == .edge && page == .mini && canvas.w==64 && presentation.edgeCards.count==5,"one compact edge ring while active, open clients only")
        shot("62-Edge")
        // Verify desktop-open client keeps Edge Dock active even without a running job;
        // only when no desktop agent AND no running task exist does it retract to idle handle.
        let savedEdgeJobs=data.jobs,savedEdgeExposed=exposed
        data.jobs=[]
        layout()
        check(presentation.edgeActive && !presentation.edgeRetracted && canvas.w==64,"open desktop agent keeps Edge Dock active even without running jobs")
        presentation.previewApps([])
        exposed=nil
        layout()
        check(presentation.edgeRetracted && canvas.w==22 && canvas.h==104,"idle edge dock retracts to a sculpted sweeping meniscus handle")
        shot("99-EdgeRetracted")
        presentation.hover(true)
        canvas.updateLayer()
        check(presentation.edgePeek && canvas.w==120 && canvas.h==156 && canvas.edgePeekLayer != nil,"hovering idle handle reveals sculpted Black Hole orbit peek")
        shot("100-EdgePeek")
        backdrop("100-SampleEdgePeek")
        presentation.hover(false)
        canvas.updateLayer()
        check(presentation.edgeRetracted && canvas.w==22 && canvas.edgePeekLayer==nil,"leaving peek retracts cleanly and releases orbit layers")
        data.jobs=savedEdgeJobs;exposed=savedEdgeExposed
        presentation.previewApps([.native(.openAI),.native(.antigravity),.native(.gemini),.native(.claude),.provider(.kimi)])
        layout()
        let prior=data.codex
        data.codex=q(0,90,2)
        check(presentation.fiveHour(.native(.openAI))?.left==0 && presentation.fiveHour(.provider(.kimi))==nil,"no-limit data and exhausted quota differ")
        shot("63-Exhausted")
        data.codex=prior
        output.preview(.openAI,output:0,total:960_000)
        layout()
        check(canvas.w==72 && canvas.h==162,"active mini ring expands vertically to stack long tok/min cleanly")
        shot("103-EdgeLiveRingBurn")
        output.stop()
        layout()
        presentation.hover(true)
        check(canvas.w==80 && canvas.edgeArrow.isEmpty && !presentation.expanded,"hover enlarges the active ring without opening the list")
        shot("64-Hover")
        canvas.click(CGPoint(x:55,y:56))
        check(presentation.expanded && canvas.w==72 && page == .mini,"ring press expands open agent list with memory & settings")
        shot("65-EdgeList")
        check(presentation.dock.rail.contains(canvas.edgeArrow) && presentation.dock.rail.contains(presentation.dock.settings),"arrow and settings sit cleanly inside the expanded rail")
        output.preview(.openAI,output:0,total:960_000)
        shot("92-LiveRail")
        output.stop()
        let firstCell=presentation.dock.cell(0)
        let anchor=canvas.convert(CGPoint(x:firstCell.midX,y:firstCell.midY),to:nil)
        let priorPoint=window.convertPoint(toScreen:anchor)
        presentation.selectEdge(.native(.openAI))
        let detailCell=presentation.dock.cell(0)
        let currentPoint=window.convertPoint(toScreen:canvas.convert(CGPoint(x:detailCell.midX,y:detailCell.midY),to:nil))
        check(presentation.selection == .native(.openAI) && canvas.w==394 && abs(priorPoint.x-currentPoint.x)<2 && abs(priorPoint.y-currentPoint.y)<2,"detail opens beside the stationary rail")
        canvas.updateLayer()
        check(canvas.edgeDetailLayer != nil && !canvas.edgeDetailRect.isEmpty && !canvas.edgeBridgeRect.isEmpty,"detail renders on its own layer with hover corridor")
        let detailImage=(canvas.edgeDetailLayer?.contents as AnyObject?)
        let railImage=(canvas.layer?.contents).map{$0 as! CGImage}
        check(railImage?.width==Int(80*(canvas.layer?.contentsScale ?? 1)),"expanded rail skips the transparent backing behind detail")
        output.preview(.openAI,output:780)
        canvas.updateRate()
        window.displayIfNeeded()
        check((canvas.edgeDetailLayer?.contents as AnyObject?) === detailImage && detailImage != nil,
              "changing speed preserves the selected detail image")
        output.stop()
        canvas.updateRate()
        // Verify hover dismiss & auto-collapse behavior
        presentation.pointerMovedInEdge(CGPoint(x:canvas.edgeBridgeRect.midX,y:canvas.edgeBridgeRect.midY),in:canvas)
        RunLoop.main.run(until:Date().addingTimeInterval(0.22))
        check(presentation.selection == .native(.openAI),"moving across bridge into detail keeps detail open")
        presentation.pointerMovedInEdge(CGPoint(x:canvas.edgeDetailRect.midX,y:canvas.edgeDetailRect.midY),in:canvas)
        RunLoop.main.run(until:Date().addingTimeInterval(0.22))
        check(presentation.selection == .native(.openAI),"hovering inside detail card keeps detail open")
        presentation.pointerMovedInEdge(CGPoint(x:presentation.dock.rail.midX,y:presentation.dock.rail.minY+10),in:canvas)
        RunLoop.main.run(until:Date().addingTimeInterval(0.24))
        check(presentation.selection==nil && canvas.w==72 && presentation.expanded,"moving off service logos onto rail header dismisses detail card")
        presentation.selectEdge(.native(.antigravity))
        canvas.updateLayer()
        check(presentation.selection == .native(.antigravity) && EdgeSummary(self,card:.native(.antigravity)).limits.first?.left==84,"Edge Dock displays independent Antigravity icon and quota")
        shot("101-EdgeAntigravity")
        presentation.pointerExitedEdge(railOnly:false)
        RunLoop.main.run(until:Date().addingTimeInterval(0.36))
        check(!presentation.expanded && presentation.selection==nil && canvas.w==64,"leaving expanded edge dock auto-collapses without clicking outside")
        presentation.toggleList()
        presentation.selectEdge(.native(.openAI))
        let summary=EdgeSummary(self,card:.native(.openAI))
        check(summary.limits.count==2 && summary.active==1 && summary.sessions.count==3 && summary.today==usage(.today).count(.openAI),"edge service uses dashboard totals, quotas and recent tasks")
        check(EdgeSummary(self,card:nil).active==runningCount && summary.sessions.contains(where:{$0.rate != nil}),"edge average rate and running count")
        for (t,n) in sample.hours[.openAI] ?? [:] {
            book.caches[.openAI,default:[:]][t]=CacheSample(hit:76,miss:24)
            book.splits[.openAI,default:[:]][t]=NativeSplit(input:100,output:n-100)
        }
        check(EdgeSummary(self,card:.native(.openAI)).cache=="76.0%","monthly cache uses measured input")
        shot("68-EdgeDetail")
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.dateFormat="yyyy-MM-dd"
        func profile(_ date:Date)->AccountTokens? {
            AccountTokens(["dailyUsageBuckets":[["startDate":formatter.string(from:date),"tokens":12345]]])
        }
        book.account=profile(now)
        let profiled=EdgeSummary(self,card:.native(.openAI))
        check(profiled.today==summary.today && profiled.month==12345 && profiled.cache?.contains("部分")==true,"profile replaces covered days and labels partial cache")
        book.account=profile(cal.dateInterval(of:.month,for:now)!.start.addingTimeInterval(-3600))
        check(EdgeSummary(self,card:.native(.openAI)).month==summary.month,"last month's profile cannot hide local usage this month")
        book=sample
        Language.english=true
        presentation.selectEdge(.native(.claude))
        data.codex?.plan="Pro"
        check(presentation.fiveHour(.native(.openAI))==nil && presentation.weekly(.native(.openAI))?.left==64,"weekly-only plan has a separately labeled fallback in the list")
        shot("69-EdgeEN")
        data.codex=prior
        Language.english=false
        presentation.selectEdge(.provider(.kimi))
        shot("70-EdgeUnknown")
        presentation.previewApps(allApps)
        presentation.selectEdge(.native(.openAI))
        check(presentation.dock.size.height <= (presentation.screen?.visibleFrame.height ?? 800)-12,"12 agents fit within visible screen")
        shot("71-EdgeAll")
        for height:CGFloat in [570,720,850,1024] {
            for n in 1...13 {
                let left=EdgeLayout(count:n,available:height,fraction:0.5,left:true,detail:true)
                let right=EdgeLayout(count:n,available:height,fraction:0.5,left:false,detail:true)
                if left.cell(n-1).maxY>left.rail.maxY || left.size.height>height || left.step<25 ||
                   left.arrow.intersects(left.detail(at:0,height:382)) || left.cell(0).midX+right.cell(0).midX != left.size.width {
                    check(false,"edge geometry \(height) / \(n)")
                }
            }
        }
        check(true,"both screen edges fit 1–13 services on short and tall displays")
        presentation.previewApps([.native(.claude)])
        layout()
        check(presentation.selection == .native(.openAI),"active task survives a client closing")
        let liveJobs=data.jobs
        data.jobs=[]
        layout()
        check(presentation.selection==nil && canvas.w==72,"closing the selected client closes its detail")
        window.displayIfNeeded()
        let single=presentation.dock.cell(0)
        let oldCenter=window.frame.maxY-single.midY
        presentation.selectEdge(.native(.claude))
        check(presentation.selection == .native(.claude) && abs(window.frame.maxY-presentation.dock.cell(0).midY-oldCenter)<2,"one-client dock stays in place")
        data.jobs=liveJobs
        presentation.previewApps([.native(.openAI),.native(.gemini),.native(.claude),.provider(.kimi)])
        presentation.selectEdge(.native(.openAI))
        check(WindowLimit(["used_percent":99.8,"resets_at":now.timeIntervalSince1970+600],minutes:300)?.left==1,"a fractional allowance is not exhausted")
        canvas.updateLayer()
        check(canvas.edgeCells.count==4 && canvas.w==394,"restoring four clients updates the tap targets")
        canvas.click(CGPoint(x:canvas.edgeArrow.midX,y:canvas.edgeArrow.midY))
        check(page == .desk && presentation.expanded && companion != nil && !window.frame.intersects(companion!.0.frame),"edge overview keeps the rail open with a gap")
        check(canvas.h>canvas.w && canvas.glass.count == (NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0:1),"edge inspector has its own vertical glass surface")
        output.preview(.openAI,output:780)
        check(liveText()=="78 tok/s","fresh ten-second output rate excludes input")
        shot("66-EdgeOverview")
        backdrop("81-SampleEdge")
        click(canvas.w-70,canvas.h-34)
        check(page == .tokens && filter == .openAI,"edge usage navigation retains the inspected service")
        selectAgent(nil)
        show(.tasks)
        shot("72-EdgeTasks")
        check(canvas.columnFrame(1).minY>canvas.columnFrame(0).maxY,"compact task sections are stacked")
        show(.tokens)
        shot("73-EdgeTokens")
        output.stop()
        check(liveText()==nil,"output does not fall back to old task averages")
        show(.preferences)
        check(presentation.mode == .edge && page == .preferences && companion != nil && !window.frame.intersects(companion!.0.frame),
              "edge settings opens beside the pinned edge dock without hiding it")
        canvas.click(CGPoint(x:264,y:top+126))
        check(presentation.mode == .menu && page == .mini && !showPanel,"menu bar mode withdraws the floating panel")
        check(OrbitGlyph.menuCollapseImage().isTemplate,"menu collapse upward arrow icon is a native template glyph")
        // Verify Bug 4 fix: Menu Bar icon switches dynamically with active/working/foreground agent and falls back to Orbit when idle.
        let savedMenuJobs=data.jobs,savedMenuExposed=exposed
        data.jobs=[];exposed=nil;presentation.deactivated()
        check(presentation.activeMenuService==nil && presentation.menuIcon(for:nil).isTemplate,"idle menu bar uses Orbit template glyph")
        presentation.activated(.native(.antigravity))
        check(presentation.activeMenuService == .native(.antigravity) && !presentation.menuIcon(for:.native(.antigravity)).isTemplate,"foreground Antigravity switches menu bar icon to Antigravity")
        presentation.activated(.native(.openAI))
        check(presentation.activeMenuService == .native(.openAI) && presentation.menuIcon(for:.native(.openAI)).isTemplate,"foreground ChatGPT switches menu bar icon to OpenAI template")
        presentation.activated(.provider(.kimi))
        check(presentation.activeMenuService == .provider(.kimi),"foreground provider switches menu bar icon to provider")
        presentation.deactivated()
        data.jobs=[Job(id:"ag:menu-live",agent:.antigravity,title:"",start:now)]
        check(presentation.activeMenuService == .native(.antigravity),"background Antigravity job drives menu bar icon when another app is frontmost")
        data.jobs=savedMenuJobs;exposed=savedMenuExposed;presentation.activated(.native(.openAI))
        show(.desk)
        check(presentation.menuCompact && canvas.w==364 && canvas.h==176 && cutout==0 && memory != nil,"menu popover opens in stage-1 compact glass card with memory")
        output.preview(.openAI,output:780)
        shot("107-MenuCompact")
        backdrop("107-SampleMenuCompact")
        presentation.setMenuPull(46)
        check(presentation.menuCompact && canvas.h==222,"live trackpad pull stretches stage-1 menu card smoothly")
        click(canvas.w/2,canvas.h-14)
        check(!presentation.menuCompact && canvas.w==364 && canvas.h>canvas.w && cutout==0 && canvas.listOffset==0,"menu popover expands to stage-2 full service list anchored at newest service")
        shot("74-Menu")
        check(presentation.metric(.provider(.deepseek)).0=="—","unavailable quotas never borrow cumulative usage")
        backdrop("82-SampleMenu")
        presentation.setMenuExpanded(false)
        check(presentation.menuCompact && canvas.h==176,"menu popover collapses back to compact stage")
        presentation.setMenuExpanded(true)
        check(!presentation.menuCompact && canvas.h>canvas.w,"menu popover re-expands to full stage")
        click(canvas.w/2,canvas.h-34)
        check(page == .tasks && canvas.columnFrame(0).minY>canvas.columnFrame(1).maxY,"menu tasks puts running/newest tasks at bottom")
        click(canvas.w-70,canvas.h-34)
        check(page == .tokens,"menu bottom navigation opens usage")
        shot("75-MenuTokens")
        show(.preferences)
        shot("93-MenuSetup")
        canvas.click(CGPoint(x:328,y:top+328))
        check(presentation.indicators == [.burn],"custom menu indicator selects burn")
        presentation.setIndicator(.quota)
        presentation.setIndicator(.speed)
        check(presentation.indicators == [.burn,.quota,.speed],"menu remembers user order")
        shot("93-MenuSetup")
        presentation.setIndicator(.quota)
        check(presentation.indicators == [.burn,.speed],"toggling a menu metric removes only the chosen value")
        presentation.setIndicator(.auto)
        // Test Floating Orb display mode (5th mode): idle black hole sphere -> desktop-open active -> hover detail -> dashboard
        canvas.click(CGPoint(x:448,y:top+126))
        check(presentation.mode == .orb && page == .mini && showPanel,"floating orb mode displays floating orb host")
        let savedOrbJobs=data.jobs,savedOrbExposed=exposed
        data.jobs=[]
        exposed=nil
        presentation.deactivated()
        output.stop()
        presentation.previewApps([])
        layout()
        canvas.updateLayer()
        check(!presentation.orbActive && !presentation.orbRingVisible && canvas.w==74 && canvas.h==74 && canvas.orbCoreLayer != nil,"idle minimized orb retracts to compact 58pt black hole sphere")
        shot("110-OrbIdle")
        backdrop("110-SampleOrbIdle")
        // Verify desktop-open Agent (e.g. chatting in Antigravity between turns, 0 jobs running) keeps Orb expanded & highlights Antigravity!
        presentation.previewApps([.native(.antigravity),.native(.openAI),.native(.gemini),.native(.claude)],activeFront:.native(.antigravity))
        exposed = .antigravity
        refreshMemory()
        layout()
        canvas.updateLayer()
        check(presentation.orbActive && presentation.orbRingVisible && presentation.orbActiveCard == .native(.antigravity) && canvas.w==186 && canvas.orbNodes.count==4,
              "visible desktop Antigravity activates Floating Orb and highlights Antigravity even without streaming jobs")
        shot("115-OrbDesktopActive")
        backdrop("115-SampleOrbDesktopActive")
        // Verify dynamic open C-arc capsule scales cleanly from 1 agent (short pill) to 4 agents (wide open C-arc)
        data.jobs=[Job(id:"ag:short-orb",agent:.antigravity,title:"",start:now)]
        presentation.previewApps([.native(.antigravity)])
        output.preview(.antigravity,output:780)
        layout()
        canvas.updateLayer()
        let shortAngles=canvas.orbArcAngles(totalItems:2)
        let wideAngles=canvas.orbArcAngles(totalItems:5)
        check(presentation.orbRingVisible && canvas.w==186 && canvas.h==174 && canvas.orbNodes.count==1 &&
              abs(shortAngles.first!-shortAngles.last!) < abs(wideAngles.first!-wideAngles.last!),
              "floating orb open C-arc scales smoothly from short 2-node pill to wider multi-agent arc")
        shot("114-OrbShortArc")
        backdrop("114-SampleOrbShortArc")
        data.jobs=savedOrbJobs;exposed=savedOrbExposed
        presentation.previewApps([.native(.openAI),.native(.antigravity),.native(.gemini),.native(.claude)])
        output.preview(.openAI,output:780)
        layout()
        canvas.updateLayer()
        check(presentation.orbRingVisible && canvas.w==186 && canvas.h==174 && canvas.orbNodes.count==4,"working orb activates open C-arc, core energy ring, and right vertical telemetry capsule")
        shot("111-OrbRing")
        backdrop("111-SampleOrbRing")
        // Light theme Floating Orb preview
        chooseTheme(.light)
        layout()
        canvas.updateLayer()
        shot("123-ThemeLightOrb")
        chooseTheme(.warm)
        layout()
        canvas.updateLayer()
        shot("128-ThemeWarmOrb")
        chooseTheme(.glass)
        layout()
        canvas.updateLayer()
        presentation.selectOrb(.native(.antigravity))
        canvas.updateLayer()
        check(presentation.orbSelection == .native(.antigravity) && canvas.w==482 && canvas.orbDetailLayer != nil,"hovering outer orb agent node shows liquid glass mini detail card")
        shot("112-OrbDetail")
        backdrop("112-SampleOrbDetail")
        let orbImage=canvas.orbDetailLayer?.contents as AnyObject?
        output.preview(.antigravity,output:140)
        window.displayIfNeeded()
        check((canvas.orbDetailLayer?.contents as AnyObject?) === orbImage && orbImage != nil && liveText(.native(.antigravity)) != nil,
              "floating detail updates live statistics without repainting the full card")
        output.preview(.openAI,output:780)
        show(.desk)
        check(page == .desk && canvas.w==392 && companion != nil && !window.frame.intersects(companion!.0.frame),
              "clicking orb core opens unified dashboard while keeping the Floating Orb visible beside it")
        shot("113-OrbDashboard")
        backdrop("113-SampleOrbDashboard")
        output.stop()
        show(.preferences)
        canvas.click(CGPoint(x:356,y:top+126))
        check(presentation.mode == .window && presentation.main != nil && canvas.window===presentation.main,"window hosts the shared dashboard")
        presentation.main?.alphaValue=0
        presentation.main?.orderFrontRegardless()
        check(canvas.w>800 && canvas.h>490,"desktop navigation and detail workspace")
        let twin=data.codex
        data.codex?.plan="Pro"
        shot("94-Weekly",canvas)
        backdrop("Sample-Weekly")
        data.codex=twin
        shot("67-Window",canvas)
        backdrop("83-SampleWindow")
        if let pill=canvas.memoryHit {
            let at=CGPoint(x:pill.midX,y:pill.midY),old=detail
            for _ in 0..<12 {canvas.updateRate()}
            canvas.click(at)
            check(detail != old,"repeated status updates keep one working memory button")
            canvas.click(at)
            output.preview(.openAI,output:780)
            canvas.updateRate()
            canvas.click(at)
            check(detail==old && canvas.memoryHit==nil,"a live rate cannot trigger the old memory button")
            output.stop()
            canvas.updateRate()
            check(canvas.memoryHit==pill,"memory button returns after live output ends")
        } else {check(false,"missing memory button")}

        // Verify Liquid Glass Window legibility over a pure-white bright desktop background
        do {
            let layer=canvas.layer!
            let pad:CGFloat=24,size=NSSize(width:canvas.w+pad*2,height:canvas.h+pad*2),scale:CGFloat=1.5
            let img=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            let cg=NSGraphicsContext(bitmapImageRep:img)!.cgContext
            cg.scaleBy(x:scale,y:scale)
            cg.setFillColor(NSColor.white.cgColor);cg.fill(CGRect(origin:.zero,size:size))
            cg.translateBy(x:pad,y:pad)
            if layer.isGeometryFlipped {cg.translateBy(x:0,y:canvas.h);cg.scaleBy(x:1,y:-1)}
            layer.render(in:cg)
            try! img.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("124-ThemeGlassWindowBrightBg.png"))
        }
        // Test all 4 Global Themes (Light, Dark, Warm, Glass) on Window Overview
        for (theme,file) in [(OrbitTheme.light,"120-ThemeLightWindow"),(.dark,"119-ThemeDarkWindow"),(.warm,"118-ThemeWarmWindow")] {
            chooseTheme(theme)
            check(OrbitTheme.current == theme && canvas.glass.count == 0,"solid theme \(theme.rawValue) disables behind-window blur")
            shot(file,canvas)
        }
        chooseTheme(.glass)
        check(OrbitTheme.current == .glass,"restored default Liquid Glass theme")
        canvas.click(CGPoint(x:80,y:232))
        shot("84-Ranking",canvas)
        check(canvas.rankingOpen,"window sidebar opens online rankings")
        backdrop("85-SampleRanking")
        let board=canvas.rankings
        check(board.query.epoch,"default overall index is ECI")
        board.select(.overall,.all,preference:true)
        check(!board.query.epoch && board.query.config=="text_style_control","chat preferences remain separate from ECI")
        board.select(.coding,.all)
        shot("97-Coding",canvas)
        backdrop("98-Coding")
        check(board.query.agent && board.query.category=="code","coding defaults to agent tasks")
        board.select(.coding,.all,preference:true)
        check(!board.query.agent && board.query.category=="coding","coding answer preferences remain available")
        canvas.click(CGPoint(x:76,y:193))
        check(page == .tokens,"window sidebar opens tokens")
        shot("76-WindowTokens",canvas)
        output.preview(.openAI,output:0,total:960_000)
        check(liveText()=="960k tok/min","complete minute label for high volume usage")
        check(Controller.speedNumber(999_999)=="1.0M","rounded rates move to the next unit")
        shot("95-WindowBurn",canvas)
        output.preview(.openAI,output:780)
        for style in [UsageStyle.bars,.heat,.skyline] {
            selectSpan(style == .heat || style == .skyline ? .year:.week)
            let b=canvas.workBody
            canvas.click(CGPoint(x:b.maxX-256+32+64*CGFloat(style.rawValue),y:b.minY+68))
            check(canvas.chartStyle==style,"usage chart selection "+style.label)
            shot("8"+String(5+style.rawValue)+"-Chart",canvas)
            backdrop("Sample-"+String(style.rawValue))
            if style == .skyline {
                guard let plot=canvas.chart,let sky=plot.skyline else {fatalError("missing 3D skyline")}
                check(sky.weekly && (365...366).contains(plot.series.dates.count),"annual 3D isometric skyline covers full daily calendar")
                backdrop("116-SampleSkylineYear")
                let idx=plot.series.values.indices.last(where:{plot.series.values[$0]>0}) ?? 0
                let pt=canvas.convert(plot.point(idx),to:nil)
                if let hover=NSEvent.mouseEvent(with:.mouseMoved,location:pt,modifierFlags:[],timestamp:0,windowNumber:presentation.main!.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0),
                   let probe=canvas.subviews.compactMap({$0 as? ChartProbe}).first {
                    probe.mouseMoved(with:hover);probe.displayIfNeeded()
                    check(probe.layer?.sublayers?.first?.contents != nil,"hovering 3D skyline tower resolves date and token tooltip")
                    probe.reset()
                }
                chooseTheme(.warm)
                shot("121-ThemeWarmTokensSkyline",canvas)
                chooseTheme(.dark)
                shot("125-ThemeDarkTokensSkyline",canvas)
                chooseTheme(.light)
                shot("126-ThemeLightTokensSkyline",canvas)
                chooseTheme(.glass)
            }
            if style == .heat {
                guard let plot=canvas.chart,let grid=plot.grid else {fatalError("missing grid")}
                check(plot.series.unit == .day && (365...366).contains(plot.series.dates.count),"annual heatmap has one cell per local date")
                check(plot.series.dates.indices.allSatisfy{plot.index(plot.point($0))==$0},"all annual cells resolve their own date")
                let index=plot.series.values.indices.last(where:{plot.series.values[$0]>0}) ?? 0
                let point=canvas.convert(plot.point(index),to:nil)
                if let hover=NSEvent.mouseEvent(with:.mouseMoved,location:point,modifierFlags:[],timestamp:0,windowNumber:presentation.main!.windowNumber,context:nil,eventNumber:1,clickCount:0,pressure:0),
                   let probe=canvas.subviews.compactMap({$0 as? ChartProbe}).first {
                    probe.mouseMoved(with:hover)
                    probe.displayIfNeeded()
                    let tip=probe.layer?.sublayers?.first{$0.contents != nil}
                    check(canvas.focusedHeatColumn == grid.column(for:index),"hovering annual heatmap focuses the hovered week column")
                    check(tip != nil && grid.step<16 && probe.bounds.intersects(tip!.frame),"daily reading appears on small-cell hover")
                    canvas.updateLayer();probe.displayIfNeeded()
                    backdrop("96-YearHover")
                    check(tip?.superlayer === probe.layer && tip?.contents != nil,"date and token readout survives live redraw under a still pointer")
                    let preview=try! Data(contentsOf:folder.appendingPathComponent("96-YearHover.png"))
                    let idle=try! Data(contentsOf:folder.appendingPathComponent("Sample-2.png"))
                    check(preview != idle,"hover changes the rendered heatmap")
                    probe.reset();probe.displayIfNeeded()
                    check(canvas.focusedHeatColumn == nil,"leaving heatmap clears column focus dimming")
                    probe.mouseDown(with:hover);probe.displayIfNeeded()
                    check(probe.layer?.sublayers?.first?.contents != nil,"pointer press resolves the same daily cell")
                    probe.reset()
                } else {fatalError("missing chart hover target")}
            }
        }
        canvas.chartStyle = .line
        selectSpan(.week)
        shot("117-WindowTokensLinePeak",canvas)
        backdrop("117-SampleLinePeak")
        show(.preferences)
        shot("122-WindowSettingsGlass",canvas)
        chooseTheme(.light)
        shot("122-ThemeLightSettings",canvas)
        chooseTheme(.warm)
        shot("127-ThemeWarmSettings",canvas)
        chooseTheme(.glass)
        show(.desk)
        canvas.click(CGPoint(x:72,y:153))
        check(page == .tasks,"window sidebar opens tasks")
        shot("77-WindowTasks",canvas)
        verifyPulse(folder,check,shot)
        verifyWorkspace(folder,check,shot)
        if let item=taskItems(true).first {
            let total:Int
            switch item {
            case .native(let job,_):total=tokens(for:job) ?? 0
            case .provider(let task):total=task.tokens ?? 0
            }
            let input=total*9/10,hit=input*4/5
            canvas.showTaskDetail(item,preview:TaskBreakdown(input:input,output:total-input,hit:hit,miss:input-hit,calls:6,children:2))
            shot("90-TaskDetail",canvas)
            check(canvas.taskDetail != nil,"task breakdown overlays the current view")
            canvas.taskDetail?.removeFromSuperview()
        }
        chooseLanguage(true)
        show(.desk)
        shot("78-EnglishWindow",canvas)
        chooseLanguage(false)
        show(.tasks)
        output.stop()
        push(.over(1))
        check(page == .tasks && alertPanel != nil && notice != nil,"independent notifications do not replace window content")
        dismissBanner()
        check(page == .tasks && notice==nil,"alert dismissal preserves window page")
        _=presentation.windowShouldClose(presentation.main!)
        check(canvas.window==nil && presentation.main?.isVisible==false && preferredDisplay == .window,"standard close releases contents and keeps the app")
        for prior in [DisplayMode.menu,.edge,.notch] {
            switchDisplay(prior)
            if prior == .menu {show(.desk)}
            if prior == .edge {presentation.toggleList()}
            canvas.updateLayer()
            let point:CGPoint
            switch prior {
            case .edge:let button=presentation.dock.button;point=CGPoint(x:button.midX,y:button.midY)
            case .menu:point=CGPoint(x:33,y:26)
            default:point=CGPoint(x:36,y:top/2)
            }
            canvas.click(point)
            check(presentation.mode == .window && preferredDisplay==prior && page == .desk,"black hole opens temporary workspace from "+prior.rawValue)
            show(.tasks)
            _=presentation.windowShouldClose(presentation.main!)
            check(presentation.mode==prior && page == .mini && presentation.main==nil,"closing workspace restores "+prior.rawValue)
        }
        for entry in [DisplayMode.menu,.notch,.orb,.edge] {
            switchDisplay(entry)
            show(.desk)
            if entry == .menu {presentation.setMenuExpanded(true)}
            canvas.updateLayer()
            let point=entry == .notch ? CGPoint(x:55+min(224,canvas.wing-95)+17,y:top/2):CGPoint(x:canvas.w-37,y:canvas.h-34)
            canvas.click(point)
            check(page == .pulse && pulse?.full==true && preferredDisplay==entry,"direct galaxy fullscreen from "+entry.rawValue)
            pulse?.shrink()
            check(pulse==nil && page == .mini && presentation.mode==entry,"galaxy exits to "+entry.rawValue)
        }
        openWorkspace()
        show(.preferences)
        canvas.click(CGPoint(x:394,y:top+126))
        _=presentation.windowShouldClose(presentation.main!)
        check(presentation.mode == .window && preferredDisplay == .window && page == .mini,"explicit window selection overrides a temporary visit")
        show(.preferences)
        canvas.click(CGPoint(x:74,y:top+126))
        check(presentation.mode == .notch && presentation.main==nil && canvas.window===window,"back to notch without a second controller")
        canvas.updateLayer()
        check(taskConsumptionRate(240,from:now,to:now.addingTimeInterval(2),measured:true)=="120 tok/s" &&
              taskConsumptionRate(240,from:nil,to:now,measured:true)==nil &&
              taskConsumptionRate(240,from:now,to:now,measured:false)==nil,"task consumption uses measured counts and a matching interval")
        let base=usage(.today).count(nil)!
        canvas.beginTip()
        check(!canvas.tipVisible,"hover delay skips accidental crossings")
        RunLoop.main.run(until:Date().addingTimeInterval(0.39))
        check(canvas.tipVisible && canvas.addTitle=="管理服务" && page == .desk,"hover describes top plus without opening")
        shot("48-管理服务提示")
        click(canvas.addBox.midX,top/2)
        check(!canvas.tipVisible && page == .providers && providers.selected == .deepseek,"services available from unconfigured home")
        shot("40-连接服务")
        let testUsage=[ProviderEvent(id:ProviderEvent.deepID("a"),date:now,total:8000,input:7000,output:1000,hit:6000,miss:1000),
                       ProviderEvent(id:ProviderEvent.deepID("b"),date:now,total:2400,input:1000,output:1400,hit:0,miss:1000)]
        let model=ProviderReading(plan:"Pro",windows:[ProviderWindow(minutes:300,usedPercent:24,reset:now.addingTimeInterval(3500)),ProviderWindow(minutes:10080,usedPercent:36,reset:now.addingTimeInterval(300000))])
        let grokFixture=ProviderReading(plan:"Super",windows:[model.windows[1]])
        let kimiFixture=ProviderReading(plan:"Plus",windows:[model.windows[0],ProviderWindow(minutes:43200,usedPercent:36,reset:now.addingTimeInterval(780000))])
        providers.preview([.grok:grokFixture,.deepseek:ProviderReading(plan:"API",balance:95.87,currency:"CNY",events:testUsage,granted:5.0,toppedUp:90.87,available:true),.kimi:kimiFixture,.glm:model])
        check(usage(.today).count(nil)==base+10400,"aggregate includes new providers once")
        shot("41-DeepSeek")
        Language.english=true
        shot("63-DeepSeek-EN")
        Language.english=false
        providers.updateCode([testUsage[0]])
        check(usage(.today).count(nil)==base+10400,"relay and Claude Code overlap counted once")
        let code=ProviderEvent(id:ProviderEvent.deepID("extra"),date:now,total:500,input:450,output:50,hit:0,miss:450)
        providers.updateCode([testUsage[0],code])
        check(usage(.today).count(nil)==base+10900,"distinct DeepSeek calls via Claude Code counted")
        providers.updateCode([])
        let statement=ProviderEvent(id:"statement:d:demo",date:now,total:1264400,input:1200000,output:64400,hit:963600,miss:236400)
        providers.previewStatement([statement])
        check(usage(.today).count(nil)==base+statement.total,"statement takes precedence over recorded usage")
        shot("46-平台账单")
        let past=ProviderEvent(id:"session",date:now.addingTimeInterval(-48*86400),total:123456,input:123000,output:456,hit:120000,miss:3000)
        let fresh=ProviderHub()
        fresh.discover([.deepseek,.kimi,.doubao])
        check(fresh.modes == [.deepseek:.local,.kimi:.local],"first launch enables only installed local readers")
        fresh.previewLocal(.deepseek,[past])
        fresh.discover([.deepseek])
        check(fresh.enabled == [.deepseek] && fresh.totals[.deepseek]?.tokens==past.total,"rediscovery keeps history and drops uninstalled clients")
        fresh.set(.deepseek,nil)
        fresh.discover([.deepseek])
        check(fresh.enabled.isEmpty && fresh.totals.isEmpty,"discovery respects an explicitly disabled service")
        fresh.set(.deepseek,.plan)
        fresh.previewLocal(.deepseek,[past])
        fresh.discover([])
        check(fresh.modes[.deepseek] == .plan && fresh.totals[.deepseek]?.tokens==past.total,"explicit API selection survives rediscovery with history")
        providers.previewLocal(.deepseek,[past])
        check(providers.totals[.deepseek]?.tokens==statement.total+past.total,"statement covers only its own day")
        providers.previewStatement([])
        check(providers.totals[.deepseek]?.tokens==10400+past.total,"local and API tokens share one row")
        providers.set(.deepseek,.local)
        check(providers.totals[.deepseek]?.tokens==10400+past.total,"local mode preserves API and Harness history")
        providers.set(.deepseek,.plan)
        check(providers.totals[.deepseek]?.tokens==10400+past.total,"API mode preserves Harness history")
        providers.previewLocal(.kimi,[past])
        let desktop=ProviderTurn(provider:.kimi,id:"kimi-work:fixture",start:nil,at:now,state:.done,tokens:100)
        providers.recordWork([desktop,desktop])
        providers.set(.kimi,.web)
        check(providers.totals[.kimi]?.tokens==past.total+100,"Kimi Work and Code merge once even with web quotas")
        let mirrored=ProviderEvent(id:"kimi-work-1",date:now,total:100,input:80,output:20,hit:60,miss:20,model:"kimi-work")
        providers.preview([.kimi:ProviderReading(events:[past,mirrored])])
        providers.recordWork([desktop,desktop])
        check(providers.totals[.kimi]?.tokens==past.total+100 && providers.totals[.kimi]!.cache.hit>=60,"Kimi Work wire replaces duplicated desktop report and retains cache data")
        let mcp=ProviderWindow(minutes:43200,usedPercent:100,unit:"MCP")
        let separate=ProviderReading(windows:[mcp,model.windows[0]])
        check(separate.validWindows.count==2 && separate.quotaWindows==[model.windows[0]] && mcp.label=="MCP","MCP never replaces model allowance")
        providers.preview([.deepseek:ProviderReading()])
        providers.previewLocal(.deepseek,[past])
        switchDisplay(.edge)
        canvas.deskChoice = .provider(.deepseek)
        show(.desk)
        selectSpan(.today)
        click(95,210)
        check(page == .tokens && providers.chartFilter == .deepseek && span == .all,"edge quota area opens full provider history")
        switchDisplay(.notch)
        canvas.deskChoice=nil
        selectProvider(.deepseek,period:.today)
        check(span == .all && usage(.all,filtered:true).providers[.deepseek]?.tokens==past.total && usage(.today).providers[.deepseek]==nil,"empty date range leads to all time without changing today")
        show(.tokens)
        shot("61-历史用量")
        selectSpan(.week)
        shot("62-查看全部")
        selectAgent(nil)
        providers.preview([.grok:grokFixture,.deepseek:ProviderReading(plan:"API",balance:95.87,currency:"CNY",events:testUsage,granted:5.0,toppedUp:90.87,available:true),.kimi:kimiFixture,.glm:model])
        providerSettings(.deepseek)
        click(104,top+55)
        check(nativeConnection == .openAI,"built-in ChatGPT / Codex connection")
        shot("91-Connections")
        click(104,top+81)
        check(nativeConnection == .gemini,"built-in Gemini connection")
        click(104,top+107)
        check(nativeConnection == .antigravity,"built-in Antigravity connection")
        click(104,top+160)
        check(nativeConnection==nil && providers.selected == .grok,"change provider")
        shot("42-Grok")
        let counter=ProviderReading(plan:"Web",windows:[ProviderWindow(minutes:0,usedPercent:20,reset:now.addingTimeInterval(73000),used:12,total:60,unit:"requests")])
        let original=providers.readings
        providers.preview([.doubao:counter])
        providers.selected = .doubao
        shot("47-网页次数")
        providers.preview(original)
        providers.selected = .grok
        services.used(.provider(.grok),at:now)
        services.used(.provider(.deepseek),at:now.addingTimeInterval(-15))
        services.used(.provider(.kimi),at:now.addingTimeInterval(-50))
        services.used(.native(.openAI),at:now.addingTimeInterval(-180))
        services.activated(.provider(.glm))
        let orderJobs=data.jobs
        let liveCards:[ServiceCard]=[.native(.openAI),.native(.gemini),.native(.claude)]
        presentation.previewApps(liveCards+[.provider(.deepseek),.provider(.kimi)])
        updateServices()
        presentation.previewApps(liveCards)
        updateServices()
        check(Set(services.visible)==Set(liveCards),"running apps stay above exited clients with newer history")
        presentation.previewApps([])
        data.jobs=[]
        click(80,top/2)
        check(page == .desk && Array(services.visible)==[.provider(.grok),.provider(.deepseek),.provider(.kimi)],"three latest uses, no idle app ahead of activity")
        shot("43-服务概览")
        let deck=canvas.strip,inside=CGPoint(x:570,y:top+110)
        check(deck.press(inside),"card region can drag")
        let left=CGPoint(x:320,y:inside.y)
        deck.drag(left)
        check(deck.offset>240 && services.start==0,"drag follows finger before release")
        deck.release(left)
        check(services.start==1 && page == .desk,"drag settles by card and suppresses click")
        shot("49-混合概览")
        deck.scroll(at:inside,dx:0,dy:-1,precise:false,now:1)
        check(services.start==2,"mouse wheel advances a card")
        deck.scroll(at:inside,dx:290,dy:8,precise:true,phase:.began,now:2)
        deck.scroll(at:inside,dx:0,dy:0,precise:true,phase:.ended,now:2.1)
        deck.scroll(at:inside,dx:342,dy:0,precise:true,momentum:true,now:2.11)
        check(services.start==1,"trackpad settles once, momentum cannot skip another card")
        deck.scroll(at:inside,dx:-120,dy:0,precise:true,phase:.cancelled,now:3)
        check(services.start==1,"cancelled scroll springs back")
        chooseLanguage(true)
        shot("50-EnglishHome")
        click(canvas.w-182,top/2)
        shot("59-EnglishMemory")
        click(canvas.w-182,top/2)
        canvas.showTip()
        check(canvas.addTitle=="Manage services","English hover label")
        shot("51-EnglishTip")
        click(120,top+92)
        check(page == .providers && providers.selected == .deepseek,"hit coordinates follow the strip after a slide")
        shot("52-EnglishServices")
        chooseLanguage(false)
        show(.desk)
        check(services.start==0,"reopening returns to recent services")
        click(375,top+205)
        check(page == .tokens && providers.chartFilter == .deepseek && usage(.today,filtered:true).cache.rate==75,"weighted cache chart")
        shot("44-缓存命中")
        check(canvas.chart?.series.values.reduce(0,+)==10400,"provider filter uses own chart")
        deck.scroll(at:CGPoint(x:canvas.w-62,y:top+185),dx:0,dy:-1,precise:false,now:4)
        check(services.chartStart==1,"scrollable chart service list")
        chooseLanguage(true)
        shot("53-EnglishUsage")
        chooseLanguage(false)
        let savedJobs=orderJobs
        data.jobs=[]
        providers.pin(.deepseek)
        foreground=nil
        show(.mini)
        check(providerFocus == .deepseek && showPanel,"pinned provider compact")
        shot("45-余额")
        configureProviderTasks()
        func turn(_ id:ProviderID,_ key:String,_ state:ProviderTurn.State,_ tokens:Int?=nil,_ request:String?=nil) {
            let event=ProviderTurn(provider:id,id:key,start:now.addingTimeInterval(-118),at:now,state:state,tokens:tokens,requestID:request)
            providerTurn(event,source:id == .deepseek ? .hook:.log)
        }
        turn(.kimi,"task",.running)
        turn(.kimi,"task",.permission,nil,"one")
        check(notice?.task?.state == .permission && pendingTurn != nil,"provider permission is urgent")
        shot("60-权限")
        dismissBanner()
        check(providerFocus == .kimi && showPanel,"permission remains available after timeout")
        shot("61-权限常驻")
        turn(.kimi,"task",.permission,nil,"one")
        check(page == .mini && queued.isEmpty,"identical request does not alert again")
        turn(.kimi,"task",.running)
        check(pendingTurn==nil,"resuming removes old request")
        turn(.kimi,"task",.question,nil,"two")
        check(notice?.task?.state == .question,"question after permission is a new alert")
        shot("62-提问")
        chooseLanguage(true)
        shot("63-EnglishQuestion")
        chooseLanguage(false)
        turn(.kimi,"task",.done)
        turn(.kimi,"task",.done,12789)
        check(journal.recent.count==1 && notice?.task?.tokens==12789 && pendingTurn==nil && queued.isEmpty,"late usage enriches only one row")
        check(page == .banner,"confirmed Kimi Code completion wakes notch")
        shot("54-Kimi完成")
        chooseLanguage(true)
        shot("55-EnglishDone")
        dismissBanner()
        chooseLanguage(false)
        turn(.grok,"one",.failed,4135)
        check(notice?.task?.state == .failed,"abnormal turn wakes the notch")
        shot("64-异常")
        dismissBanner()
        turn(.glm,"abort",.permission,nil,"cancel-permission")
        turn(.glm,"abort",.cancelled)
        check(page == .mini && journal.recent.count==3,"cancellation is silent but logged")
        turn(.deepseek,"multi",.done,10400)
        dismissBanner()
        show(.tasks)
        turn(.kimi,"second",.question,nil,"choice")
        turn(.glm,"new",.running)
        check(runningCount==2 && recentCount==recent.count+4 && queued.count==1,"provider and native task journal merged")
        shot("65-任务日志")
        chooseLanguage(true)
        shot("66-EnglishTasks")
        chooseLanguage(false)
        turn(.kimi,"second",.running)
        check(queued.isEmpty,"resolved question dropped while dashboard was open")
        turn(.glm,"new",.permission,nil,"id")
        show(.mini)
        check(notice?.task?.state == .permission,"queued permissions restored when collapsed")
        providers.preview([:])
        configureProviderTasks()
        check(journal.recent.isEmpty && journal.active.isEmpty && page == .mini,"disabling source removes tasks and stale alerts")
        foreground = .openAI
        providers.preview([:])
        services.inventory=ServiceInventory(native:[.openAI])
        show(.desk)
        check(services.cards==[.native(.openAI)] && usage(.today).count(nil)==sample.series(.today).count(.openAI),"one installed agent excludes all unavailable clients and stale totals")
        shot("56-单服务")
        services.inventory=ServiceInventory(native:[.openAI],providers:[.qwen])
        updateServices()
        check(services.cards==[.native(.openAI),.provider(.qwen)],"detected client available without requesting a key")
        shot("57-双服务")
        providers.set(.qwen,nil)
        check(services.cards==[.native(.openAI)],"hiding an installed service is respected")
        providers.set(.grok,.plan)
        check(services.cards==[.native(.openAI)],"selecting an unavailable source cannot add a phantom agent")
        providers.preview([:])
        services.inventory=ServiceInventory()
        updateServices()
        check(services.cards.isEmpty && usage(.today).count(nil)==nil,"empty install has no stock service cards")
        shot("58-未连接")
        services.inventory=ServiceInventory(native:Set(Agent.allCases))
        data.jobs=savedJobs
        selectAgent(nil)
        selectSpan(.week)
        show(.desk)
        data.gemini?.plan="Ultra"
        redraw()
        shot("29-Ultra")
        check(membership(.gemini)=="Ultra","unresolved Ultra keeps its own badge")
        data.gemini?.plan="Ultra 20×"
        redraw()
        let width=canvas.w
        data.gemini?.googleTag="account-A"
        let ordinaryQuota=data.gemini
        book.gravityHours[Int(hour.timeIntervalSince1970)]=2_342_000
        book.hours[.antigravity]=[Int(hour.timeIntervalSince1970):2_342_000]
        data.antigravity=q(84,39,2)
        data.antigravity?.googleTag="account-A"
        data.antigravity?.date=now.addingTimeInterval(-3600)
        data.antigravity?.week=WindowLimit(left:39,reset:now.addingTimeInterval(620000),minutes:10080)
        redraw()
        check(page == .desk && overviewQuota(.antigravity)?.first?.left==84 &&
              overviewQuota(.antigravity)?.date != data.gemini?.date && overviewQuota(.antigravity)?.week != data.gemini?.week,
              "independent Antigravity card keeps its own balances, update and reset")
        check(membership(.antigravity)=="Ultra 20×" && overviewQuota(.antigravity)?.plan==nil,
              "same Google account shares the badge without replacing quota fields")
        let agToday=book.series(.today)
        check(book.gravityToday(agToday)==2_342_000 && agToday.count(.antigravity)==2_342_000 && agToday.count(.gemini) != 2_342_000,
              "separate Antigravity today stays isolated from Gemini")
        shot("23-Antigravity")
        data.antigravity?.googleTag="account-B"
        check(membership(.antigravity)==nil,"different Google account has no borrowed badge")
        shot("30-SeparateAccounts")
        data.antigravity?.plan="Plus"
        check(membership(.antigravity)=="Plus","independent subscription still visible for another account")
        data.antigravity?.plan=nil;data.antigravity?.googleTag=nil
        data.gemini?.googleTag=nil
        check(membership(.antigravity)==nil,"two missing account tags never count as a match")
        data.gemini=ordinaryQuota
        let savedAntigravity=data.antigravity
        // Verify Bug 1 fix: using Antigravity inside Gemini.app switches Notch, Menu Bar and Edge Dock to Antigravity.
        let savedDualJobs=data.jobs
        let savedConnectedAG=services.connectedAntigravity
        data.jobs=[]
        rawForeground = .gemini;rawExposed = .gemini
        presentation.previewApps([.native(.gemini)])
        applyGeminiMode(true)
        show(.mini)
        check(focus == .antigravity && presentation.activeMenuService == .native(.antigravity) &&
              presentation.edgeCards.first == .native(.antigravity) && presentation.edgeCards.contains(.native(.gemini)) &&
              overviewQuota(.antigravity)?.first?.left==84 && overviewQuota(.gemini)?.first?.left==100,
              "embedded Antigravity inside Gemini.app switches Notch, Menu Bar and Edge Dock to Antigravity")
        shot("102-NotchAntigravity")
        applyGeminiMode(false)
        check(focus == .gemini && presentation.activeMenuService == .native(.gemini) &&
              presentation.edgeCards.first == .native(.gemini),
              "exiting Antigravity inside Gemini.app switches Notch, Menu Bar and Edge Dock back to Gemini")
        applyGeminiMode(nil)
        services.connectedAntigravity=savedConnectedAG
        presentation.previewApps([])
        data.jobs=savedDualJobs
        rawForeground = .openAI;rawExposed = .openAI
        foreground = .openAI;exposed = .openAI
        services.activated(.native(.openAI))
        updateServices()
        show(.desk)
        data.antigravity=nil;gravityError = .signIn
        shot("24-SignIn")
        check(overviewQuota(.antigravity)==nil && membership(.antigravity)==nil && overviewQuota(.gemini)==ordinaryQuota,
              "signed-out Antigravity never borrows Gemini quota or plan")
        gravityError=nil
        data.antigravity=savedAntigravity
        data.codex?.plan="Pro"
        data.gemini?.plan="Pro"
        data.antigravity?.plan="Plus"
        data.claude=nil;claudePlan="Free"
        shot("25-Pro")
        check(overviewQuota(.openAI)?.limits(.openAI).count==1 &&
              Agent.allCases.compactMap(membership)==["Pro","Pro","Plus","Free"],"all four live membership badge positions")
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
        let gravity=Job(id:"ag:123",agent:.antigravity,title:"",start:now)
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
              canvas.chart?.series.count(nil)==sumBefore+30_960_000,"Gemini chat adds once without affecting Antigravity")
        check(tokens(for:ordinary)==30_960_000 && tokens(for:gravity)==measured,"Gemini and Antigravity task sources stay separate")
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
        check(page == .banner && pendingRequest == .question(qJob,"call-next"),"a stale click cannot acknowledge an unseen question")
        canvas.updateLayer()
        click(230,top+40)
        check(page == .mini && pendingRequest==nil,"click consumes only the current question")
        qJob.questionID="call-last";data.jobs=[qJob];updateJobs()
        check(notice?.attention == .question(qJob,"call-last"),"another question in the same turn still alerts")
        data.jobs=[];updateJobs()
        check(!showPanel && !window.isVisible,"no pending request restores the idle notch")

        // Phase 3: in-place desktop permission banner + interactive CLI hook permission & question banners
        let inPlaceReq=PermissionRequest(agent:.claude,pid:getpid(),window:fakeWindow,control:fakeWindow,link:nil,
                                         title:"允许运行终端命令",allowControl:fakeWindow,denyControl:fakeWindow)
        permissions[.claude]=[inPlaceReq];syncAttention()
        check(notice?.attention == .permission(inPlaceReq) && page == .banner && canvas.w==484,
              "in-place desktop permission expands banner cleanly with Allow/Deny buttons")
        shot("106-DesktopInPlacePermission")
        click(canvas.w-152,top+22)
        check(page == .mini && pendingRequest==nil,"clicking Allow on desktop permission banner resolves cleanly")
        permissions.removeAll();syncAttention()

        let hookPerm=InteractivePrompt(id:UUID().uuidString.lowercased(),source:"claude",kind:.permission,
                                       title:"执行 git status 检查仓库",options:[],createdAt:now)
        check(receiveInteractivePrompt(hookPerm) && page == .banner && notice?.interactive==hookPerm,
              "interactive CLI permission hook displays inline Allow/Deny banner")
        shot("104-InlinePermission")
        click(canvas.w-130,top+22)
        check(pendingInteractive==nil && page == .mini,"clicking Allow on CLI hook banner resolves prompt")

        let hookQ=InteractivePrompt(id:UUID().uuidString.lowercased(),source:"hermes",kind:.question,
                                    title:"部署到哪个环境？",options:["测试","生产"],createdAt:now)
        check(receiveInteractivePrompt(hookQ) && page == .banner && notice?.interactive==hookQ,
              "interactive CLI question hook displays inline quick-reply options")
        shot("105-InlineQuestion")
        click(canvas.w-160,top+22)
        check(pendingInteractive==nil && page == .mini,"clicking quick-reply pill resolves question immediately")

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
        let icons=idle.body?.sublayers?.suffix(Agent.allCases.count) ?? []
        check(idle.hovering && icons.count==Agent.allCases.count && icons.allSatisfy{$0.contents != nil && $0.animation(forKey:"position")?.duration==9.6},
              "all native logos follow a 9.6 second orbit")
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
                if case let .success(value)=AntigravityUsage.read(matching:data.gemini?.googleTag) {data.antigravity=value}
            }
            print("Local tiers",membership(.openAI) ?? "-",membership(.gemini) ?? "-",membership(.antigravity) ?? "-",membership(.claude) ?? "-")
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
            if let g=data.antigravity {
                let localDay=book.series(.today)
                let amount=book.gravityToday(localDay)
                print("Local Antigravity",membership(.antigravity) ?? "-", "today",amount ?? -1)
                if let tag=g.googleTag,tag==data.gemini?.googleTag {
                    check(membership(.antigravity)==data.gemini?.plan,"live same-account Antigravity membership")
                }
                shot("28-本机独立额度")
                check(overviewQuota(.antigravity)==g && g.valid,"live Antigravity visible in overview")
            }
            show(.tokens)
            selectAgent(nil);selectSpan(.all)
            shot("13-本机历史")
            if book.gravitySteps>0 {
                let combined=book.series(.all).count(nil)
                selectAgent(.antigravity)
                shot("17-Antigravity")
                check(canvas.chart?.series.count(nil)==combined,"short Antigravity history leaves the sidebar total intact")
                let chart=canvas.chart?.series
                check(chart?.values.reduce(0,+)==chart?.count(.antigravity) && (chart?.count(.antigravity) ?? 0)==book.gravityTokens,
                      "Antigravity chart matches local Antigravity usage")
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
        // Phase 3b: Notch Overview live rate + Memory side-by-side & official provider logos
        if presentation.mode != .notch {presentation.configure(.notch)}
        // Phase 3d: standalone Antigravity not hijacked by background Gemini.app + Window Space non-stealing
        presentation.previewApps([.native(.gemini),.native(.antigravity)])
        presentation.activated(.native(.antigravity))
        presentation.syncGeminiHost(active:.gemini,hasAntigravity:false,rawFront:.antigravity,standaloneAntigravity:true)
        check(presentation.front == .native(.antigravity) && presentation.activeMenuService == .native(.antigravity),
              "standalone Antigravity foreground is never hijacked back to Gemini when Gemini.app is also running")
        presentation.syncGeminiHost(active:.gemini,hasAntigravity:false,rawFront:.gemini,standaloneAntigravity:true)
        check(presentation.front == .native(.gemini),
              "Gemini.app foreground still resolves to Gemini Chat cleanly when co-running with standalone Antigravity")
        switchDisplay(.window)
        check(presentation.mode == .window && presentation.main != nil,"window mode configured")
        let priorFrame=presentation.main!.frame
        layout(activateWindow:false)
        check(presentation.main?.frame==priorFrame,"background Window layout preserves frame without forcing activation")
        switchDisplay(.notch)
        show(.desk)
        output.preview(.openAI,output:780)
        canvas.updateRate(rendered:true)
        shot("108-NotchLiveRateMemory")
        output.stop()
        providerSettings(.workbuddy)
        shot("109-ConnectionsOfficialLogos")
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
