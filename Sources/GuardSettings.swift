import AppKit

extension UsageGuard.Rule {
    var title:String {
        switch self {
        case .spike:return tr("单轮消耗","Turn tokens")
        case .context:return tr("上下文占用","Context fill")
        case .quota:return tr("5h 额度剩余","5h quota left")
        case .burn:return tr("持续消耗","Sustained burn")
        }
    }
    var percentage:Bool {self == .quota || self == .context}
    var limits:ClosedRange<Int> {percentage ? (self == .quota ? 0:1)...100:1...1_000_000_000}
    var unit:String {percentage ? "%":self == .burn ? " tok/min":" tokens"}
}

extension IslandView {
    func guardSettings() {
        let x:CGFloat=37,y=top+17,width=w-2*x
        let back=r(x-4,y,152,29)
        symbol("chevron.left",r(x-4,y,16,29),mint,11)
        label(tr("用量预警","Usage alerts"),r(x+20,y,136,29),15,.semibold)
        tap(back){[unowned self] in guardOpen=false;needsDisplay=true}
        label(tr("只提醒，不中断任务","Alerts never interrupt a task"),r(x+150,y,width-150,29),11,.medium,muted,.right)
        let columns:[CGFloat]=[0,158,285,360,width]
        func cell(_ i:Int,_ top:CGFloat,_ height:CGFloat)->NSRect {
            r(x+columns[i],top,columns[i+1]-columns[i]-6,height)
        }
        let headings=[tr("规则","Rule"),tr("阈值","Threshold"),tr("持续","Duration"),tr("冷却","Cooldown")]
        for (i,title) in headings.enumerated() {
            label(title,cell(i,y+36,23),11,.medium,muted,i==0 ? .left:.center)
        }
        for (i,rule) in UsageGuard.Rule.allCases.enumerated() {
            let config=controller.usageGuard[rule]
            let yy=y+62+CGFloat(i)*49
            fill(r(x,yy,width,0.65),self.rule)
            let first=cell(0,yy,49)
            let toggle=r(x,yy+15,31,18)
            fill(toggle,config.enabled ? mint:wash,9,self.rule)
            fill(r(toggle.minX+(config.enabled ? 15:2),yy+17,14,14),config.enabled && !isLightTheme ? rgb(0x132331):text,7)
            label(rule.title,r(x+39,yy,first.width-39,49),12,.medium,config.enabled ? text:sub)
            tap(first){[unowned self] in
                controller.usageGuard[rule].enabled.toggle()
                controller.guardChanged()
            }
            for j in 1...3 {
                let box=cell(j,yy+9,31)
                if j==2 && rule != .burn {label("—",box,12,.medium,muted,.center);continue}
                let value=j==1 ? config.threshold:j==2 ? config.duration:config.cooldown
                let caption=j==1 ? (rule == .quota ? "≤ ":"≥ ")+exact(value)+(rule.percentage ? "%":""):"\(value) min"
                fill(box,wash,10,self.rule)
                label(caption,box,11.5,.medium,mint,.center,true)
                tap(box){[unowned self] in editGuard(rule,field:j,name:headings[j],current:value)}
            }
        }
        label(tr("单轮以可核验的轮次或单次请求计，持续消耗单位为 tok/min。",
                 "Turn or request when reported · Sustained burn in tok/min"),
              r(x,y+265,width,26),10.5,.medium,muted)
    }

    private func editGuard(_ rule:UsageGuard.Rule,field:Int,name:String,current:Int) {
        let limits=field==1 ? rule.limits:1...(field==2 ? 60:1440)
        let prompt=NSAlert(),input=NSTextField(frame:r(0,0,292,26))
        prompt.messageText=rule.title+" · "+name
        prompt.informativeText="\(limits.lowerBound)–\(limits.upperBound)"+(field==1 ? rule.unit:" min")
        input.stringValue=String(current)
        prompt.accessoryView=input;prompt.window.initialFirstResponder=input
        prompt.addButton(withTitle:tr("保存","Save"));prompt.addButton(withTitle:tr("取消","Cancel"))
        while prompt.runModal() == .alertFirstButtonReturn {
            guard let n=Int(input.stringValue),limits.contains(n) else {input.textColor = .systemRed;NSSound.beep();continue}
            var config=controller.usageGuard[rule]
            if field==1 {config.threshold=n}
            else if field==2 {config.duration=n}
            else {config.cooldown=n}
            controller.usageGuard[rule]=config
            controller.guardChanged();break
        }
    }

    func guardBanner(_ alert:UsageGuard.Alert,y:CGFloat) {
        edgeIcon(alert.service,in:r(36,y+6,30,30))
        label(alert.service.name+" · "+alert.rule.title,r(79,y-2,w-140,21),13,.semibold,gold)
        let number=exact(alert.value)+alert.rule.unit
        label(number+tr("    前往客户端","    Open client"),r(79,y+18,w-140,28),14,.semibold)
        symbol("arrow.up.right",r(w-58,y+7,27,30),gold,14)
        tap(bounds){[unowned self] in
            controller.dismissBanner()
            controller.openClient(alert.service)
        }
    }
}
