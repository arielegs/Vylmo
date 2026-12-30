import AppKit
import Metal
import VideoToolbox

@MainActor
final class PlaybackTest {
    let software, sdr: Bool
    let input: URL?
    private var frames = 0
    private var samples = Set<UInt16>()
    private var patches = [Float]()
    private var stage = 0
    private let start = ProcessInfo.processInfo.systemUptime
    private var playbackStart: Double?
    private var checkpoints = [String:Double]()
    private var activity: NSObjectProtocol?
    private var change = ProcessInfo.processInfo.systemUptime
    private var saved = 0.0
    private var finished = false
    private var measurements: [String:Any] = [:]
    private var maxSync = 0.0
    private var wakePresent = 0
    private var frameAtWake = 0
    private var trackTest: Bool { input?.lastPathComponent == "HDR10.mkv" }
    private var expectedHDR: Bool { input?.lastPathComponent.hasPrefix("HDR10") == true }

    static func make() -> PlaybackTest? {
        CommandLine.arguments.contains("--self-test") ? PlaybackTest() : nil
    }
    init() {
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled],reason: "Video playback test")
        let args = CommandLine.arguments
        software = args.contains("--software")
        sdr = args.contains("--sdr")
        if let i = args.firstIndex(of: "--media"), i+1 < args.count {
            input = URL(fileURLWithPath: args[i+1])
        } else { input = nil }
    }

    func mark(_ milestone: String) {
        if checkpoints[milestone] == nil {
            let time = ProcessInfo.processInfo.systemUptime-start
            checkpoints[milestone] = time
            FileHandle.standardError.write(Data("\(milestone) \(time) s\n".utf8))
        }
    }

    // Sample the final drawable, after color conversion. Production never reads it back.
    func measure(_ cmd: MTLCommandBuffer, _ texture: MTLTexture) -> MTLBuffer? {
        if frames == 0 { mark("firstMetalCommand") }
        frames += 1
        guard frames % 10 == 0,
              let b = texture.device.makeBuffer(length: 5*256, options: .storageModeShared),
              let encoder = cmd.makeBlitCommandEncoder() else { return nil }
        let w = texture.width, h = texture.height
        let width = min(w,h*16/9), height = min(h,w*9/16)
        for i in 0..<5 {
            let x = i == 4 ? w/2 : (w-width)/2 + width*(2*i+1)/8
            let y = i == 4 ? h/2+height/6 : (h-height)/2 + height/8
            encoder.copy(from: texture,sourceSlice: 0, sourceLevel: 0,sourceOrigin: .init(x:x,y:y,z:0),
                         sourceSize: .init(width:1,height:1,depth:1),to:b,destinationOffset:i*256,
                         destinationBytesPerRow:256,destinationBytesPerImage:256)
        }
        encoder.endEncoding()
        return b
    }
    func record(_ b: MTLBuffer) {
        let p = b.contents().assumingMemoryBound(to: UInt16.self)
        samples.insert(p[512])
        patches = (0..<4).map { Float(Float16(bitPattern:p[$0*128])) }
    }

    func tick(_ m: PlayerModel) {
        guard !finished, let view = m.surface else { return }
        for key in ["hwdec-current","hwdec-interop","video-format","video-params/pixelformat",
                    "video-params/hw-pixelformat","video-params/gamma","video-params/primaries",
                    "width","height","audio-codec-name","current-ao","audio-pts","time-pos","frame-drop-count",
                    "decoder-frame-drop-count","mpv-version","file-format","estimated-vf-fps","avsync"] {
            measurements[key] = m.read(key)
        }
        measurements["wallSeconds"] = ProcessInfo.processInfo.systemUptime - start
        measurements["patches"] = patches
        measurements["edrLimit"] = view.edrLimit
        measurements["output"] = m.outputSummary
        measurements["presented"] = view.presented
        measurements["screenPotential"] = Double(view.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
        measurements["screenCurrent"] = Double(view.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
        let elapsed = ProcessInfo.processInfo.systemUptime - change
        if playbackStart == nil {
            playbackStart = ProcessInfo.processInfo.systemUptime
            mark("firstPoll")
            measurements["visibleAtFirstPoll"] = (view.window?.isVisible == true)
            measurements["keyAtFirstPoll"] = (view.window?.isKeyWindow == true)
        }
        if ProcessInfo.processInfo.systemUptime - (playbackStart ?? start) > 24 { fail("Timeout, stage \(stage)"); return }
        let t = m.position
        if stage == 0 && t > 0.6 && !m.paused {
            maxSync = max(maxSync,abs(Double(m.read("avsync")) ?? 0))
        }
        switch stage {
        case 0 where t >= (input == nil ? 1.5 : 3.2):
            measurements["startupSampleMaxAVSyncMs"] = maxSync*1000
            measurements["initialDrops"] = m.read("frame-drop-count")
            measurements["initialDecodeDrops"] = m.read("decoder-frame-drop-count")
            measurements["firstPatches"] = patches
            measurements["initialFPS"] = m.read("container-fps")
            saved = t
            m.pause(true)
            advance()
        case 1 where elapsed > 0.65 && m.paused:
            guard abs(t-saved)<0.4 else { fail("Pause"); return }
            measurements["pausedAt"] = t
            m.pause(false)
            if input == nil { stage = 6; return }
            if trackTest {
                measurements["tracks"] = m.tracks.map { $0.label }
                guard m.tracks.count == 4 else { fail("Track count"); return }
                m.select("sub",1)
            }
            advance()
        case 2 where elapsed > 0.55:
            if trackTest {
                measurements["srt"] = m.read("sub-text")
                guard m.read("sub-text").contains("Nederlands") else { fail("SRT"); return }
                m.select("audio",2)
                m.select("sub",2)
            }
            m.seek(4.6)
            advance()
        case 3 where elapsed > 0.7 && t > 4.65:
            measurements["afterSeek"] = t
            if trackTest {
                measurements["ass"] = m.read("sub-text")
                guard m.read("sub-text").contains("English"), m.read("audio-codec-name") == "ac3"
                else { fail("ASS / AC-3"); return }
            }
            saved = t
            wakePresent = view.presented
            frameAtWake = frames
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification,object:nil)
            advance()
        case 4 where elapsed > 0.5:
            guard m.paused && abs(t-saved)<0.4 else { fail("Simulated sleep"); return }
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidWakeNotification,object:nil)
            advance()
        case 5 where elapsed > 1.55 && !m.paused && t > saved+0.4:
            guard t < saved+2.5, view.presented > wakePresent+7, frames > frameAtWake+7
            else { fail("Wake timing"); return }
            if trackTest {
                guard m.audioID == 2, m.subtitleID == 2, m.read("sub-text").contains("English")
                else { fail("Wake tracks"); return }
            }
            measurements["simulatedWake"] = true
            measurements["resumePosition"] = t
            advance()
        case 6 where t >= 4 && !m.paused:
            let codec = input == nil ? "h264" : (expectedHDR ? "hevc" : "av1")
            let type = codec == "hevc" ? kCMVideoCodecType_HEVC : (codec == "av1" ? kCMVideoCodecType_AV1 : kCMVideoCodecType_H264)
            measurements["hardwareCapability"] = VTIsHardwareDecodeSupported(type)
            guard m.decoder == (software ? "no" : "videotoolbox"), m.read("video-format") == codec,
                  m.read("width") == (input == nil ? "1920" : "3840"),
                  m.read("height") == (input == nil ? "1080" : "2160"),
                  samples.count > 3, frames >= 60, view.presented >= 50
            else { fail("Decoder, dimensions or moving frames"); return }
            guard m.read("audio-codec-name") == (trackTest ? "ac3" : "aac"),
                  m.read("current-ao") == "coreaudio", (Double(m.read("audio-pts")) ?? 0) > 3
            else { fail("Audio"); return }
            if expectedHDR {
                guard m.hdr, m.read("video-params/gamma") == "pq", m.read("video-params/primaries") == "bt.2020",
                      patches.count == 4, zip(patches,patches.dropFirst()).allSatisfy({ $0 < $1 }),
                      abs(patches[0]-0.049)<0.015,abs(patches[1]-0.493)<0.055
                else { fail("PQ / levels"); return }
                guard view.edrLimit > 1 ? patches[3] > 1 : patches[3] <= 1.001 else { fail("Range"); return }
            }
            finish("PASS")
        default: break
        }
    }
    private func advance() { stage += 1; change = ProcessInfo.processInfo.systemUptime }
    func fail(_ message: String) { finish("FAIL " + message) }
    private func finish(_ result: String) {
        guard !finished else { return }
        finished = true
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        measurements["timingSeconds"] = checkpoints
        measurements["result"] = result
        measurements["framesRendered"] = frames
        measurements["distinctPixelSamples"] = samples.count
        measurements["softwareRequested"] = software
        if let data = try? JSONSerialization.data(withJSONObject: measurements,options:[.prettyPrinted,.sortedKeys]) {
            FileHandle.standardOutput.write(data + Data([10]))
        }
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}
