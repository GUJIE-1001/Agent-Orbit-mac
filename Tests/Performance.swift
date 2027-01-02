#if VERIFY
// Run a deterministic workload in a separate process, without polling clients,
// touching user settings, or posting synthetic events to the window server.
extension Controller {
    func verify(_ args:[String]) {
        var timebase=mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        var cpu=0.0
        let start=ProcessInfo.processInfo.systemUptime
        func sample(_ stage:String) {
            var info=rusage_info_v4()
            let status=withUnsafeMutablePointer(to:&info) {
                $0.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {proc_pid_rusage(getpid(),RUSAGE_INFO_V4,$0)}
            }
            precondition(status==0)
            let now=Double(info.ri_user_time+info.ri_system_time)*Double(timebase.numer)/Double(timebase.denom)/1e6
            print(String(format:"%@  footprint %.2f MiB  high-water %.2f MiB  CPU +%.2f ms  RSS %.2f MiB  t %.2f s",stage,
                         Double(info.ri_phys_footprint)/1048576,Double(info.ri_lifetime_max_phys_footprint)/1048576,now-cpu,
                         Double(info.ri_resident_size)/1048576,ProcessInfo.processInfo.systemUptime-start))
            cpu=now
            fflush(stdout)
        }
        let now=Date(),cal=Calendar.current
        let hour=cal.dateInterval(of:.hour,for:now)!.start
        Language.english=false
        memory=MemorySample.read()
        let q=Quota(primary:WindowLimit(left:84,reset:now.addingTimeInterval(5200),minutes:300),
                    week:WindowLimit(left:76,reset:now.addingTimeInterval(150000),minutes:10080),date:now)
        data.codex=q;data.gemini=q;data.antigravity=q;data.claude=q
        for i in 0..<33 {
            let item=Job(id:"sample-\(i)",agent:Agent.allCases[i%Agent.allCases.count],title:"Performance check \(i)",start:now.addingTimeInterval(-Double(i+1)*60))
            if i==0 {data.jobs=[item]} else {recent.append(ResultEvent(job:item,end:.done,at:now))}
            book.turns[item.id]=1234567
        }
        for i in 0..<180 {
            let key=Int(cal.date(byAdding:.day,value:-i,to:hour)!.timeIntervalSince1970)
            book.hours[.openAI,default:[:]][key]=(i%7+1)*1234567
        }
        indexed=true
        compactVisible=true
        window.ignoresMouseEvents=true
        let center:CGFloat = -10000
        func display(_ next:Page) {
            self.page=next
            let size=next == .mini ? CGSize(width:401,height:38):CGSize(width:796,height:348)
            let rect=NSRect(x:center-size.width/2,y:500-size.height,width:size.width,height:size.height)
            self.window.display(self.canvas,page:next,at:rect,testing:false)
            self.redraw()
            self.window.displayIfNeeded()
            if !self.window.closing {self.canvas.displayIfNeeded()}
        }
        func later(_ t:Double,_ block:@escaping ()->Void) {
            DispatchQueue.main.asyncAfter(deadline:.now()+t,execute:block)
        }
        sample("launch")
        if args.contains("--workspace") {
            switchDisplay(.window)
            guard let main=presentation.main else {fatalError("missing window")}
            main.alphaValue=0
            main.ignoresMouseEvents=true
            main.orderFrontRegardless()
            func paint() {
                main.displayIfNeeded()
                self.canvas.displayIfNeeded()
            }
            paint()
            later(0.8){sample("overview")}
            let pages:[Page]=[.tasks,.tokens,.desk]
            for i in 0..<30 {
                later(1+Double(i)*0.18) {
                    self.show(pages[i%3])
                    paint()
                    if i<3 || i%6==5 {sample("switch "+String(i+1))}
                }
            }
            later(7.5){sample("settled")}
            later(8.0) {
                self.show(.mini)
                precondition(self.canvas.layer?.contents==nil)
            }
            later(9.5){sample("closed")}
            later(11.5) {
                sample("closed idle 2s")
                if !args.contains("--review") {exit(0)}
            }
            guard args.contains("--review") else {return}
            // Include fixture construction in CPU time. No real files, CLI
            // calls, competing polling, or clipboard writes in this workload.
            for round in 1...3 {
                later(12.0+Double(round-1)*3) {
                    autoreleasepool {
                        self.show(.tokens);main.alphaValue=0
                        let cards=Agent.allCases.map(ServiceCard.native)
                        let rows=(0..<5000).map { i -> UsageFact in
                            let at=now.addingTimeInterval(-15*Double(i))
                            return UsageFact(service:cards[i%cards.count],date:at,tokens:100,
                                path:"/sample/project-\(i%37)",cache:CacheSample(hit:40,miss:40),
                                interval:DateInterval(start:at.addingTimeInterval(-40),end:at),
                                model:"gpt-5.3-codex",input:80,output:20)
                        }
                        let view=self.canvas,review=view.review
                        view.openReview(.projects);review.facts=UsageFact.projects(rows);review.select(nil)
                        precondition(review.rows.count==37);paint()
                        view.openReview(.value);review.values=ModelPricing.values(rows);paint()
                        view.openReview(.recap)
                        let summary=RecapSummary(rows,period:.week)
                        review.summary=summary;review.highlights=RecapHighlights(UsageFact.projects(rows));paint()
                        precondition(RecapCard(summary:summary,theme:.glass,includeValue:false,art:.gpt,includeAPI:true).png(on:view) != nil)
                        precondition(RecapCard(summary:summary,theme:.glass,includeValue:false).png(on:view) != nil)
                        self.show(.tasks);view.setTimeline(1)
                        view.timeline.intervals=ParallelTime.history(rows,range:DateInterval(start:now.addingTimeInterval(-86400),end:now))
                        paint()
                        sample("review "+String(round))
                        self.show(.mini)
                        precondition(review.facts.isEmpty && review.values.isEmpty && review.summary==nil && review.highlights==nil &&
                                     !view.timeline.open && view.timeline.intervals.isEmpty && view.layer?.contents==nil)
                    }
                }
                later(14.0+Double(round-1)*3) {sample("review closed "+String(round))}
            }
            later(22.0) {sample("review idle 2s");exit(0)}
            return
        }
        if args.contains("--edge") {
            let cards=Agent.allCases.map(ServiceCard.native)+ProviderID.allCases.map(ServiceCard.provider)
            window.alphaValue=0
            switchDisplay(.edge)
            presentation.previewApps(cards)
            layout()
            window.orderFrontRegardless()
            func paint() {
                self.canvas.updateLayer()
                self.window.displayIfNeeded()
            }
            paint()
            if args.contains("--rates") {
                presentation.toggleList()
                presentation.selectEdge(.native(.openAI))
                paint()
                precondition(canvas.edgeDetailLayer != nil)
                sample("rates ready")
                for i in 1...120 {
                    autoreleasepool {
                        output.preview(.openAI,output:i*10)
                        window.displayIfNeeded()
                        canvas.displayIfNeeded()
                        CATransaction.flush()
                    }
                    if i%40==0 {sample("rate changes "+String(i))}
                }
                exit(0)
            }
            later(0.7) {sample("compact")}
            later(5.7) {
                sample("compact 5s")
                self.presentation.toggleList()
                self.presentation.selectEdge(cards[0])
                paint()
            }
            later(6.6) {sample("12 clients with detail")}
            later(11.6) {sample("detail 5s")}
            for i in 0..<24 {
                later(11.8+Double(i)*0.16) {
                    self.presentation.selectEdge(cards[(i+1)%cards.count])
                    paint()
                }
            }
            later(15.8) {
                sample("24 detail changes")
                self.presentation.toggleList()
                paint()
            }
            later(16.6) {
                precondition(self.canvas.edgeCells.isEmpty && self.canvas.bounds.size==NSSize(width:64,height:132))
                sample("back to compact")
            }
            later(21.6) {
                sample("compact again 5s")
                self.window.orderOut(nil)
                exit(0)
            }
            return
        }
        if args.contains("--stress") {
            let cards=Agent.allCases.map(ServiceCard.native)+ProviderID.allCases.prefix(6).map(ServiceCard.provider)
            window.alphaValue=0
            presentation.previewApps(cards)
            func paint() {
                autoreleasepool {
                    self.canvas.updateLayer()
                    self.window.displayIfNeeded()
                    self.presentation.main?.displayIfNeeded()
                }
            }
            func settle() {
                RunLoop.main.run(until:Date().addingTimeInterval(0.08))
            }
            sample("stress start")
            // 1) Floating Orb stress: 20 idle -> ring -> hover detail -> dashboard -> idle cycles
            switchDisplay(.orb)
            for i in 0..<20 {
                autoreleasepool {
                    self.presentation.hoverOrb(true)
                    self.presentation.selectOrb(cards[i%cards.count])
                    paint()
                    self.show(.desk);paint()
                    self.show(.mini)
                    self.presentation.selectOrb(nil)
                    self.presentation.hoverOrb(false)
                    paint()
                }
            }
            settle();sample("20 orb cycles")
            // 2) Menu Bar 2-stage stress: 20 compact -> expanded -> tasks -> tokens -> closed cycles
            switchDisplay(.menu)
            for _ in 0..<20 {
                autoreleasepool {
                    self.show(.desk);paint()
                    self.presentation.setMenuExpanded(true);paint()
                    self.show(.tasks);paint()
                    self.show(.tokens);paint()
                    self.show(.mini)
                }
            }
            precondition(self.canvas.layer?.contents==nil && self.canvas.glass.count==0)
            settle();sample("20 menu 2-stage cycles")
            // 3) Edge Dock stress: 20 active -> rail -> detail -> overview -> collapsed cycles
            switchDisplay(.edge)
            for i in 0..<20 {
                autoreleasepool {
                    self.presentation.toggleList();paint()
                    self.presentation.selectEdge(cards[i%cards.count]);paint()
                    self.show(.desk);paint()
                    self.show(.mini);paint()
                }
            }
            settle();sample("20 edge cycles")
            // 4) Window mode rapid switch & release
            switchDisplay(.window)
            presentation.main?.alphaValue=0
            presentation.main?.ignoresMouseEvents=true
            let pages:[Page]=[.desk,.tasks,.tokens]
            for i in 0..<15 {
                autoreleasepool {
                    self.show(pages[i%3]);paint()
                }
            }
            self.show(.mini)
            precondition(self.canvas.layer?.contents==nil && self.canvas.glass.count==0)
            settle();sample("15 window switches + release")
            self.window.orderOut(nil)
            exit(0)
        }
        if args.contains("--orbit") {
            let notch=IdleNotch(camera:NSRect(x:center,y:490,width:221,height:38)){}
            notch.ignoresMouseEvents=true
            notch.arm()
            later(0.7) {
                sample("idle")
                notch.enter(Agent.allCases,animate:true)
            }
            later(1.6) {sample("hover")}
            later(6.6) {
                sample("hover 5s")
                notch.leave()
                precondition(notch.body?.sublayers?.isEmpty ?? true)
            }
            later(7.5) {
                precondition(!notch.hovering && notch.body==nil && notch.camera.contains(notch.frame))
                sample("returned")
            }
            later(12.5) {sample("hidden 5s")}
            for i in 0..<12 {
                let t=12.7+Double(i)*0.46
                later(t) {notch.enter(Agent.allCases,animate:true)}
                later(t+0.12) {notch.leave()}
            }
            later(19) {
                precondition(notch.body==nil && notch.camera.contains(notch.frame))
                sample("after 12 crossings")
                notch.disarm()
                exit(0)
            }
            return
        }
        display(.mini)
        later(0.55) {sample("compact");display(.desk)}
        later(1.15) {sample("expanded")}
        for i in 0..<10 {later(1.30+Double(i)*0.12) {self.toggleMemory();self.window.displayIfNeeded()}}
        later(2.65) {sample("10 memory changes");display(.mini)}
        later(3.55) {sample("collapsed")}
        for i in 0..<3 {
            let t=4.0+Double(i)*2.1
            later(t) {display(.desk)}
            later(t+0.48) {sample("home");display(.tasks)}
            later(t+0.87) {
                precondition(self.canvas.subviews.filter{$0 is NSScrollView}.count==2)
                sample("tasks");display(.tokens)
            }
            later(t+1.23) {precondition(self.canvas.chart != nil);sample("chart");display(.mini)}
            later(t+1.95) {sample("cycle \(i+1)")}
        }
        later(14) {
            precondition(self.window.frame.size==CGSize(width:401,height:38))
            sample("settled")
            self.window.orderOut(nil)
            exit(0)
        }
    }
}
#endif
