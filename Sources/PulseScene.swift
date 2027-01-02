import AppKit
import simd

enum PulseState {
    case normal,permission,question,failure,success,notice
    var ink:Int {
        switch self {
        case .normal:return 0x74E8FA
        case .permission,.failure:return 0xFF686F
        case .question,.notice:return 0xFFD16B
        case .success:return 0x62F1B3
        }
    }
    // A soft changeover twice per 1.5-second cycle. Keep the two warning
    // colors steady and adjacent when motion is reduced.
    fileprivate func light(_ t:Float,reduce:Bool)->Color3 {
        switch self {
        case .normal:return aqua
        case .question,.notice:return amber
        case .success:return mintLight
        case .permission:return red
        case .failure:
            if reduce {return red}
            let u=min(1,max(0,0.5-2*cos(t*tau/1.5)))
            return red+(amber-red)*u
        }
    }
}

struct PulseNode:Equatable {
    let card:ServiceCard?
    let name:String
    var detail:String
    let rate:Double
    let working:Bool
    var state:PulseState
    var waiting:Bool {state == .permission || state == .question}
    var active:Bool {working || state != .normal}
}

// Coordinates in flipped view points. Keep labels and the alert's anchor in
// the same projection, including during a move between Retina displays.
struct PulseLayout {
    let size:CGSize
    let center:CGPoint
    let radius:CGFloat
    let points:[CGPoint]
    let font:CGFloat
    init(_ size:CGSize,count:Int) {
        self.size=size
        let w=size.width,h=size.height
        center=CGPoint(x:w/2,y:h*0.52)
        radius=min(h*0.315,w*0.198)
        let rows=max(1,(count+1)/2)
        font=min(16,max(10,min(w/56,(h-100)/CGFloat(rows)*0.32)))
        let margin=max(112,font*8.9)
        points=(0..<count).map { i in
            let side:CGFloat=i%2==0 ? -1:1
            let n=max(1,i%2==0 ? rows:count/2)
            let v=n==1 ? 0:CGFloat(i/2)/CGFloat(n-1)*2-1
            let spread:CGFloat=n>4 ? 0.365:n>2 ? 0.31:0.23
            let x=min(w/2-margin,w*(0.348-0.108*v*v))
            let top=max(104,h*(0.52-spread)),bottom=h*(0.52+spread)
            return CGPoint(x:w/2+side*x,y:top+(v+1)*(bottom-top)*0.5)
        }
    }
}

