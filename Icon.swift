// Render the macOS app icon at build time. The animated notch uses the
// separate texture from OrbitArt.swift and never runs this renderer.
import AppKit

typealias RGB = SIMD3<Double>
let ice = RGB(0.35, 0.67, 1), pearl = RGB(1, 0.82, 0.87)
func bell(_ t: Double) -> Double { exp(-t*t) }
func smooth(_ x: Double) -> Double {
    let a = max(0, min(1, x))
    return a*a*(3-2*a)
}

func orbit(_ u: Double, _ v: Double, detail: Double) -> RGB {
    let x = 0.9063*u + 0.4226*v, y = 0.9063*v - 0.4226*u
    let r = hypot(x,y), side = smooth((x+220)/460)
    let tint = ice*(1-side) + pearl*side
    let angle = y/max(1,r)
    let shadow = smooth((r-163)/9)
    let base = RGB(4,6,12) + RGB(26,35,54)*bell((u+300)/560)*bell((v-470)/290)
    var color = RGB(1,2,5)*(1-shadow) + base*shadow
    let weight = 1 + detail*1.35
    // A wide, off-centre halo behind the event horizon.
    let rim = r-176
    let arc = r-195-18*angle
    let hot = (1-0.42*side+0.29*angle)
    var light = bell(rim/(4.7*weight))*1.65 + 0.52*bell(rim/18)
    light += (bell(arc/(15*weight))*1.24 + bell(arc/43)*0.46)*(0.65+0.55*angle)
    light += 0.19*bell(arc/98) + 0.46*bell((arc-20)/3)*(1-detail)
    light *= shadow*hot
    // The rear half disappears behind the black hole. The near arc crosses the disk.
    let a = 370.0, b = 82.0
    var lo = 0.0, hi = Double.pi/2
    for _ in 0..<13 {
        let t = (lo+hi)*0.5, c = cos(t), s = sin(t)
        if a*abs(x)*s - b*abs(y)*c > (a*a-b*b)*s*c { hi = t } else { lo = t }
    }
    let d = hypot(a*cos(lo)-abs(x),b*sin(lo)-abs(y))
    let outer = d * (hypot(x/a,y/b) > 1 ? 1 : -1)
    let back = smooth((y+27)/54)
    let front = 1 - back + back*0.52*smooth((r-169)/43)
    let width = (4.0 + 5.4*abs(y)/b)*weight
    light += front*(bell(d/width)*2.1 + bell(d/(width*2.4))*0.5 + bell(d/55)*0.13)
    light += (1-detail)*front*0.42*bell((outer-20)/1.9)
    // One pearl on the foreground orbit.
    let p = hypot(x-271,y+55.8)
    light += bell(p/41)*0.65 + 4.7*smooth((27+detail*8-p)/11)
    for i in 0..<3 {
        color[i] += (255-color[i])*(1-exp(-light*(tint[i]*1.68+0.53*max(0,light-0.7))))
    }
    return color
}

func render(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let pixel = 1024.0/Double(size)
    let detail = min(1, max(0, (pixel-5)/48))
    let grid = max(1,min(12,Int(ceil(pixel/3))))
    for row in 0..<size {
        for col in 0..<size {
            var value = RGB.zero, alpha = 0.0
            for i in 0..<grid {
                for j in 0..<grid {
                    let u = (Double(col)+(Double(i)+0.5)/Double(grid))*pixel-512
                    let v = 512-(Double(row)+(Double(j)+0.5)/Double(grid))*pixel
                    let x = abs(u)-202, y = abs(v)-202
                    let d = 210+detail*53 - hypot(max(0,x),max(0,y)) - min(0,max(x,y))
                    let coverage = min(1,max(0,0.5+d*Double(grid)/pixel))
                    if coverage == 0 { continue }
                    let edge = (0.56+0.32*v/412-0.12*u/412)*(bell((d-2)/2.2)+0.17*bell(d/13))
                    let c = orbit(u,v,detail:detail) + RGB(129,154,181)*edge
                    value += c*coverage
                    alpha += coverage
                }
            }
            let dest = bitmap.bitmapData!.advanced(by:row*bitmap.bytesPerRow+col*4)
            let count = Double(grid*grid)
            for i in 0..<3 { dest[i] = UInt8(clamping:Int((min(alpha*255,value[i])/count).rounded())) }
            dest[3] = UInt8((alpha*255/count).rounded())
        }
    }
    return bitmap.representation(using:.png,properties:[:])!
}

let out = URL(fileURLWithPath:CommandLine.arguments[1])
var sizes = [Int:Data]()
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = base*scale
        if sizes[n] == nil { sizes[n] = render(n) }
        let name = "icon_\(base)x\(base)" + (scale == 1 ? "" : "@2x") + ".png"
        try sizes[n]!.write(to:out.appendingPathComponent(name))
    }
}
if CommandLine.arguments.count > 2 {
    let icons = URL(fileURLWithPath:CommandLine.arguments[2])
    for n in [16,32,48,128] {
        try (sizes[n] ?? render(n)).write(to:icons.appendingPathComponent("\(n).png"))
    }
}
