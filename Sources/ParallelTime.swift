import AppKit

struct ParallelTime {
    struct Run {
        let service:ServiceCard
        let span:DateInterval
    }
    struct Lane {
        let service:ServiceCard
        let spans:[DateInterval]
        let elapsed:TimeInterval
    }
    let range:DateInterval
    let lanes:[Lane]
    let overlap:TimeInterval
    let simultaneous:[DateInterval]

    private static func merged(_ groups:[ServiceCard:[DateInterval]],range:DateInterval)->[Lane] {
        var lanes=[Lane]()
        for (service,group) in groups {
            var spans=[DateInterval]()
            for span in group.sorted(by:{$0.start<$1.start}) {
                guard let part=span.intersection(with:range),part.duration>0 else {continue}
                if let prior=spans.last,prior.end>=part.start {
                    spans[spans.count-1]=DateInterval(start:prior.start,end:max(prior.end,part.end))
                } else {spans.append(part)}
            }
            if !spans.isEmpty {lanes.append(Lane(service:service,spans:spans,elapsed:spans.reduce(0){$0+$1.duration}))}
        }
        return lanes
    }

    // Repeated calls from the same turn often cover the same interval.
    // Collapse those once on the review queue before mixing in live tasks.
    static func history(_ facts:[UsageFact],range:DateInterval)->[Run] {
        var groups=[ServiceCard:[DateInterval]]()
        for row in facts {
            if let span=row.interval {groups[row.service,default:[]].append(span)}
        }
        return merged(groups,range:range).flatMap { lane in
            lane.spans.map{Run(service:lane.service,span:$0)}
        }
    }
    init(runs:[Run],range:DateInterval) {
        self.range=range
        var groups=[ServiceCard:[DateInterval]]()
        for run in runs {groups[run.service,default:[]].append(run.span)}
        let lanes=Self.merged(groups,range:range)
        // Lanes are already ordered. Sort their adjacent endpoints directly
        // instead of building and then sorting a dictionary on each redraw.
        var changes=[(Date,Int)]()
        changes.reserveCapacity(lanes.reduce(0){$0+2*$1.spans.count})
        for lane in lanes {
            for span in lane.spans {
                changes.append((span.start,1))
                changes.append((span.end,-1))
            }
        }
        self.lanes=lanes.sorted{$0.elapsed==$1.elapsed ? $0.service.key<$1.service.key:$0.elapsed>$1.elapsed}
        var active=0,previous=range.start,shared=[DateInterval]()
        changes.sort{$0.0<$1.0}
        for (date,change) in changes {
            if active>=2 && date>previous {shared.append(DateInterval(start:previous,end:date))}
            active+=change;previous=date
        }
        simultaneous=shared
        overlap=shared.reduce(0){$0+$1.duration}
    }
    static func tasks(_ items:[TaskItem],now:Date)->[Run] {
        items.compactMap { item in
            let service:ServiceCard
            switch item {
            case .native(let job,_):
                guard !job.uncertain else {return nil}
                service = .native(job.agent)
            case .provider(let task):service = .provider(task.provider)
            }
            let end=min(now,item.end ?? now)
            guard let start=item.start,start<end else {return nil}
            return Run(service:service,span:DateInterval(start:start,end:end))
        }
    }
}

final class TimelineState {
    var days=0
    var request:Operation?
    var intervals=[ParallelTime.Run]()
    var offset=0
    var open:Bool {days>0}
    func reset() {request?.cancel();request=nil;intervals=[];days=0;offset=0}
}