extension PulseLayout {
    // Continue into the parent node's quadrant. The endpoint stays outside
    // the orbit. Score the panel separately so it can move around the tip.
    func attachment(_ index:Int,panel:CGSize)->(tip:CGPoint,frame:CGRect) {
        let p=points[index],side:CGFloat=p.x>center.x ? 1:-1
        let up=p.y<center.y
        let direction:CGFloat=up ? -1:1
        let box=CGRect(origin:.zero,size:size).insetBy(dx:12,dy:12)
        let hud=CGRect(x:size.width-306,y:0,width:306,height:max(100,size.width*0.024+73))
        let free=(side>0 ? size.width-p.x:p.x)-12
        let gap:CGFloat=26
        let reach=min(free*0.81,size.width*0.17)
        let lateral=min(reach,free-panel.width-gap)
        let vertical=min(size.height*0.153,up ? p.y-32:size.height-p.y-32)
        var best=(tip:p,frame:CGRect.zero),cost=CGFloat.infinity
        for distance in [lateral,reach,reach*0.72] where distance>40 {
            for factor:CGFloat in [1,0.78,1.32,0.52,0.24] {
                let tip=CGPoint(x:p.x+side*distance,y:p.y+direction*vertical*factor)
                guard box.insetBy(dx:9,dy:9).contains(tip) else {continue}
                let outer=side>0 ? tip.x+gap:tip.x-gap-panel.width
                let aligned=min(box.maxX-panel.width,max(box.minX,tip.x-panel.width/2))
                let above=tip.y-panel.height-gap,below=tip.y+gap
                let middle=min(box.maxY-panel.height,max(box.minY,tip.y-panel.height/2))
                let origins=[CGPoint(x:outer,y:middle),
                             CGPoint(x:aligned,y:up ? above:below),
                             CGPoint(x:aligned,y:up ? below:above),
                             CGPoint(x:side>0 ? tip.x-panel.width-gap:tip.x+gap,y:middle)]
                for (rank,origin) in origins.enumerated() {
                    let frame=CGRect(origin:origin,size:panel)
                    guard box.contains(frame),!frame.contains(center),!frame.contains(p) else {continue}
                    var score=CGFloat(rank)*3+abs(factor-1)*8+(reach-distance)*0.022
                    if frame.intersects(hud) {score+=140}
                    if hud.insetBy(dx:-15,dy:-12).contains(tip) {score+=120}
                    for step in 1...4 {
                        let u=CGFloat(step)/5
                        let q=CGPoint(x:p.x+(tip.x-p.x)*u*u,y:p.y+(tip.y-p.y)*u*(2-u))
                        if frame.insetBy(dx:-12,dy:-12).contains(q) {score+=22}
                    }
                    for q in points {
                        if frame.insetBy(dx:-19,dy:-19).contains(q) {score+=80}
                        if hypot(tip.x-q.x,tip.y-q.y)<37 {score+=60}
                        let rect=CGRect(x:q.x<center.x ? q.x-152:q.x+18,y:q.y-18,width:134,height:36)
                        if rect.intersects(frame) || rect.contains(tip) {score+=25}
                    }
                    if score<cost {best=(tip,frame);cost=score}
                }
            }
        }
        if cost.isFinite {return best}
        let tip=CGPoint(x:p.x+side*reach,y:p.y+direction*vertical)
        let x=side>0 ? box.maxX-panel.width:box.minX
        let y=up ? box.maxY-panel.height:box.minY
        return (tip,CGRect(x:x,y:y,width:panel.width,height:panel.height))
    }
}

struct PulseBranch {
    var from:CGPoint
    var to:CGPoint
    var start:TimeInterval
    var retracting=false
    let state:PulseState
    func progress(_ now:TimeInterval)->Float {
        let u=Float(max(0,min(1,(now-start)/0.42)))
        let eased=u*u*(3-2*u)
        return retracting ? 1-eased:eased
    }
}

// One GPU instance per luminous line, point or diffuse halo.
struct PulseMark {
    var ends:SIMD4<Float>
    var ink:SIMD4<Float>
    var width:Float
    var glow:Float
}
typealias PulsePoint=SIMD2<Float>
private typealias Color3=SIMD3<Float>
private let aqua=Color3(0.23,0.87,1),ice=Color3(0.84,0.99,1),blue=Color3(0.19,0.47,1)
private let red=Color3(1,0.065,0.10)
private let dusk=Color3(0.24,0.44,0.66),amber=Color3(1,0.69,0.12),mintLight=Color3(0.07,1,0.35)
private let tau=Float.pi*2
private func xy(_ p:CGPoint)->PulsePoint {PulsePoint(Float(p.x),Float(p.y))}
private func polar(_ a:Float)->PulsePoint {PulsePoint(cos(a),sin(a))}

private struct PulseRandom {
    var seed:UInt64=19426
    mutating func next()->Float {
        seed=seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(seed >> 40)/16777216
    }
}

