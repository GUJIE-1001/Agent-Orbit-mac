// Bake the disk, orbital paths, and stars into Orbit.png at build time.
// IdleNotch supplies the moving service icons when the pointer enters.
import AppKit

let width=608,height=158
let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,
    samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let pixels=image.bitmapData!
func bell(_ x:Double)->Double {exp(-x*x)}
func fade(_ x:Double)->Double {let a=min(1,max(0,x));return a*a*(3-2*a)}
typealias RGB=SIMD3<Double>
let blue=RGB(0.38,0.68,1),pearl=RGB(0.95,0.83,0.88)
func light(_ x:Double,_ y:Double)->RGB {
    let ax=abs(x),r=hypot(x,y)
    if r<10.7 {return .zero}
    let side=fade(0.5+x/55),colour=blue*(1-side)+pearl*side
    let disk=bell(x/96)*bell(y/22)
    var v=RGB(11,17,28)*disk
    if ax<84 {
        let d=y-1.08-2.16*exp(-ax/26)+ax*0.018
        let band=0.6+ax*0.037
        let hot=0.84*bell(d/band)+0.96*bell((d+0.3)/0.31)+0.27*bell((d+0.95)/0.19)
        let rays=(hot+0.26*bell(d/(3+band))+0.08*bell(d/(7+band)))*fade((ax-8.5)/4)
        let z=y/r,rim=11.4+0.34*z,arc=12.8-0.9*z+0.19*(1-2*z*z)
        let ring=bell((r-rim)/0.33)+0.29*bell((r-rim)/1.15)+0.28*bell((r-12.08)/0.23)
        let far=0.59*bell((r-arc)/0.87)+0.27*bell((r-arc)/2.05)+0.3*bell((r-arc-0.64)/0.21)
        let corona=0.19*bell((r-12.5)/(z<0 ? 6.2:4.7))+0.047*bell((r-14)/13)
        var l=(ring+corona)*(1-0.26*side-0.14*z)+far*(1-0.16*side-0.37*z)*fade((r-11.2)/1.2)
        l+=rays*(1.22-0.54*side)*pow(max(0,1.02-(ax-11)/73),2.5)
        l+=0.28*bell((ax-15)/9)*bell((y-1.3)/1.4)
        l*=fade((r-10.68)/0.65)
        for k in 0..<3 {v[k]+=(255-v[k])*(1-exp(-l*(colour[k]*1.65+max(0,l-0.55)*0.45)))}
    }
    // Normalize the ellipse gradient so the stroke stays thin at its ends.
    let phi=atan2(y/24.9,x/116)
    let dist=(hypot(x/116,y/24.9)-1)/hypot(cos(phi)/116,sin(phi)/24.9)
    let track=bell(dist/0.4)*(83+55*pow(abs(cos(phi)),6))
    v+=colour*(track+21*bell((dist+3.65)/0.31)+11*bell(dist/2))
    return v
}
let tilt=0.048,cs=cos(tilt),sn=sin(tilt)
for j in 0..<height {
    for i in 0..<width {
        var colour=RGB.zero
        for dy in [0.125,0.375] {
            for dx in [0.125,0.375] {
                let x=Double(i)*0.5+dx-152,y=Double(j)*0.5+dy-37.2
                colour+=light(x*cs-y*sn,y*cs+x*sn)
            }
        }
        let edge=fade((Double(j)+1)/17)*fade(Double(height-j)/16)*fade(Double(min(i,width-i))/40)
        let p=pixels.advanced(by:j*image.bytesPerRow+i*4)
        for k in 0..<3 {p[k]=UInt8(clamping:Int((colour[k]*edge/4).rounded()))}
        p[3]=255
    }
}
let c=NSGraphicsContext(bitmapImageRep:image)!.cgContext
var seed:UInt32=49
func unit()->Double {seed=seed &* 1664525 &+ 1013904223;return Double(seed)/4294967296}
c.scaleBy(x:2,y:2)
for _ in 0..<140 {
    let x=unit()*298-149,y=unit()*69-34
    guard hypot(x,y)>15 else {continue}
    let r=0.13+0.32*unit()
    c.setFillColor(red:0.74,green:0.85,blue:1,alpha:0.09+0.49*unit())
    c.fillEllipse(in:CGRect(x:152+x-r,y:41.8+y-r,width:2*r,height:2*r))
}
c.flush()
// The 304 × 79 pt texture ends flush with the 30 pt lower corners of
// the shell. Bake a slightly inset arc once, without an animated layer mask.
for j in 0..<60 {
    for i in 0..<60 {
        let d=hypot(59.5-Double(i),59.5-Double(j))
        guard d>=59 else {continue}
        for x in [i,width-1-i] {
            let p=pixels.advanced(by:(height-1-j)*image.bytesPerRow+x*4)
            let alpha=max(0,60-d)
            for k in 0..<4 {p[k]=UInt8(Double(p[k])*alpha)}
        }
    }
}
try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]),options:.atomic)