extension IslandView {
    func setTimeline(_ days:Int) {
        taskDetail?.removeFromSuperview()
        timeline.reset()
        guard days==1 || days==7 else {controller.redraw();return}
        timeline.days=days
        let ticket=Operation(),now=Date()
        timeline.request=ticket
        let range=DateInterval(start:now.addingTimeInterval(-86400*Double(days)),end:now)
        controller.reviewUsage(range,request:ticket,prepare:{ParallelTime.history($0,range:range)}){[weak self] runs in
            guard let self,self.timeline.request===ticket else {return}
            self.timeline.request=nil
            self.timeline.intervals=runs
            self.needsDisplay=true
        }
        controller.redraw()
    }
    func taskTabs() {
        let bar=r(306,38,235,32),step=(bar.width-4)/3
        segmentedBar(bar)
        for (i,pair) in [(0,tr("列表","List")),(1,tr("24 小时","24h")),(7,tr("7 天","7 days"))].enumerated() {
            let item=r(bar.minX+2+CGFloat(i)*step,bar.minY+2,step,28)
            let active=timeline.days==pair.0
            segmentedPill(item,active:active)
            label(pair.1,item,11.5,.semibold,active ? mint:sub,.center)
            tap(item){[unowned self] in setTimeline(pair.0)}
        }
    }
    func parallelPanel(_ b:NSRect) {
        let now=Date(),range=DateInterval(start:now.addingTimeInterval(-86400*Double(timeline.days)),end:now)
        let runs=ParallelTime.tasks(controller.taskItems(true)+controller.taskItems(false),now:now)
        let report=ParallelTime(runs:runs.isEmpty ? timeline.intervals:runs+timeline.intervals,range:range)
        pane(b)
        let x=b.minX+18,y=b.minY+14,width=b.width-36
        label(tr("多服务并行","Parallel activity"),r(x,y,width-230,28),16,.semibold)
        let summary=report.lanes.isEmpty ? "—":elapsed(report.overlap)
        let caption=tr("并行节省约 ","Est. time saved  ")+summary
        crispLabel(caption,r(x+width-242,y,242,28),15,.semibold,mint,.right,true)
        label(tr("最近任务与本机可核实时段 · 两个以上服务的重叠时间只计一次","Recent tasks and timed local records · Overlap across 2+ services counts once"),
              r(x,y+30,width-36,20),11,.medium,muted)
        let refresh=r(b.maxX-45,y+25,28,28)
        symbol("arrow.clockwise",refresh,sub,12)
        tap(refresh){[unowned self] in setTimeline(timeline.days)}
        let capacity=max(1,Int((b.height-139)/43))
        timeline.offset=min(max(0,report.lanes.count-capacity),max(0,timeline.offset))
        let visible=report.lanes.dropFirst(timeline.offset).prefix(capacity)
        let px=x+124,pw=width-208,py=y+84,gap:CGFloat=43
        let gridH=CGFloat(visible.count)*gap
        func position(_ d:Date)->CGFloat {px+pw*CGFloat(d.timeIntervalSince(range.start)/range.duration)}
        let parts=timeline.days==1 ? 6:7
        for i in 0...parts {
            let d=range.start.addingTimeInterval(range.duration*Double(i)/Double(parts))
            let xx=position(d),c=Calendar.current.dateComponents([.month,.day],from:d)
            let stamp=timeline.days==1 ? hm(d):"\(c.month ?? 0)/\(c.day ?? 0)"
            label(stamp,r(xx-24,py-23,48,18),10,.medium,muted,.center,true)
            fill(r(xx,py,0.65,gridH),rule)
        }
        let shade=mint.withAlphaComponent(0.10)
        for span in report.simultaneous {
            let left=position(span.start)
            fill(r(left,py,max(1,position(span.end)-left),gridH),shade)
        }
        for (i,lane) in visible.enumerated() {
            let top=py+CGFloat(i)*gap
            edgeIcon(lane.service,in:r(x,top+13,17,17))
            label(lane.service.name,r(x+24,top,96,gap),12,.semibold)
            fill(r(px,top+15,pw,13),wash,6)
            let color=accent(lane.service)
            for span in lane.spans {
                let left=min(px+pw-2,position(span.start))
                let length=max(2,position(span.end)-left)
                fill(r(left,top+15,length,13),color,min(5,length/2))
            }
            label(elapsed(lane.elapsed),r(px+pw+3,top,81,gap),11,.medium,sub,.right,true)
        }
        if visible.isEmpty {label(tr("暂无可核实时段","No timed runs available"),b,13,.medium,muted,.center)}
        label(timeline.request==nil ? tr("浅色竖带标示并行区间","Shaded columns mark overlap"):tr("正在核对本机时段…","Reading local intervals…"),
              r(x,b.maxY-37,width-126,22),11,.medium,sub)
        for i in 0...1 where i==0 ? timeline.offset>0:timeline.offset+capacity<report.lanes.count {
            let box=r(b.maxX-85+CGFloat(i)*35,b.maxY-42,32,32)
            symbol(i==0 ? "chevron.up":"chevron.down",box,mint,12)
            tap(box){[unowned self] in timeline.offset+=i==0 ? -capacity:capacity;needsDisplay=true}
        }
        setAccessibilityLabel(caption)
    }
}