struct PulseScene {
    private var points=[(PulsePoint,Float)]()
    private var grains=[SIMD4<Float>]()
    private var neurons=[SIMD3<Float>]()
    private var edges=[(Int,Int)]()
    private(set) var field=[PulseMark]()
    private var extent=CGSize.zero
    private(set) var marks=[PulseMark]()
    var yaw:Float=0.27,pitch:Float = -0.29
    init() {
        var rng=PulseRandom()
        for i in 0..<2900 {
            let up=rng.next()*2-1,angle=rng.next()*tau
            let d:Float=i%5==0 ? 1+0.72*rng.next():0.36+0.62*pow(rng.next(),0.39)
            let flat=sqrt(1-up*up)
            grains.append(SIMD4(d*flat*cos(angle),d*up,d*flat*sin(angle),rng.next()))
        }
        for i in 0..<252 {
            let y=1-2*(Float(i)+0.5)/252,t=2.39996323*Float(i),k=0.86+rng.next()*0.15,s=k*sqrt(1-y*y)
            let p=SIMD3(s*cos(t),y*k,s*sin(t))
            for (j,q) in neurons.enumerated() where simd_distance_squared(p,q)<0.078 {edges.append((i,j))}
            neurons.append(p)
        }
        marks.reserveCapacity(24000)
        points.reserveCapacity(neurons.count)
    }
    private mutating func line(_ p:PulsePoint,_ q:PulsePoint,_ c:Color3,_ a:Float,_ width:Float=0.65) {
        marks.append(PulseMark(ends:SIMD4(p.x,p.y,q.x,q.y),ink:SIMD4(c,a),width:width,glow:0))
    }
    private mutating func dot(_ p:PulsePoint,_ r:Float,_ c:Color3,_ a:Float,_ diffuse:Bool=false) {
        marks.append(PulseMark(ends:SIMD4(p.x,p.y,p.x,p.y),ink:SIMD4(c,a),width:r*2,glow:diffuse ? 1:0))
    }
    private mutating func ring(_ p:PulsePoint,_ r:Float,_ c:Color3,_ a:Float,_ start:Float=0,_ arc:Float=tau,_ width:Float=0.75) {
        let steps=max(8,Int(arc*sqrt(r)*2.1))
        var prev=p+r*polar(start)
        for i in 1...steps {
            let next=p+r*polar(start+arc*Float(i)/Float(steps))
            line(prev,next,c,a,width)
            prev=next
        }
    }
    private mutating func background(_ size:CGSize) {
        guard extent != size else {return}
        extent=size
        swap(&field,&marks)
        marks.removeAll(keepingCapacity:true)
        var rng=PulseRandom()
        let w=Float(size.width),h=Float(size.height),unit=min(w,h)
        // Dust lanes slope past the nucleus. Keep their cores outside its silhouette.
        for i in 0..<145 {
            let t=rng.next(),f=tau*t
            let p=PulsePoint(t*w,h*(0.90-0.81*t+0.16*sin(f+0.45)+0.24*(rng.next()-0.5)))
            let tone=i%3==0 ? Color3(0.36,0.23,0.98):Color3(0.05,0.49,0.85)
            dot(p,(0.08+0.33*rng.next())*unit,tone,0.021*rng.next(),true)
        }
        for i in 0..<min(4200,Int(w*h/370)) {
            let p=PulsePoint(w*rng.next(),h*rng.next())
            let c=i%13==0 ? Color3(1,0.65,0.45):i%5==0 ? ice:dusk
            let size=0.26+pow(rng.next(),6)*0.86
            dot(p,size,c,0.16+0.66*rng.next())
            if i%43==0 {
                dot(p,9,c,0.4,true)
                line(p-PulsePoint(3,0),p+PulsePoint(3,0),c,0.6,0.5)
                line(p-PulsePoint(0,4),p+PulsePoint(0,4),c,0.6,0.5)
            }
        }
        swap(&field,&marks)
    }
    mutating func update(_ layout:PulseLayout,nodes:[PulseNode],branch:PulseBranch?,time:Float,now:TimeInterval,reduce:Bool) {
        background(layout.size)
        marks.removeAll(keepingCapacity:true)
        let idle = !nodes.contains{$0.active}
        let t=reduce ? 2.38:time
        let beat=sin(t*1.75)
        let breath:Float=(idle ? 0.89:1)+0.034*beat
        let energy:Float=idle ? 0.63:0.96+beat*0.04
        let center=xy(layout.center),r=Float(layout.radius)
        let ca=cos(yaw),sa=sin(yaw),cb=cos(pitch),sb=sin(pitch)
        func project(_ v:SIMD3<Float>)->(PulsePoint,Float) {
            let x=ca*v.x+sa*v.z,z=ca*v.z-sa*v.x,y=cb*v.y-sb*z,depth=sb*v.y+cb*z
            return (center+PulsePoint(x,y)*(r*6.4/(6.4-depth)),depth)
        }
        let dial=r*1.315
        dot(center,2.38*r,blue,0.21*energy,true)
        ring(center,dial,dusk,0.36)
        for i in 0..<192 {
            let axis=polar(tau*Float(i)/192)
            let length:Float=i%16==0 ? 8:i%4==0 ? 4:1.8
            line(center+dial*axis,center+(dial+length)*axis,dusk,0.72)
        }
        for i in 0..<5 {
            let a=1.37*Float(i)+t*0.22
            ring(center,dial,aqua,0.29,a,0.23)
            dot(center+dial*polar(a),1.25,aqua,0.85)
        }
        for (i,node) in nodes.enumerated() {
            connection(center,r,xy(layout.points[i]),node,i,t,reduce)
        }
        points.removeAll(keepingCapacity:true)
        for v in neurons {
            let k:Float=breath+0.044*sin(v.x*3+v.y*4+t)*cos(v.z*2-t*0.62)
            points.append(project(v*k))
        }
        for (i,j) in edges {
            let a=points[i],b=points[j]
            line(a.0,b.0,aqua,(a.1+b.1>0 ? 0.20:0.08)*energy,0.55)
        }
        for (i,p) in points.enumerated() {
            let c=i%4==0 ? ice:aqua
            let a=(0.6+0.34*sin(Float(i)+t*3))*(p.1>0 ? 1:0.48)*energy
            dot(p.0,i%9==0 ? 1.45:0.85,c,a)
            if i%4==0 {dot(p.0,7,c,a*0.66,true)}
        }
        let scale=max(0.72,min(1.3,r/180))
        for (i,g) in grains.prefix(r<170 ? 1650:2900).enumerated() {
            let v=SIMD3(g.x,g.y,g.z)
            let k:Float=breath+0.031*sin(v.x*3+t*2.7+v.z*2.4)
            let (p,z)=project(v*k)
            let bright=g.w>0.962
            let c=bright && i%5==0 ? amber:g.w>0.70 ? ice:g.w>0.37 ? aqua:blue
            let a=(0.14+0.66*g.w)*energy*(z>0 ? 1:0.55)
            dot(p,scale*(bright ? 1:0.26+g.w*0.42),c,a)
            if bright {dot(p,scale*7,c,0.56*a,true)}
        }
        // Nearby strands bend together in a time-varying magnetic field.
        let strands=r<175 ? 7:10,steps=r<175 ? 92:136
        var previous=[PulsePoint](repeating:.zero,count:strands)
        for i in 0..<8 {
            let f=Float(i),axis=f*2.39996+0.37,angle=0.25+1.12*sin(f*3.87+0.3)+0.14*sin(t*0.81+f)
            let co=cos(angle),si=sin(angle),cs=cos(axis),sn=sin(axis)
            let c=i==5 && !idle ? Color3(1,0.48,0.16):i%3==0 ? blue:aqua
            // Strands share the path of a magnetic field line. Evaluate its
            // trigonometry once per step, then spread the individual fibers.
            for k in 0...steps {
                let u=Float(k)*tau/Float(steps),v=u*3+f*1.4+t*1.36
                let base=0.79+0.145*sin(v)+0.089*cos(u*2-f+t*0.87)
                let spread=0.099+0.149*sin(4*u+f-t)
                let depth=0.24*sin(u*2+f+t*0.89)+0.075*sin(v*2)
                let tilt=0.34*cos(u*3+f-t),cu=cos(u),su=sin(u)
                for j in 0..<strands {
                    let strand=Float(j)/Float(strands)-0.5
                    let d=(base+strand*spread)*breath
                    let a=cu*d,b=su*d,pole=depth+strand*tilt
                    let y=b*co-pole*si
                    let (p,z)=project(SIMD3(a*cs-y*sn,a*sn+y*cs,b*si+pole*co))
                    if k>0 {line(previous[j],p,c,(j==0 ? 0.46:0.16)*(z>0 ? 1:0.46)*energy,j==0 ? 0.96:0.57)}
                    if j==0 && k%19==0 {dot(p,7,c,z>0 ? 0.33:0.12,true)}
                    previous[j]=p
                }
            }
        }
        let core=aqua
        dot(center,r*1.4,core,0.24*energy,true)
        dot(center,r*0.86,blue,0.44*energy,true)
        for i in 0..<20 {
            let a=tau*Float(i)/20
            var prev=center
            for j in 0..<38 {
                let u=Float(j)/37,theta=a+u*2.23-t*1.12
                let d=(0.056+0.48*u)*r*breath
                let p=center+PulsePoint(cos(theta),sin(theta)*(0.66+0.23*cos(2*a+t)))*d
                if j>0 {line(prev,p,i%5==0 ? ice:core,0.19*energy,0.81)}
                prev=p
            }
        }
        dot(center,r*0.49,core,1.3*energy,true)
        dot(center,r*0.23,ice,0.98*energy,true)
        dot(center,r*0.028,ice,1)
        if let branch {
            let progress=reduce ? (branch.retracting ? Float(0):1):branch.progress(now)
            if progress>0 {drawBranch(branch,progress,t,reduce,r)}
        }
    }

