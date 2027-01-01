import SwiftUI
import Metal
import QuartzCore
import IOSurface
import MPVBridge

struct VideoSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> VideoView { VideoView() }
    func updateNSView(_ view: VideoView, context: Context) {}
}

// The CLT do not include the offline Metal toolchain. Compile this small kernel
// with the driver's public runtime API. The layer always receives linear RGB.
private let outputKernel = """
#include <metal_stdlib>
using namespace metal;
kernel void displayVideo(texture2d<float, access::read> src [[texture(0)]],
                         texture2d<float, access::write> dst [[texture(1)]],
                         constant float &limit [[buffer(0)]], uint2 xy [[thread_position_in_grid]]) {
    if (xy.x >= dst.get_width() || xy.y >= dst.get_height()) return;
    float3 c = saturate(src.read(xy).rgb);
    if (limit == 0) {
        c = select(c/12.92f, pow((c+0.055f)/1.055f,float3(2.4f)), c>0.04045f);
    } else {
        // ST 2084 EOTF. 203 cd/m² is diffuse white (EDR 1.0).
        float3 x = pow(c,float3(32.f/2523.f));
        float3 rgb = pow(max(x-3424.f/4096.f,0.f)/(2413.f/128.f-2392.f/128.f*x),
                         float3(16384.f/2610.f)) * (10000.f/203.f);
        // Linear Rec.2020 to extended linear sRGB, D65. Preserve negative components.
        c = float3(dot(rgb,float3(1.660491f,-0.587641f,-0.072850f)),
                   dot(rgb,float3(-0.124550f,1.132900f,-0.008350f)),
                   dot(rgb,float3(-0.018151f,-0.100579f,1.118730f)));
        float peak = max(c.r,max(c.g,c.b));
        float knee = 0.65f*limit;
        if (peak > knee) {
            float span=limit-knee;
            c *= (knee + span*(peak-knee)/(peak-knee+span)) / peak;
        }
    }
    dst.write(float4(c,1.f),xy);
}
"""

private final class SharedFrame {
    let image: IOSurface
    let texture: MTLTexture
    let fbo: UInt32
    var glTexture: UInt32 = 0
    var pending: MTLCommandBuffer?

    init?(_ device: MTLDevice, _ w: Int, _ h: Int) {
        let row = ((w*8+255)/256)*256
        guard let surface = IOSurface(properties: [.width: w, .height: h, .bytesPerRow: row,
                         .bytesPerElement: 8, .pixelFormat: kCVPixelFormatType_64RGBAHalf]) else { return nil }
        image = surface
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h,
                                                         mipmapped: false)
        d.storageMode = .shared
        d.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: d, iosurface: surface, plane: 0) else { return nil }
        texture = tex
        fbo = video_target(Unmanaged.passUnretained(surface).toOpaque(),Int32(w),Int32(h),&glTexture)
        if fbo == 0 { return nil }
    }

    func encode(_ core: OpaquePointer, _ output: CAMetalLayer, _ queue: MTLCommandQueue?,
                _ pipeline: MTLComputePipelineState, _ headroom: Float) throws -> (MTLCommandBuffer,CAMetalDrawable)? {
        let w = texture.width, h = texture.height
        pending?.waitUntilCompleted()
        guard player_draw(core,fbo,Int32(w),Int32(h)) >= 0 else { throw VideoView.VideoError.render }
        guard let drawable = output.nextDrawable(), let cmd = queue?.makeCommandBuffer(),
              let encoder = cmd.makeComputeCommandEncoder() else { return nil }
        var limit = headroom
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(texture, index: 0)
        encoder.setTexture(drawable.texture, index: 1)
        encoder.setBytes(&limit, length: 4, index: 0)
        encoder.dispatchThreads(.init(width: w, height: h, depth: 1),
                                threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
        encoder.endEncoding()
        return (cmd,drawable)
    }

    func present(_ cmd: MTLCommandBuffer, _ drawable: CAMetalDrawable, view: VideoView) {
        drawable.addPresentedHandler { [weak view] _ in
            DispatchQueue.main.async { view?.presented += 1 }
        }
        cmd.present(drawable)
        pending = cmd
        cmd.commit()
    }

    func releaseGL() {
        pending?.waitUntilCompleted()
        free_target(fbo,glTexture)
    }
}

