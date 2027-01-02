import Foundation
import CryptoKit

// The selected API family and its secret occupy one Keychain item. Never
// retry a failed credential in another region or on a different product.
enum PlanLane:String,Codable {
    case china,global,moonshotCN,moonshotGlobal,original
    var international:Bool {self == .global || self == .moonshotGlobal}
    static func choices(_ id:ProviderID)->[Self] {
        switch id {
        case .kimi:return [.china,.global,.moonshotCN,.moonshotGlobal]
        case .minimax,.glm,.tencent,.workbuddy:return [.china,.global]
        default:return [.china]
        }
    }
}

struct PlanCredential:Codable {
    let lane:PlanLane
    let key:String
    var scope:String {
        // Used only to reset today's counters on account or endpoint changes.
        Data(SHA256.hash(data:Data((lane.rawValue+"\n"+key).utf8)).prefix(16)).base64EncodedString()
    }
    func encode()->Data? {
        guard DeepSeek.validKey(key),let json=try? JSONEncoder().encode(self) else {return nil}
        return Data([0])+json
    }
    static func decode(_ data:Data,id:ProviderID)throws->Self {
        if data.first==0 {
            guard let item=try? JSONDecoder().decode(Self.self,from:data.dropFirst()),
                  PlanLane.choices(id).contains(item.lane),DeepSeek.validKey(item.key)
            else {throw ProviderFailure.unauthorized}
            return item
        }
        // Existing untagged keys stay pinned to their original host.
        guard id != .tencent && id != .workbuddy,let key=String(data:data,encoding:.utf8),DeepSeek.validKey(key)
        else {throw ProviderFailure.unauthorized}
        return Self(lane:.original,key:key)
    }
}

enum PlanAccount {
    // All variants use a single explicitly saved credential. Failure of an
    // optional balance or daily charge does not erase a separate quota.
    static func load(_ id:ProviderID,_ item:PlanCredential?,now:Date=Date(),
                     get:(PlanEndpoint,String)throws->JSON=PlanTransport.get,
                     cli:(String,[String])throws->JSON=PlanTransport.cli)throws->ProviderReading {
        let key=item?.key ?? ""
        let global=item?.lane.international == true
        func existing()throws->ProviderReading {try PlanFetch.load(id,key:key,now:now,get:get,cli:cli)}
        guard let item else {
            if id == .deepseek || id == .workbuddy {throw ProviderFailure.missingKey}
            return try existing()
        }
        guard item.lane == .original || PlanLane.choices(id).contains(item.lane) else {throw ProviderFailure.unauthorized}
        let currency=global ? "USD":"CNY"
        switch id {
        case .deepseek:
            guard var reading=DeepSeek.parseBalance(try get(.deepSeekBalance,key)) else {throw ProviderFailure.invalidResponse}
            reading.date=now
            return reading
        case .kimi:
            if [.moonshotCN,.moonshotGlobal].contains(item.lane) {
                let body=try get(.moonshot(global),key)
                guard body["error"]==nil,let wallet=body["data"] as? JSON,
                      let amount=money(wallet["available_balance"]) else {throw ProviderFailure.invalidResponse}
                return ProviderReading(plan:"Moonshot API",balance:amount,currency:currency,date:now,
                    granted:money(wallet["voucher_balance"]),toppedUp:money(wallet["cash_balance"]),available:amount>0)
            }
            return try PlanFetch.parse(.kimi,get(global ? .kimiGlobal:.kimi,key),now:now)
        case .minimax:
            if item.lane == .original {return try existing()}
            let quota=Result { ()throws->ProviderReading in
                do {
                    let raw=try get(.miniPlan(global),key)
                    if let plan=try? PlanFetch.parse(.minimax,raw,now:now) {return plan}
                    guard success(raw) else {throw status(raw)}
                } catch ProviderFailure.unavailable {
                    // Older accounts may expose only the Coding Plan route.
                }
                return try PlanFetch.parse(.minimax,get(.miniLegacy(global),key),now:now)
            }
            let wallet=Result { ()throws->Double in
                let body=try get(.miniWallet(global),key)
                guard success(body),let balance=money(body["available_amount"]) else {throw status(body)}
                return balance
            }
            var value=try combined(quota,wallet,currency:currency,now:now)
            if value.balance != nil,let data=try? get(.miniSpend(global,now),key),
               success(data),let spent=money(data["consume_cash_sum"]),spent>=0 {
                value.billedToday=spent
            }
            return value
        case .glm:
            let quota=Result {try global ? PlanFetch.parse(.glm,get(.glmGlobal,key),now:now):existing()}
            var cumulative:Double?
            let wallet=Result { ()throws->Double in
                let raw=try get(.glmWallet(global),key)
                guard raw["success"]==nil || raw["success"] as? Bool == true,
                      raw["code"]==nil || money(raw["code"])==200,let data=raw["data"] as? JSON,
                      let amount=money(data["availableBalance"]) else {throw ProviderFailure.invalidResponse}
                if let total=money(data["totalSpendAmount"]),total>=0 {cumulative=total}
                return amount
            }
            var value=try combined(quota,wallet,currency:currency,now:now)
            value.billedTotal=cumulative
            return value
        case .tencent,.workbuddy:
            return try workBuddy(get(.workBuddy(global,now),key),now:now)
        default:throw ProviderFailure.unsupported
        }
    }

