import AppKit

// The recommendation compares live allowances, never lifetime usage, balance
// or model availability. A vendor's highest score is a tie-breaker within one
// cached category, not a claim that a particular model is on this user's plan.
final class RoutingAdvisor {
    typealias Limit=(left:Double,reset:Date?)
    struct Choice {
        let card:ServiceCard
        let five:Limit?,week:Limit?
        let remaining:Double
        let reset:Date?
        let period:String
        init?(_ card:ServiceCard,updated:Date?,five:Limit?,week:Limit?,now:Date) {
            guard let updated,(-60...900).contains(now.timeIntervalSince(updated)) else {return nil}
            let limits=[five,week].compactMap{$0}
            guard let tight=limits.min(by:{$0.left<$1.left}),
                  limits.allSatisfy({$0.left>0 && $0.left<=100 && ($0.reset ?? .distantFuture)>now}) else {return nil}
            self.card=card;self.five=five;self.week=week
            remaining=tight.left;reset=tight.reset
            period=five?.left==tight.left ? "5h":"7d"
        }
        var quota:String {
            let values=[five.map{"5h "+IslandView.edgePercent($0.left)},week.map{"7d "+IslandView.edgePercent($0.left)}]
            return values.compactMap{$0}.joined(separator:"   ")
        }
    }

    private var revision:Int?
    private var generation=0
    private var scores=[ServiceCard:Double]()
    private var checked:Date?
    func reset() {
        generation &+= 1
        revision=nil;scores=[:];checked=nil
    }
    static func leaders(_ rows:[RankingSnapshot.Entry])->[ServiceCard:Double] {
        var result=[ServiceCard:Double]()
        for row in rows where row.license.lowercased() != "unreleased" {
            guard let card=row.brand else {continue}
            result[card]=max(result[card] ?? -.infinity,row.score)
        }
        return result
    }
    func load(_ store:RankingStore,changed:@escaping ()->Void) {
        guard revision != store.revision else {return}
        reset()
        revision=store.revision
        let token=generation
        store.offlineRows { [weak self,weak store] rows,stamp in
            guard let self,let store,token==self.generation,self.revision==store.revision,
                  let stamp,!rows.isEmpty else {return}
            self.scores=Self.leaders(rows)
            self.checked=stamp
            changed()
        }
    }
    static func suggest(_ choices:[Choice],scores:[ServiceCard:Double],checked:Date?,now:Date)->(Choice,Double?)? {
        // Prefer spare capacity in the tighter window. Within ten points,
        // compare known vendor scores, then prefer the earlier reset on ties.
        let sorted=choices.sorted {
            if $0.remaining != $1.remaining {return $0.remaining>$1.remaining}
            if $0.reset != $1.reset {return ($0.reset ?? .distantFuture)<($1.reset ?? .distantFuture)}
            return $0.card.key<$1.card.key
        }
        guard let best=sorted.first else {return nil}
        guard let checked,(-60...RankingStore.refreshPeriod).contains(now.timeIntervalSince(checked)),
              let top=scores[best.card] else {return (best,nil)}
        var suggestion=(best,top)
        for choice in sorted.dropFirst() where choice.remaining>=best.remaining-10 {
            if let score=scores[choice.card],score>suggestion.1 {suggestion=(choice,score)}
        }
        return suggestion
    }
    func recommendation(_ choices:[Choice],now:Date)->(Choice,Double?)? {
        Self.suggest(choices,scores:scores,checked:checked,now:now)
    }
}

extension IslandView {
    func routingPill() {
        let x:CGFloat=Language.english ? 319:279
        let box=r(x,38,speedRect.minX-x-14,32)
        guard box.width>=160 else {return}
        let now=Date(),p=controller.presentation
        let choices=controller.services.cards.compactMap{ card -> RoutingAdvisor.Choice? in
            let updated:Date?
            switch card {
            case .native(let a):updated=controller.overviewQuota(a)?.date
            case .provider(let id):
                guard controller.providers.problems[id]==nil else {return nil}
                updated=controller.providers.readings[id]?.date
            }
            return RoutingAdvisor.Choice(card,updated:updated,five:p.fiveHour(card),week:p.weekly(card),now:now)
        }
        guard !choices.isEmpty else {return}
        #if !VERIFY
        advisor.load(rankings){[weak self] in self?.needsDisplay=true}
        #endif
        guard let (choice,score)=advisor.recommendation(choices,now:now) else {return}
        fill(box,isLightTheme ? pillActive:wash,16,rule)
        edgeIcon(choice.card,in:r(x+11,box.midY-8,16,16))
        let title=tr("建议 ","Try ")+choice.card.name+"   ·   "+choice.quota
        let reset=choice.reset.map{choice.period+tr(" 重置 "," resets in ")+shortRemaining($0)}
        let category=rankings.query.epoch ? "ECI":rankings.field.title
        let reason=score.map{category+tr(" 厂商最高分 "," vendor best ")+String(format:"%.1f",$0)}
            ?? tr("仅按剩余额度","Quota only")
        let detail=[reset,reason].compactMap{$0}.joined(separator:"   ·   ")
        label(title,r(x+34,box.minY+1,box.width-54,16),11.5,.semibold,text,.left,true)
        label(detail,r(x+34,box.minY+16,box.width-54,14),10,.medium,sub,.left,true)
        symbol("chevron.right",r(box.maxX-20,box.minY,12,32),muted,9)
        tap(box){[unowned self] in deskChoice=choice.card;revealChoice();needsDisplay=true}
    }
}