final class VideoView: NSView {
    private let output = CAMetalLayer()
    private var queue: MTLCommandQueue?
    private var pipeline: MTLComputePipelineState?
    private(set) var openGLContext: NSOpenGLContext?
    private var frames = [SharedFrame]()
    private var index = 0
    private var started = false
    private var lastSize = CGSize.zero
    fileprivate(set) var presented = 0
    private let transitionQueue = DispatchQueue(label:"Vylmo.fullscreen",qos:.userInteractive)
    private var transitionTimer: DispatchSourceTimer?
    var transitioning: Bool { transitionTimer != nil }
    private var redrawQueued = false
    private(set) var edrLimit: Float = 0
    var screen: NSScreen? { window?.screen }
    var wantsEDR: Bool { output.wantsExtendedDynamicRangeContent }
    var size: CGSize { convertToBacking(bounds).size }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 450))
        wantsLayer = true
        output.pixelFormat = .rgba16Float
        output.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        output.framebufferOnly = false
        output.isOpaque = true
        output.actions = ["bounds": NSNull(), "position": NSNull(), "contents": NSNull()]
        layer?.addSublayer(output)
        setAccessibilityLabel(tr("Video","Videobeeld"))
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !started else { return }
        started = true
        DispatchQueue.main.async { [weak self] in self?.start() }
    }

    private func start() {
        PlayerModel.shared.test?.mark("view")
        let attrs: [NSOpenGLPixelFormatAttribute] = [
            UInt32(NSOpenGLPFAOpenGLProfile), UInt32(NSOpenGLProfileVersion3_2Core),
            UInt32(NSOpenGLPFAAccelerated), 0
        ]
        let p = PlayerModel.shared
        guard let format = NSOpenGLPixelFormat(attributes: attrs),
              let gl = NSOpenGLContext(format: format, share: nil),
              let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue()
        else { p.error = tr("No compatible video context","Geen geschikte videocontext"); p.test?.fail("No context"); return }
        output.device = device
        queue = commands
        do {
            let library = try device.makeLibrary(source: outputKernel, options: nil)
            guard let fn = library.makeFunction(name: "displayVideo") else { throw CocoaError(.coderInvalidValue) }
            pipeline = try device.makeComputePipelineState(function: fn)
        } catch { p.error = error.localizedDescription; p.test?.fail(error.localizedDescription); return }
        openGLContext = gl
        gl.makeCurrentContext()
        p.test?.mark("metal")
        p.attach(self)
    }

    override func layout() {
        super.layout()
        output.frame = bounds
        if size != lastSize {
            lastSize = size
            redraw()
        }
    }

    func redraw() {
        guard !transitioning, !redrawQueued else { return }
        redrawQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.redrawQueued = false
            PlayerModel.shared.render(force:true)
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        redraw()
    }

    // AppKit can block the main queue during a Space change. Hand the GL context
    // and existing surfaces to one serial queue until the window settles.
    func beginTransition(_ core: OpaquePointer) {
        guard !transitioning, let gl = openGLContext, let pipeline, let queue,
              frames.count == 2 else { return }
        let buffers = frames, layer = output, limit = edrLimit
        let timer = DispatchSource.makeTimerSource(queue:transitionQueue)
        transitionTimer = timer
        layer.contentsGravity = .resizeAspect
        NSOpenGLContext.clearCurrentContext()
        var next = index
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            gl.makeCurrentContext()
            defer { NSOpenGLContext.clearCurrentContext() }
            guard player_update(core) != 0 else { return }
            let frame = buffers[next % buffers.count]
            next += 1
            if let (cmd,drawable) = try? frame.encode(core,layer,queue,pipeline,limit) {
                frame.present(cmd,drawable,view:self)
            }
        }
        timer.schedule(deadline:.now(),repeating:.milliseconds(8),leeway:.milliseconds(1))
        timer.resume()
    }

    func endTransition() {
        guard let timer = transitionTimer else { return }
        timer.cancel()
        // No GL access on the main thread until the last worker draw finishes.
        transitionQueue.sync {}
        transitionTimer = nil
        output.contentsGravity = .resize
        window?.contentView?.layoutSubtreeIfNeeded()
        redraw()
    }

    func discardFrames() {
        endTransition()
        openGLContext?.makeCurrentContext()
        frames.forEach { $0.releaseGL() }
        frames = []
    }

    func configure(hdr: Bool, forceSDR: Bool) {
        let supported = (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1
        let wanted = hdr && supported && !forceSDR
        if wantsEDR != wanted { output.wantsExtendedDynamicRangeContent = wanted }
    }

    func drawFrame(_ core: OpaquePointer, hdr: Bool, probe: PlaybackTest?) throws {
        let w = Int(size.width.rounded()), h = Int(size.height.rounded())
        guard w > 64, h > 32, let device = output.device, let pipeline else { return }
        if frames.first?.texture.width != w || frames.first?.texture.height != h {
            discardFrames()
            output.drawableSize = CGSize(width: w, height: h)
            for _ in 0..<2 {
                guard let frame = SharedFrame(device,w,h) else { throw VideoError.buffer }
                frames.append(frame)
            }
        }
        let frame = frames[index % frames.count]
        index += 1
        edrLimit = hdr ? (wantsEDR ? max(1,Float(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)) : 1) : 0
        guard let (cmd,drawable) = try frame.encode(core,output,queue,pipeline,edrLimit) else { return }
        let sample = probe?.measure(cmd, drawable.texture)
        frame.present(cmd,drawable,view:self)
        if let sample {
            cmd.waitUntilCompleted()
            probe?.record(sample)
        }
    }

    enum VideoError: String, LocalizedError {
        case buffer
        case render
        var errorDescription: String? { tr("Unable to render video","Kan video niet weergeven") }
    }
    private var click: DispatchWorkItem?
    override func mouseDown(with event: NSEvent) {
        click?.cancel()
        if event.clickCount == 2 { window?.toggleFullScreen(nil); return }
        let work = DispatchWorkItem { PlayerModel.shared.toggle() }
        click = work
        DispatchQueue.main.asyncAfter(deadline:.now()+NSEvent.doubleClickInterval,execute:work)
    }
}
