import AppKit
import Metal

// Same point-space data for the Metal display, test captures and software fallback.
// Render a rounded segment as a single instanced quad, antialiased at drawable scale.
private final class PulseGPU {
    static let shared=PulseGPU()
    private static let source="""
    #include <metal_stdlib>
    using namespace metal;
    struct Mark { float4 ends, ink; float width, glow; };
    struct Vertex {
        float4 position [[position]];
        float4 ink;
        float2 local;
        float4 shape;
    };
    vertex Vertex pulseVertex(uint v [[vertex_id]], uint i [[instance_id]],
                              const device Mark *marks [[buffer(0)]], constant float4 &screen [[buffer(1)]]) {
        Mark mark=marks[i];
        float2 p=mark.ends.xy,d=mark.ends.zw-p;
        float len=length(d),r=mark.width*0.5;
        float2 axis=len>0.0001 ? d/len:float2(1,0);
        float b=r+screen.z;
        float2 q=float2((v&1) ? len+b:-b,(v&2) ? b:-b);
        float2 pixel=p+q.x*axis+q.y*float2(-axis.y,axis.x);
        Vertex o;
        o.position=float4((pixel/screen.xy*2-1)*float2(1,-1),0,1);
        o.local=q;
        o.ink=mark.ink;
        o.shape=float4(len,r,mark.glow,screen.z);
        return o;
    }
    fragment half4 pulsePixel(Vertex v [[stage_in]]) {
        float dist=length(float2(v.local.x-clamp(v.local.x,0.f,v.shape.x),v.local.y));
        float a=saturate(0.5+(v.shape.y-dist)/v.shape.w);
        if(v.shape.z>0) {
            float s=saturate(1-dist/v.shape.y);
            a=s*s*s*s;
        }
        return half4(half3(v.ink.rgb*(a*v.ink.a)),0);
    }
    vertex float4 skyVertex(uint id [[vertex_id]]) {
        return float4(id==1 ? 3.0f:-1.0f,id==2 ? 3.0f:-1.0f,0,1);
    }
    fragment half4 skyPixel(float4 p [[position]], texture2d<half,access::read> field [[texture(0)]]) {
        return field.read(uint2(p.xy));
    }
    """
    let device:MTLDevice
    let pipeline:MTLRenderPipelineState
    let skyPipeline:MTLRenderPipelineState
    let queue:MTLCommandQueue
    private init?() {
        guard let device=MTLCreateSystemDefaultDevice(),let queue=device.makeCommandQueue() else {return nil}
        self.device=device;self.queue=queue
        do {
            let library=try device.makeLibrary(source:Self.source,options:nil)
            let config=MTLRenderPipelineDescriptor()
            config.vertexFunction=library.makeFunction(name:"pulseVertex")
            config.fragmentFunction=library.makeFunction(name:"pulsePixel")
            let attachment=config.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled=true
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .one
            pipeline=try device.makeRenderPipelineState(descriptor:config)
            config.vertexFunction=library.makeFunction(name:"skyVertex")
            config.fragmentFunction=library.makeFunction(name:"skyPixel")
            attachment.isBlendingEnabled=false
            skyPipeline=try device.makeRenderPipelineState(descriptor:config)
        } catch {NSLog("Pulse renderer unavailable: %@",error.localizedDescription);return nil}
    }
    func encode(_ marks:[PulseMark],size:CGSize,texture:MTLTexture,buffer:inout MTLBuffer?,field:MTLTexture?=nil)->MTLCommandBuffer? {
        let pass=MTLRenderPassDescriptor()
        let target=pass.colorAttachments[0]!
        target.texture=texture
        target.loadAction = field == nil ? .clear:.dontCare
        target.storeAction = .store
        target.clearColor=MTLClearColor(red:0.012,green:0.027,blue:0.057,alpha:1)
        let length=MemoryLayout<PulseMark>.stride*marks.count
        guard length>0,let command=queue.makeCommandBuffer() else {return nil}
        if (buffer?.length ?? 0)<length {
            buffer=device.makeBuffer(length:length+length/4,options:.storageModeShared)
        }
        guard let data=buffer,let encoder=command.makeRenderCommandEncoder(descriptor:pass) else {return nil}
        marks.withUnsafeBytes {data.contents().copyMemory(from:$0.baseAddress!,byteCount:length)}
        var screen=SIMD4<Float>(Float(size.width),Float(size.height),Float(size.width)/Float(texture.width),0)
        if let field {
            encoder.setRenderPipelineState(skyPipeline)
            encoder.setFragmentTexture(field,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(data,offset:0,index:0)
        encoder.setVertexBytes(&screen,length:MemoryLayout<SIMD4<Float>>.size,index:1)
        encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:marks.count)
        encoder.endEncoding()
        return command
    }
}

final class PulseSky:NSView {
    override var isFlipped:Bool {true}
    var scene=PulseScene()
    private let metal=CAMetalLayer()
    // Render submissions share a single ordered command queue. Two slots
    // prevent the CPU from overwriting data that the GPU still reads.
    private var buffers=[MTLBuffer?](repeating:nil,count:2)
    private var slot=0
    private var field:MTLTexture?
    private var fieldSize=CGSize.zero
    private let ready=DispatchSemaphore(value:2)
    private var gpu:PulseGPU? {PulseGPU.shared}
    var accelerated:Bool {gpu != nil}
    // Metal owns the pixels. Don't allocate an empty full-size AppKit bitmap behind it.
    override var wantsUpdateLayer:Bool {accelerated}
    override func updateLayer() {}
    func releaseSurfaces() {
        field=nil
        buffers[0]=nil;buffers[1]=nil
    }
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.backgroundColor=rgb(0x03070F).cgColor
        #if !VERIFY
        if let gpu {
            metal.device=gpu.device
            metal.pixelFormat = .bgra8Unorm
            metal.maximumDrawableCount=3
            metal.allowsNextDrawableTimeout=true
            layer?.addSublayer(metal)
        }
        #endif
    }
    required init?(coder:NSCoder){fatalError()}
    #if VERIFY
    let rendered=CALayer()
    #endif
    // The star field is deterministic for each viewport. Render its many
    // overlapping glows once, then sample the exact pixels behind the scene.
    // The shared Metal command queue orders the initial pass before use.
    private func frameCommand(_ gpu:PulseGPU,_ target:MTLTexture)->MTLCommandBuffer? {
        if fieldSize != bounds.size || field?.width != target.width || field?.height != target.height {
            let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:target.width,height:target.height,mipmapped:false)
            desc.storageMode = .private
            desc.usage = [.renderTarget,.shaderRead]
            var initial:MTLBuffer?
            guard let texture=gpu.device.makeTexture(descriptor:desc),
                  let pass=gpu.encode(scene.field,size:bounds.size,texture:texture,buffer:&initial) else {return nil}
            pass.commit()
            field=texture;fieldSize=bounds.size
        }
        return gpu.encode(scene.marks,size:bounds.size,texture:target,buffer:&buffers[slot],field:field)
    }
    func present() {
        guard bounds.width>1,bounds.height>1 else {return}
        #if VERIFY
        if let image=capture() {
            if rendered.superlayer==nil {layer?.addSublayer(rendered)}
            CATransaction.begin();CATransaction.setDisableActions(true)
            rendered.frame=bounds
            rendered.contents=image
            CATransaction.commit()
            return
        }
        needsDisplay=true
        #else
        guard let gpu else {needsDisplay=true;return}
        guard ready.wait(timeout:.now()) == .success else {return}
        let scale=min(window?.backingScaleFactor ?? 1,sqrt(3_200_000/(bounds.width*bounds.height)))
        let size=CGSize(width:round(scale*bounds.width),height:round(scale*bounds.height))
        if metal.frame != bounds || metal.drawableSize != size {
            CATransaction.begin();CATransaction.setDisableActions(true)
            metal.frame=bounds;metal.drawableSize=size
            CATransaction.commit()
        }
        guard let drawable=metal.nextDrawable(),
              let command=frameCommand(gpu,drawable.texture) else {ready.signal();return}
        slot=1-slot
        command.addCompletedHandler{[ready] _ in ready.signal()}
        command.present(drawable)
        command.commit()
        #endif
    }
    #if VERIFY
    // CAMetalLayer content isn't included in CALayer.render(in:). Read the
    // same render pass into a fixture-only texture instead of capturing a desktop.
    private func capture()->CGImage? {
        guard let gpu else {return nil}
        let w=Int(bounds.width*2),h=Int(bounds.height*2)
        let desc=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:w,height:h,mipmapped:false)
        desc.storageMode = .shared;desc.usage = .renderTarget
        guard let tex=gpu.device.makeTexture(descriptor:desc),
              let command=frameCommand(gpu,tex) else {return nil}
        command.commit();command.waitUntilCompleted()
        guard command.status == .completed else {return nil}
        var data=Data(count:w*h*4)
        data.withUnsafeMutableBytes{raw in
            tex.getBytes(raw.baseAddress!,bytesPerRow:w*4,from:MTLRegionMake2D(0,0,w,h),mipmapLevel:0)
        }
        let info=CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:info,provider:CGDataProvider(data:data as CFData)!,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }
    #endif
    override func draw(_ dirtyRect:NSRect) {
        guard !accelerated,let cg=NSGraphicsContext.current?.cgContext else {return}
        cg.setBlendMode(.plusLighter)
        for m in [scene.field,scene.marks].joined() {
            let e=m.ends,c=m.ink
            let p=CGPoint(x:CGFloat(e.x),y:CGFloat(e.y)),w=CGFloat(m.width)
            let color=CGColor(red:CGFloat(c.x),green:CGFloat(c.y),blue:CGFloat(c.z),alpha:CGFloat(c.w))
            if m.glow>0 {
                let clear=color.copy(alpha:0)!
                let colors=[color,color.copy(alpha:CGFloat(c.w)*0.18)!,clear] as CFArray
                if let gradient=CGGradient(colorsSpace:nil,colors:colors,locations:[0,0.30,1]) {
                    cg.drawRadialGradient(gradient,startCenter:p,startRadius:0,endCenter:p,endRadius:w/2,options:[])
                }
            } else if e.x==e.z && e.y==e.w {
                cg.setFillColor(color)
                cg.fillEllipse(in:NSRect(x:p.x-w/2,y:p.y-w/2,width:w,height:w))
            } else {
                cg.setStrokeColor(color);cg.setLineWidth(w)
                cg.move(to:p);cg.addLine(to:CGPoint(x:CGFloat(e.z),y:CGFloat(e.w)));cg.strokePath()
            }
        }
    }
}
