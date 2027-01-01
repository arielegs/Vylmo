import AppKit
import QuartzCore

@MainActor
enum FullscreenProbe {
    static var times = [Double]()
    static var allocations = 0

    static func run() async {
        guard let demo = PlayerModel.demo else { exit(1) }
        if !ProcessInfo.processInfo.arguments.contains("--restart") { _ = PlayerModel.shared.receive(demo) }
        let player = PlayerModel.shared
        for _ in 0..<80 where player.position < 0.6 { try? await Task.sleep(for:.milliseconds(100)) }
        guard let view = player.surface, let window = view.window else { exit(1) }
        player.muted = true
        let original = window.frame
        for hdr in [false,true] {
            if hdr { player.open(URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("HDR10.mkv")) }
            for _ in 0..<50 where player.position < 0.6 || player.hdr != hdr { try? await Task.sleep(for:.milliseconds(100)) }
            for enter in [true,false] {
                times.removeAll()
                allocations = 0
                let pos = player.position
                let start = CACurrentMediaTime()
                window.toggleFullScreen(nil)
                for _ in 0..<60 where player.fullscreen != enter { try? await Task.sleep(for:.milliseconds(100)) }
                try? await Task.sleep(for:.milliseconds(700))
                let stamps = [start]+times.filter { $0 > start }.sorted()
                let gap = zip(stamps,stamps.dropFirst()).map { $1-$0 }.max() ?? 0
                print(hdr ? "HDR":"SDR",enter ? "enter":"exit","frames",times.count,"buffer changes",allocations,"max gap ms",Int(gap*1000),"elapsed",CACurrentMediaTime()-start)
                print("state",player.fullscreen,player.hdr,pos,player.position,player.error ?? "-",window.frame)
                guard player.fullscreen == enter, player.position > pos, times.count > 5, player.error == nil,
                      player.hdr == hdr else { exit(1) }
            }
        }
        guard window.frame == original else { exit(1) }
        print("PASS")
        NSApp.terminate(nil)
    }
}
