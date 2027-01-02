#if VERIFY
// Concatenated with Controller by verify.sh. Only synthetic data is rendered.
extension Controller {
    func verifyWorkspace(_ folder:URL,_ check:(Bool,String)->Void,_ capture:(String,NSView?)->Void) {
        let now=Date(),calendar=Calendar.current
        let date=calendar.date(from:DateComponents(year:2026,month:12,day:31,hour:15))!
        let a=ServiceCard.native(.openAI),b=ServiceCard.native(.claude),c=ServiceCard.native(.gemini)
        func run(_ card:ServiceCard,_ lo:Double,_ hi:Double)->ParallelTime.Run {
            ParallelTime.Run(service:card,span:DateInterval(start:now.addingTimeInterval(lo),end:now.addingTimeInterval(hi)))
        }
        let overlap=ParallelTime(runs:[run(a,-120,-50),run(a,-70,-30),run(b,-80,-20),run(c,-70,-40)],
                                 range:DateInterval(start:now.addingTimeInterval(-90),end:now))
        check(overlap.overlap==50 && overlap.lanes.count==3 && overlap.lanes.allSatisfy{$0.spans.count==1},
              "parallel time clips, merges same-service runs and counts triple overlap once")
        let history=ParallelTime.history([run(a,-120,-50),run(a,-120,-60),run(a,-50,-30),run(b,-80,-20)].map{
            UsageFact(service:$0.service,date:$0.span.end,tokens:10,interval:$0.span)
        },range:overlap.range)
        let combined=ParallelTime(runs:history+[run(a,-40,-15)],range:overlap.range)
        check(history.count==2 && combined.overlap==60 && combined.lanes.first?.elapsed==75,
              "premerged history clips repeated intervals and still joins a live continuation once")
        var facts=[UsageFact]()
        for n in 0..<366 where n%17 != 12 {
            let at=calendar.date(byAdding:.day,value:-n,to:date)!
            let factor=(n*31%19)+1
            let model=["gpt-5.3-codex","claude-sonnet-4-6","gemini-2.5-flash-lite",
                       "gpt-5.3-codex","deepseek-v4-pro","gpt-5.3-codex","gemini-2.5-flash-lite"][n%7]
            let path=["/demo/Atlas","/demo/Orbit","/demo/Garden","/demo/Atlas",nil][n%5]
            facts.append(UsageFact(service:[a,b,c,.provider(.cursor),.provider(.deepseek),a,c][n%7],date:at,tokens:factor*12000,path:path,
                                   cache:CacheSample(hit:factor*8000,miss:factor*2000),
                                   interval:DateInterval(start:at.addingTimeInterval(-900),end:at),
                                   model:model,input:factor*10000,output:factor*2000))
        }
        let dirty=UsageFact(service:a,date:date,tokens:86_700,path:"/private/demo@invalid.test",model:"org-fake/private title")
        let privateSummary=RecapSummary([dirty],period:.month,now:date,fee:{_ in 5})
        check(privateSummary.topModel==nil && privateSummary.multiple != nil && privateSummary.fallbackTokens==dirty.tokens,"private model IDs are omitted and their tokens included at the service reference rate")
        let stripped=UsageFact(service:a,date:date,tokens:dirty.tokens)
        func png(_ summary:RecapSummary,_ theme:OrbitTheme,_ show:Bool=false)->Data? {
            RecapCard(summary:summary,theme:theme,includeValue:show).png(on:canvas)
        }
        let clean=RecapSummary([stripped],period:.month,now:date)
        check(png(privateSummary,.dark)==png(clean,.dark) && png(clean,.dark) != nil,
              "private paths, email, organization and untrusted model text produce identical PNG bytes after removal")
        let month=RecapSummary(facts,period:.month,now:date,fee:{_ in 10})
        check(month.days.count==30 && month.activeDays==28 && month.multiple != nil &&
              png(month,.warm) != png(month,.warm,true),"recap uses rolling boundaries and only includes the multiple by opt-in")
        let weekly=RecapSummary(facts,period:.week,now:date)
        let yearly=RecapSummary(facts,period:.year,now:date)
        check(weekly.days.count==7 && yearly.days.count==365 && yearly.peakTokens==228000 &&
              yearly.topModel != nil && yearly.logoNames.count==5 && yearly.dollars != nil && yearly.fallbackTokens==0 &&
              SubscriptionPeriod.month.range(now:date).start<RecapPeriod.month.range(now:date).start,
              "rolling periods, peak day and API value are independent of calendar billing")
        check(yearly.logoNames.allSatisfy{OrbitGlyph.bundledIcon(named:$0,darkInk:true) != nil},
              "all five recap logos have bundled artwork")
        func activity(_ card:ServiceCard,_ daysAgo:Int,_ tokens:Int,_ model:String?=nil)->UsageFact {
            UsageFact(service:card,date:calendar.date(byAdding:.day,value:-daysAgo,to:date)!,tokens:tokens,model:model)
        }
        let gravity=ServiceCard.native(.antigravity),cursor=ServiceCard.provider(.cursor)
        let mix=[activity(a,0,500,"gpt-5.3-codex"),activity(b,1,400),activity(c,6,300),activity(gravity,0,0),
                 activity(cursor,7,600),activity(.provider(.grok),29,100),activity(.provider(.deepseek),30,700),
                 activity(.provider(.hermes),365,800),activity(.provider(.qwen),-1,900)]
        let logos=RecapPeriod.allCases.map{RecapSummary(mix,period:$0,now:date).logoNames}
        check(logos==[["openai-white","claude","gemini"],["cursor","openai-white","claude","gemini","grok"],
                      ["deepseek","cursor","openai-white","claude","gemini"],["hermes","deepseek","cursor","openai-white","claude"]],
              "recap ranks up to five clients with positive local tokens inside each period, even with one recognized model")
        let hosted=[activity(cursor,0,3,"gpt-5.3-codex"),activity(cursor,1,4,"gpt-5.4"),
                    activity(cursor,2,6,"claude-sonnet-4-6"),activity(cursor,3,9,"private/not-a-model")]
        check(RecapSummary(hosted,period:.week,now:date).logoNames==["cursor","openai-white","claude"],
              "spare positions show distinct verified model families by total tokens")
        let google=RecapSummary([activity(c,0,120),activity(gravity,0,160)],period:.month,now:date,fee:{_ in 20})
        check(google.logoNames==["antigravity","gemini"] && google.multiple==google.dollars.map{$0/20},
              "Google clients remain distinct in recap with one shared fee")
        let annual=RecapHighlights(UsageFact.projects(facts.filter{$0.date>=RecapPeriod.year.range(now:date).start}))
        check(annual.paths.count==3 && annual.favorite=="Atlas" && annual.favoriteTokens != nil,
              "project count and top folder omit unassigned records")
        let missing=RecapSummary([],period:.all,now:date)
        check(missing.tokens==nil && missing.cache.rate==nil && missing.multiple==nil && missing.logoNames.isEmpty,
              "recap does not turn missing totals into zero or invent logos")
        let originalAgent=filter,originalProvider=providers.chartFilter,originalSpan=span
        span = .all
        filter=nil;providers.chartFilter=nil
        let hookA=InteractivePrompt(id:UUID().uuidString,source:"claude",kind:.permission,
            title:"Run local checks",options:[],createdAt:now)
        let hookB=InteractivePrompt(id:UUID().uuidString,source:"codex",kind:.question,
            title:"Select environment",options:["Staging","Demo"],createdAt:now)
        let hookC=InteractivePrompt(id:UUID().uuidString,source:"gemini",kind:.permission,
            title:"Read local changes",options:[],createdAt:now)
        let held=interactivePrompts
        let gallery="v38",galleryFolder=folder.appendingPathComponent(gallery)
        try! fm.createDirectory(at:galleryFolder,withIntermediateDirectories:true)
        let today=ReviewLedger(book:book,providers:providers.history,available:services.native,deepAPI:providers.modes[.deepseek] != nil,
                               range:ReviewLedger.period(.today)).apiValues()
        check(!today.isEmpty && today.allSatisfy{todayAPIValue($0.key)==ModelPricing.compact($0.value.dollars)} &&
              todayAPIValue()==ModelPricing.compact(today.values.compactMap(\.dollars).reduce(0,+)),
              "service and combined daily API labels read the same hourly history")
        let board=NSPasteboard.withUniqueName()
        let card=RecapCard(summary:month,theme:.glass,includeValue:false)
        let file=galleryFolder.appendingPathComponent("export.png")
        check(card.copy(on:canvas,to:board) && card.save(on:canvas,to:file) &&
              board.data(forType:.png)==(try? Data(contentsOf:file)) && board.data(forType:.png) != nil,
              "isolated pasteboard and saved file contain identical recap PNG")
        let poster=RecapCard(summary:month,theme:.glass,includeValue:true,art:.gpt,includeAPI:true,projectCount:3)
        check(poster.copy(on:canvas,to:board) && poster.save(on:canvas,to:file) &&
              board.data(forType:.png)==(try? Data(contentsOf:file)), "portrait clipboard matches a saved poster")
        let safePoster=RecapCard(summary:clean,theme:.glass,includeValue:false,art:.cube,includeAPI:true)
        let dirtyPoster=RecapCard(summary:privateSummary,theme:.glass,includeValue:false,art:.cube,includeAPI:true)
        check(safePoster.png(on:canvas)==dirtyPoster.png(on:canvas) && safePoster.gitLine.isEmpty,
              "unknown model, project, contact and nickname do not enter the poster renderer")
        let sampleGit=RecapGit(commits:284,repos:3,created:2)
        let oldTier=data.claude?.personalTier
        data.claude?.personalTier = .claudeMax
        board.releaseGlobally()
        for english in [false,true] {
            chooseLanguage(english)
            for art in RecapArt.allCases where art != .chart {
                autoreleasepool {
                    let card=RecapCard(summary:yearly,theme:.glass,includeValue:false,art:art,includeAPI:true,
                                       projectCount:annual.paths.count,git:sampleGit)
                    let data=card.png(on:canvas)
                    let bitmap=data.flatMap{NSBitmapImageRep(data:$0)}
                    check(art.image != nil && bitmap?.pixelsWide==1080 && bitmap?.pixelsHigh==1920 && !card.gitLine.isEmpty,
                          "retina portrait · "+art.name)
                    try! data?.write(to:galleryFolder.appendingPathComponent("poster-"+art.rawValue+(english ? "-en":"-zh")+".png"))
                }
            }
            for theme in OrbitTheme.allCases {
                let key=gallery+"/"+theme.rawValue+(english ? "-en":"-zh")
                func shot(_ id:String) {capture(key+"-"+id,canvas)}
                chooseTheme(theme)
                orbitProfile.preview {capture(key+"-onboarding",$0)}
                show(.desk);shot("overview")
                show(.tokens)
                canvas.openReview(.projects)
                canvas.review.facts=facts;canvas.review.select(nil)
                shot("projects")
                let count=canvas.review.rows.first?.tokens
                canvas.click(CGPoint(x:365,y:222))
                check(canvas.review.selection != nil && canvas.review.rows.reduce(0){$0+$1.tokens}==count,
                      "project selection drills into matching services "+key)
                canvas.choose(nil)
                check(canvas.review.selection==nil && canvas.review.rows.first?.tokens==count &&
                      canvas.review.rows.allSatisfy{$0.service==nil},"same filter exits project drill-down "+key)
                canvas.openReview(.value)
                let subscriptions=facts+[dirty,activity(gravity,0,925_000,"gemini-2.5-flash-lite")]
                let monthStart=SubscriptionPeriod.month.range(now:date).start
                canvas.review.values=ModelPricing.values(subscriptions.filter{$0.date>=monthStart})
                shot("value")
                let area=canvas.workBody
                for (idx,billing) in SubscriptionPeriod.allCases.enumerated() {
                    canvas.updateLayer()
                    canvas.click(CGPoint(x:area.maxX-336+CGFloat(idx)*84,y:area.minY+16))
                    check(canvas.review.billingPeriod==billing && canvas.review.range==billing.range(),
                          "subscription period uses calendar bounds "+key+" "+billing.title)
                    if billing == .year {
                        let yearStart=billing.range(now:date).start
                        canvas.review.values=ModelPricing.values(subscriptions.filter{$0.date>=yearStart},countMonths:true)
                        shot("value-year")
                    }
                }
                canvas.updateLayer()
                let expectedTokens=canvas.review.values.mapValues(\.tokens)
                canvas.review.values=[:]
                canvas.click(CGPoint(x:area.maxX-16,y:area.minY+16))
                check(canvas.review.billingPeriod == .all && canvas.review.range==SubscriptionPeriod.all.range() &&
                      !expectedTokens.isEmpty && canvas.review.values.mapValues(\.tokens)==expectedTokens,
                      "subscription refresh preserves the period "+key)
                canvas.review.billingPeriod = .month
                canvas.click(CGPoint(x:80,y:267))
                check(canvas.review.tab == .recap && canvas.review.recapPeriod == .month && canvas.review.values.isEmpty,
                      "recap opens from the independent sidebar row "+key)
                canvas.review.summary=month
                canvas.review.highlights=RecapHighlights(UsageFact.projects(facts.filter{$0.date>=month.start}))
                check((canvas.review.highlights?.favoriteTokens ?? 0)<=(month.tokens ?? 0),"project fits the selected period "+key)
                canvas.review.art = .gpt
                canvas.readGitRecap()
                let pendingGit=canvas.review.gitRequest
                canvas.readGitRecap()
                check(pendingGit != nil && pendingGit===canvas.review.gitRequest && !canvas.review.includeGit,
                      "Git scan launches once and sharing remains opt-in "+key)
                pendingGit?.cancel();canvas.review.gitRequest=nil
                canvas.review.git=RecapGit(commits:46,repos:2,created:1)
                canvas.readGitRecap()
                check(canvas.review.gitRequest==nil,"completed Git results suppress duplicate scans "+key)
                canvas.review.includeGit=true
                canvas.review.includeAPI=true
                shot("recap")
                canvas.click(CGPoint(x:881,y:187))
                check(canvas.review.art == .chart,"chart cover is an alternative to character artwork "+key)
                shot("chart")
                canvas.click(CGPoint(x:552,y:228))
                check(!canvas.review.includeAPI,"API amount can be hidden from the card "+key)
                canvas.click(CGPoint(x:552,y:228))
                canvas.click(CGPoint(x:707,y:140))
                check(canvas.review.art != .gpt,"avatar tile changes the poster "+key)
                canvas.click(CGPoint(x:769,y:52))
                check(canvas.review.recapPeriod == .year && canvas.review.includeAPI && canvas.review.git==nil && !canvas.review.includeGit,
                      "period change retains API preference and drops old Git evidence "+key)
                canvas.click(CGPoint(x:80,y:196))
                check(canvas.review.tab == .trend && canvas.review.highlights==nil,"Token returns to trends "+key)
                for period in RecapPeriod.allCases {
                    autoreleasepool {
                        let data=png(RecapSummary(facts,period:period,now:date),theme)
                        let image=data.flatMap{NSBitmapImageRep(data:$0)}
                        check(image?.pixelsWide==1360 && image?.pixelsHigh==728 && image?.bitsPerSample==8,
                              "Retina PNG "+key+" "+period.title)
                        try! data?.write(to:folder.appendingPathComponent(key+"-card-\(period.rawValue).png"))
                    }
                }
                show(.preferences)
                check(canvas.review.summary==nil && canvas.review.facts.isEmpty && canvas.review.values.isEmpty,
                      "leaving Token drops all review data "+key)
                canvas.click(CGPoint(x:395,y:top+269))
                check(canvas.guardOpen,"alert settings available "+key)
                shot("guard")
                show(.tasks)
                canvas.setTimeline(1)
                canvas.timeline.intervals=[run(a,-78600,-62000),run(a,-34000,-14000),run(b,-72000,-45000),run(c,-29500,-8400)]
                shot("parallel")
                canvas.setTimeline(7)
                check(canvas.timeline.days==7,"seven-day timeline switch "+key)
                canvas.setTimeline(0)
                interactivePrompts=[hookC,hookB,hookA]
                redraw();shot("inbox")
                check(inbox.count==3 && canvas.inboxSelection == .hook(hookA) && !canvas.timeline.open && canvas.timeline.intervals.isEmpty,
                      "all pending hooks are selectable and timeline released "+key)
                if let item=taskItems(true).first {
                    let total:Int
                    switch item {
                    case .native(let job,_):total=tokens(for:job) ?? 0
                    case .provider(let task):total=task.tokens ?? 0
                    }
                    let input=total*9/10,hit=input*4/5
                    canvas.showTaskDetail(item,preview:TaskBreakdown(input:input,output:total-input,hit:hit,miss:input-hit,calls:20,children:2),
                                          previewSession:SessionPoint.demo)
                    shot("session")
                    let view=canvas.taskDetail
                    check(view?.session.count==20 && !canvas.inboxKey(36,flags:.command,repeated:false),
                          "modal task details suppress keyboard triage "+key)
                    view?.removeFromSuperview()
                    check(view?.session.isEmpty==true,"inspector releases per-call data on close "+key)
                }
                interactivePrompts=[];redraw()
            }
        }
        chooseTheme(.glass);chooseLanguage(false)
        interactivePrompts=[hookC,hookB,hookA];redraw();canvas.updateLayer()
        let row=CGPoint(x:canvas.workBody.midX,y:canvas.workBody.minY+48)
        check(canvas.isCurrentGesture(at:row,clicks:1) && !canvas.isCurrentGesture(at:row,clicks:2),
              "a second click cannot act on the next request")
        interactivePrompts=[hookC,hookB]
        check(!canvas.isCurrentGesture(at:row,clicks:1) && !canvas.inboxKey(36,flags:.command,repeated:false),
              "pending redraw cannot transfer a click or keyboard approval to a replacement row")
        interactivePrompts=[hookC,hookB,hookA]
        check(canvas.inboxKey(125,flags:[],repeated:false) && !canvas.inboxKey(36,flags:.command,repeated:false),
              "keyboard cannot confirm a selection until the new focus ring has rendered")
        canvas.updateLayer()
        check(!canvas.inboxKey(51,flags:.command,repeated:false) && inbox.count==3,"questions cannot be denied as permissions")
        _=canvas.inboxKey(126,flags:[],repeated:false);canvas.updateLayer()
        check(!canvas.inboxKey(36,flags:.command,repeated:true) && !canvas.inboxKey(36,flags:[.command,.shift],repeated:false) &&
              canvas.inboxKey(36,flags:.command,repeated:false) && inbox.count==2 && !interactivePrompts.contains(hookA),
              "one explicit allow resolves only the focused permission, ignoring repeats and other modifiers")
        canvas.updateLayer()
        canvas.selectInbox(1);canvas.updateLayer()
        check(canvas.inboxKey(51,flags:.command,repeated:false) && inbox==[.hook(hookB)],
              "command-delete denies only the selected hook")
        inboxAction(.hook(hookB),.option("Staging"))
        check(inbox.isEmpty && pendingInteractive==nil,"explicit option clears the hook and compact indicator")
        let long=InteractivePrompt(id:"sample",source:"codex",kind:.question,title:"Choose",
            options:["OK",String(repeating:"long ",count:20)],createdAt:now)
        check(long.visibleOptions(limit:2,width:56,size:12)==["OK"],"long options remain in the editor and cannot be submitted by a clipped pill")
        var question=Job(id:"sample-thread",agent:.openAI,title:"Sample",start:now,isCodex:true,threadID:UUID(),questionID:"call-1")
        question.otherQuestionIDs=["call-2","call-1"]
        let originalJobs=data.jobs,originalPermissions=permissions
        let fake=AXUIElementCreateApplication(getpid())
        let permission=PermissionRequest(agent:.claude,pid:getpid(),window:fake,control:fake,link:nil,title:"Sample",
                                         allowControl:fake,denyControl:fake)
        data.jobs=[question]
        permissions[.claude]=[permission]
        interactivePrompts=[hookB];syncAttention()
        check(inbox.count==4 && inbox.contains(.desktop(.question(question,"call-2"))),
              "two Codex questions, a desktop approval and a hook coexist without duplicates")
        openRequest(.question(question,"call-1"))
        check(inbox.count==4,"opening a question does not resolve it")
        inboxAction(.desktop(.permission(permission)),.deny)
        question.questionID="call-2";question.otherQuestionIDs=[]
        data.jobs=[question];syncAttention()
        check(inbox==[.desktop(.question(question,"call-2")),.hook(hookB)],"only resolved items disappear from the mixed inbox")
        interactivePrompts=held;data.jobs=originalJobs;permissions=originalPermissions;syncAttention()
        filter=originalAgent;providers.chartFilter=originalProvider;span=originalSpan
        let warning=UsageGuard.Alert(service:a,rule:.context,value:91)
        push(.guardAlert(warning))
        check(alertPanel != nil && page == .tasks,"guard banner leaves the active workspace in place")
        data.claude?.personalTier=oldTier
        capture(gallery+"/guard-banner",alertView)
        dismissBanner()
        show(.mini)
        push(.guardAlert(warning))
        check(alertPanel != nil && page == .mini,"guard uses a separate alert for a hidden workspace")
        dismissBanner()
        for mode in [DisplayMode.notch,.edge,.menu,.orb] {
            switchDisplay(mode);show(.mini)
            push(.guardAlert(warning))
            check(page == .banner && notice != nil && alertPanel==nil,"guard reaches "+mode.rawValue)
            dismissBanner()
        }
        switchDisplay(.window);show(.tasks)
        redraw()
    }
}
#endif
