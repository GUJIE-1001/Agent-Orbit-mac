import AppKit

extension IslandView {
    func valuePanel(_ b:NSRect) {
        let x=b.minX+18,y=b.minY+12,width=b.width-36
        let connected=controller.services.cards
        let cards=reviewService.map{[$0]} ?? (connected+review.values.keys.filter{!connected.contains($0)}.sorted{$0.key<$1.key})
        var amount:Double?,volume=0
        for card in cards {
            guard let value=review.values[card] else {continue}
            volume+=value.tokens
            if let dollars=value.dollars {amount=(amount ?? 0)+dollars}
        }
        let total=ModelPricing.money(amount),tokens=exact(amount==nil ? nil:volume)
        let period=review.billingPeriod
        let range=review.range ?? period.range()
        let title=period.title+tr(" API 价格"," · API price")
        let used=label(title,r(x,y,width-382,28),15,.semibold)
        crispLabel(total,r(x+used+11,y,width-used-260,28),19,.semibold,mint,.left,true)
        setAccessibilityLabel(title+" · "+total+" · "+tokens+" tokens")
        label(tokens+" tokens",r(x+width-242,y,242,28),12,.medium,sub,.right,true)

        let headers=[tr("服务 / 方案","Service / plan"),"Tokens",tr("API 价格","API price"),
                     tr("月费 USD","USD / mo"),tr("差额","Difference"),tr("倍数","API / fee")]
        let cols:[CGFloat]=[0,0.228,0.417,0.578,0.735,0.89,1]
        func field(_ i:Int,_ top:CGFloat,_ height:CGFloat)->NSRect {
            r(x+cols[i]*width,top,(cols[i+1]-cols[i])*width-6,height)
        }
        for i in headers.indices {
            label(headers[i],field(i,y+36,21),11,.medium,muted,i==0 ? .left:i==3 ? .center:.right)
        }
        let capacity=max(1,Int((b.height-119)/49))
        reviewPager(r(x,b.maxY-37,width,26),count:cards.count,capacity:capacity)
        let combined=reviewService==nil && (review.values[.native(.gemini)]?.tokens ?? 0)>0 &&
            (review.values[.native(.antigravity)]?.tokens ?? 0)>0
        for (i,card) in cards.dropFirst(review.offset).prefix(capacity).enumerated() {
            let top=y+61+CGFloat(i)*49
            fill(r(x,top,width,0.65),rule)
            edgeIcon(card,in:r(x,top+15,18,18))
            let first=field(0,top,48)
            let plan=controller.suggestedFee(card) ?? (combined && card == .native(.gemini) ? controller.suggestedFee(.native(.antigravity)):nil)
            let monthly=feeOverride(card) ?? plan?.usd
            label(card.name,r(x+25,top+4,first.width-26,22),12,.semibold)
            label(plan?.plan ?? "—",r(x+25,top+25,first.width-26,18),10.5,.medium,muted)
            let value=review.values[card] ?? ModelPricing.Value()
            let count=value.dollars==nil ? "—":exact(value.tokens)
            let money=value.money
            label(count,field(1,top,48),count.count>15 ? 10.5:12,.medium,sub,.right,true)
            label(money,field(2,top,48),money.count>12 ? 11:13,.semibold,text,.right,true)
            let box=field(3,top,48).insetBy(dx:4,dy:5)
            fill(box,wash,10,rule)
            if let fee=monthly {
                let shared=combined && (card == .native(.gemini) || card == .native(.antigravity))
                let price=shared ? r(box.minX,box.minY+1,box.width,20):box
                label(ModelPricing.money(fee),price,12,.semibold,mint,.center,true)
                if shared {
                    label(tr("共享","Shared"),r(box.minX,box.minY+20,box.width,15),10,.medium,sub,.center)
                }
            } else {
                label(tr("＋ 月费","＋ Fee"),box,12,.medium,mint,.center)
            }
            tap(box){[unowned self] in editFee(card)}
            guard let comparison=period.comparison(for:card,values:review.values,monthly:monthly,range:range,combined:combined) else {
                label(tr("合并至 Gemini","Included in Gemini"),field(4,top,48).union(field(5,top,48)),11,.medium,muted,.right)
                continue
            }
            let delta=comparison.delta,ratio=comparison.ratio
            let ink=comparison.multiple.map{$0>=1 ? mint:gold} ?? muted
            let joint=combined && card == .native(.gemini)
            let detail=(period != .month || joint) && comparison.multiple != nil
            let rowY=detail ? top+4:top,h:CGFloat=detail ? 22:48
            label(delta,field(4,rowY,h),delta.count>12 ? 10.5:12,.semibold,ink,.right,true)
            label(ratio,field(5,rowY,h),ratio.count>8 ? 10.5:13,.semibold,ink,.right,true)
            if detail {
                let caption=joint ? tr("合并订阅费 ","Shared fee "):tr("本期订阅费 ","Period fee ")
                label(caption+ModelPricing.money(comparison.fee),field(4,top+25,18).union(field(5,top+25,18)),10,.medium,sub,.right,true)
            }
        }
        if cards.isEmpty {label(tr("尚未连接服务","No connected services"),b,13,.medium,muted,.center)}
    }

    private func feeOverride(_ card:ServiceCard)->Double? {
        #if VERIFY
        return review.values[card]?.fee
        #else
        return SubscriptionFees.value(card)
        #endif
    }

    private func editFee(_ card:ServiceCard) {
        let prompt=NSAlert(),field=NSTextField(frame:r(0,0,320,26))
        prompt.messageText=card.name+" · "+tr("订阅月费（美元）","Monthly fee (USD)")
        var info=tr("未识别到可用月费。","No automatic fee available.")
        if let plan=controller.suggestedFee(card) {
            let suggested=plan.plan+" · "+ModelPricing.money(plan.usd)
            field.placeholderString=suggested
            info=suggested
        }
        if card == .native(.gemini) || card == .native(.antigravity) {
            info+="\n"+tr("Gemini 与 Antigravity 共用这笔月费。","This monthly fee applies to both Gemini and Antigravity.")
        }
        prompt.informativeText=info+"\n"+tr("仅存本机。输入正数，最多两位小数。留空恢复自动识别。",
            "Stored on this Mac. Enter a positive amount with up to two decimals. Leave blank to restore automatic pricing.")
        if let fee=feeOverride(card) {field.stringValue=String(format:"%.2f",fee)}
        prompt.accessoryView=field
        prompt.addButton(withTitle:tr("保存","Save"));prompt.addButton(withTitle:tr("取消","Cancel"))
        prompt.window.initialFirstResponder=field
        while prompt.runModal() == .alertFirstButtonReturn {
            let raw=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            let fee=SubscriptionFees.parse(raw)
            guard raw.isEmpty || fee != nil else {
                field.textColor = .systemRed
                field.selectText(nil)
                NSSound.beep()
                continue
            }
            #if VERIFY
            review.values[card,default:ModelPricing.Value()].fee=fee
            #else
            SubscriptionFees.set(fee,for:card)
            #endif
            needsDisplay=true
            break
        }
    }
}