    private static func combined(_ quota:Result<ProviderReading,Error>,_ wallet:Result<Double,Error>,
                                 currency:String,now:Date)throws->ProviderReading {
        guard let amount=try? wallet.get() else {
            if let plan=try? quota.get() {return plan}
            if case .failure(let error)=wallet,error as? ProviderFailure == .unauthorized {throw ProviderFailure.unauthorized}
            return try quota.get()
        }
        var result=(try? quota.get()) ?? ProviderReading(plan:"API",date:now)
        result.balance=amount
        result.currency=currency
        result.available=amount>0
        return result
    }
    private static func status(_ body:JSON)->ProviderFailure {
        let status=money((body["base_resp"] as? JSON)?["status_code"])
        return [1003,1004,1016].contains(status ?? 0) ? .unauthorized:.invalidResponse
    }
    private static func success(_ body:JSON)->Bool {
        money((body["base_resp"] as? JSON)?["status_code"])==0
    }
    private static func money(_ raw:Any?)->Double? {
        let value:Double?
        if let n=raw as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID() {value=n.doubleValue}
        else if let s=raw as? String,s.utf8.count<=40 {value=Double(s)}
        else {return nil}
        guard let value,value.isFinite,abs(value)<1e14 else {return nil}
        return value
    }

    static func workBuddy(_ body:JSON,now:Date)throws->ProviderReading {
        let paths=[["data"],["data","data"],[],["data","Response","Data"],
                   ["data","data","Response","Data"],["Response","Data"],
                   ["data","response","data"],["response","data"]]
        var packages:[JSON]?
        for path in paths {
            guard let node=path.reduce(Optional(body),{ $0?[$1] as? JSON }),
                  let list=(node["Accounts"] ?? node["accounts"]) as? [JSON] else {continue}
            // A partial page could hide a second package.
            guard list.count<=100,(money(node["TotalCount"] ?? node["totalCount"]) ?? Double(list.count))<=Double(list.count)
            else {throw ProviderFailure.invalidResponse}
            packages=list;break
        }
        guard let packages else {throw ProviderFailure.invalidResponse}
        var total=0.0,remaining=0.0
        let dateFormat=PlanTransport.chinaTime("yyyy-MM-dd HH:mm:ss")
        packageLoop: for row in packages {
            let code=row["Status"] ?? row["status"]
            let status=money(code)
            guard status != nil || code==nil else {throw ProviderFailure.invalidResponse}
            guard status==nil || status==0 || status==3 else {continue}
            for key in ["PackageEndTime","DeductionEndTime","ExpiredTime","CycleEndTime"] {
                guard let raw=row[key] ?? row[key.prefix(1).lowercased()+key.dropFirst()] else {continue}
                let text=raw as? String ?? ""
                guard let end=money(raw).flatMap({unix($0)}) ?? unix(text) ?? dateFormat.date(from:text)
                else {throw ProviderFailure.invalidResponse}
                if end<=now {continue packageLoop}
                break
            }
            guard let size=money(row["CycleCapacitySizePrecise"] ?? row["cycleCapacitySizePrecise"]),size>=0,
                  let left=status==3 ? 0:money(row["CycleCapacityRemainPrecise"] ?? row["cycleCapacityRemainPrecise"]),
                  left>=0,left<=size else {throw ProviderFailure.invalidResponse}
            total+=size;remaining+=left
        }
        guard total>0 else {throw ProviderFailure.unavailable}
        let credits=ProviderWindow(minutes:0,usedPercent:100*((total-remaining)/total),
            used:total-remaining,total:total,unit:"Credits")
        return ProviderReading(plan:"WorkBuddy",windows:[credits],date:now)
    }
}

// One current-day snapshot per explicitly connected account. No per-request
// history, no prices inferred from a subscription, no balance polling timer.
struct PlanSpend:Codable,Equatable {
    let scope:String, currency:String
    var date:Date
    private var balance:Double
    private var billedTotal:Double?
    private(set) var amount:Double?

    static func observed(_ reading:ProviderReading,scope:String,previous:Self?,calendar:Calendar = .current)->Self? {
        guard let currency=reading.currency,["CNY","USD"].contains(currency),
              let balance=reading.balance,balance.isFinite,abs(balance)<1e14 else {return nil}
        var next=Self(scope:scope,currency:currency,date:reading.date,balance:balance,
                      billedTotal:reading.billedTotal,amount:reading.billedToday)
        guard let old=previous,old.scope==scope,old.currency==currency else {return next}
        guard reading.date>old.date else {return old}
        guard calendar.isDate(old.date,inSameDayAs:reading.date) else {return next}
        // A server's dated cash total replaces the prior observation. An
        // increasing cumulative spend wins over net changes after a top-up.
        if next.amount==nil {
            let change:Double
            if let total=next.billedTotal,let prior=old.billedTotal {change=total-prior}
            else {change=old.balance-balance}
            if change>0 {next.amount=(old.amount ?? 0)+change}
            else {next.amount=old.amount}
        }
        return next
    }

    func display(now:Date=Date(),calendar:Calendar = .current)->String? {
        guard calendar.isDate(date,inSameDayAs:now),date<=now,
              let amount,amount>=0,amount.isFinite else {return nil}
        return ProviderReading(currency:currency).money(amount)
    }
}