    private func ripple(_ u:Float,_ j:Float,_ f:Float,_ t:Float)->Float {
        let phase=j*1.571+f*0.8+u*5.2+t*1.8
        return 0.72*sin(phase)+0.44*sin(12*u+2.35*j+0.7*t)+0.18*cos(22*u+4*j)
    }
    private mutating func drawBranch(_ branch:PulseBranch,_ progress:Float,_ t:Float,_ reduce:Bool,_ radius:Float) {
        let start=xy(branch.from),delta=xy(branch.to)-start
        let color=branch.state.light(t,reduce:reduce)
        // Use the trunk's traveling waves. Ease away from the adjacent
        // text first, then sweep sideways and braid back into the new star.
        let distance=simd_length(delta)
        let normal=PulsePoint(-delta.y,delta.x)/max(1,distance)
        let strength=min(27,distance*0.093)
        let seed:Float=delta.x<0 ? 2.4:0.6
        func path(_ u:Float,_ fiber:Float=0)->PulsePoint {
            let bow=sin(6*u-1.6*t+seed)*0.38
            let wave=ripple(u,fiber,seed,t)+bow
            let tapered=strength*u*(1-u/progress)*4
            let sweep=PulsePoint(u*u*(2-u),u*(2-u))
            return start+delta*sweep+normal*(wave*tapered*progress)
        }
        let count=17
        for j in 0..<count {
            let fiber=Float(j)
            var prev=start
            for i in 1...44 {
                let next=path(Float(i)/44*progress,fiber)
                line(prev,next,color,j==0 ? 0.58:0.18,j==0 ? 0.92:0.53)
                prev=next
            }
            if j%2==0 {
                let u=0.1+0.78*(fiber*3.167+seed).truncatingRemainder(dividingBy:1)
                let q=path(u*progress,fiber)
                dot(q,0.92,color,0.84)
                dot(q,9,color,0.48,true)
            }
        }
        for i in 0..<4 {
            let u=(t*0.46+Float(i)*0.263).truncatingRemainder(dividingBy:1)
            let fiber=Float(i*3),q=path(u*progress,fiber),alpha=sin(u*Float.pi)
            dot(q,17,color,alpha*0.88,true)
            dot(q,1.35,ice,alpha)
            for k in 1...7 where u>0.009*Float(k) {
                dot(path((u-0.009*Float(k))*progress,fiber),1-0.085*Float(k),color,0.67*alpha)
            }
        }
        let p=path(progress)
        let size=min(10,max(6,radius*0.039))*(0.32+0.68*progress)
        beacon(p,size:size,color:color,t:t,phase:t,active:true,signal:branch.state,reduce:reduce)
    }
    private mutating func connection(_ center:PulsePoint,_ r:Float,_ p:PulsePoint,_ node:PulseNode,_ index:Int,_ t:Float,_ reduce:Bool) {
        let f=Float(index),d=p-center,sign:Float=d.x<0 ? -1:1
        let a=atan2(d.y,d.x)+sign*0.28
        let start=0.67*r*polar(a),normal=PulsePoint(-sin(a),cos(a))
        let bend=(abs(d.y)>15 ? (d.y>0 ? 1:-1):sign)*0.32+0.08*sin(f+t)
        let a1=PulsePoint(sign*min(r*1.32,abs(d.x)*0.82),start.y+bend*r),a2=PulsePoint(d.x*0.68,d.y*0.81-bend*r)
        let active=node.active
        let lamp=active ? node.state.light(t,reduce:reduce):dusk
        // Requests affect the endpoint only. A failed task also colors the trunk.
        let fault=node.state == .failure
        let color=fault ? lamp:active ? aqua:dusk
        func path(_ u:Float,_ j:Float)->PulsePoint {
            let v=1-u,wave=ripple(u,j,f,t)
            let width=r*(active ? 0.105:0.042)*u*v*4
            var q=start*(v*v*v)+a1*(3*v*v*u)
            q+=a2*(3*v*u*u)+d*(u*u*u)
            return center+q+normal*(wave*width)
        }
        let count=active ? (r<160 ? 13:19):5
        for j in 0..<count {
            var prev=center+start
            let c=fault && reduce && j%2==1 ? amber:j%4==1 && !fault && active ? blue:color
            for k in 1...34 {
                let next=path(Float(k)/34,Float(j))
                line(prev,next,c,fault ? (j==0 ? 0.96:0.29):active ? (j==0 ? 0.54:0.138):0.14,j==0 ? 1.05:0.55)
                prev=next
            }
            if j%2==0 {
                let q=path(0.12+0.78*(Float(j)*3.167+f*0.37).truncatingRemainder(dividingBy:1),Float(j))
                dot(q,j%4==0 ? 1.1:0.72,c,active ? 0.9:0.38)
                if active {dot(q,8,c,0.39,true)}
            }
        }
        if node.working && !node.waiting && !fault {
            let speed=Float(0.23+min(node.rate,2600)/4400)
            for k in 0..<4 {
                let u=1-(t*speed+f*0.217+Float(k)*0.263).truncatingRemainder(dividingBy:1)
                let q=path(u,Float(k*3)),alpha=max(0,sin(u*Float.pi))
                dot(q,19,color,alpha*0.84,true)
                dot(q,1.5,ice,alpha)
                for i in 1...7 where u+0.008*Float(i)<1 {dot(path(u+0.008*Float(i),Float(k*3)),1-0.08*Float(i),color,0.69*alpha)}
            }
        }
        beacon(p,size:min(15,max(9.5,r*0.068)),color:lamp,t:t,phase:t*0.9+f,
               active:active,signal:node.state,reduce:reduce)
    }
    private mutating func beacon(_ p:PulsePoint,size:Float,color:Color3,t:Float,phase:Float,active:Bool,signal:PulseState,reduce:Bool) {
        let lit=signal != .normal
        // A complete task keeps its own heartbeat until the user reviews it.
        // Only the green beacon changes size and brightness.
        let pulse:Float=signal == .success ? (reduce ? 0.65:0.5+0.5*sin(t*tau/1.26)):0
        let size=size*(1+0.22*pulse)
        if signal == .success {dot(p,size*5.2,color,0.4+0.9*pulse,true)}
        if lit {
            dot(p,size*3.6,color,0.72,true)
            dot(p,size*0.51,color,0.89)
        }
        dot(p,size*4.6,color,active ? 0.52:0.12,true)
        ring(p,size*1.6,signal == .failure && reduce ? amber:color,lit ? 0.65:0.28)
        ring(p,size*1.34,color,0.75,phase,1.67,1)
        ring(p,size*1.34,color,0.55,phase+Float.pi,1.08)
        ring(p,size,color,active ? 0.75:0.43)
        if active {
            dot(p+size*polar(phase*1.9),1.62,color,1)
            dot(p,size*1.5,color,0.9,true)
            dot(p,size*0.28,ice,1)
        } else {ring(p,size*0.32,dusk,0.84,0,tau,1.2)}
        if lit {
            for i in 0...1 {
                let v=((reduce ? 0.26:t*0.58)+Float(i)*0.5).truncatingRemainder(dividingBy:1)
                ring(p,size*(1.55+v*1.8),color,0.76*(1-v),0,tau,1.1)
            }
        }
    }
}
