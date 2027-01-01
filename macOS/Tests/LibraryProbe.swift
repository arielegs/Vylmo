import AppKit

@MainActor
enum LibraryProbe {
    static func check(_ ok: Bool,_ title: String) {
        print((ok ? "PASS " : "FAIL ") + title)
        if !ok { exit(1) }
    }
    static func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<70 {
            if condition() { return true }
            try? await Task.sleep(for:.milliseconds(100))
        }
        return false
    }

    static func run() async {
        guard let demo = PlayerModel.demo else { exit(1) }
        if !ProcessInfo.processInfo.arguments.contains("--restart") { _ = PlayerModel.shared.receive(demo) }
        let p = PlayerModel.shared, l = p.library
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Series",isDirectory:true)
        let a = root.appendingPathComponent("A/Deel 2.mp4")
        let b = root.appendingPathComponent("A/Deel 10.mp4")
        let c = root.appendingPathComponent("B/Deel 2.mp4")
        if ProcessInfo.processInfo.arguments.contains("--restart") {
            check(await wait { p.file == c && p.paused && p.position > 1 && l.videos.count == 3 }, "Restart paused with saved file, position and folder")
            check(!l.autoplay && l.resume,"Preferences retained")
            NSApp.terminate(nil)
            return
        }
        check(await wait { p.position > 0.3 }, "Launch")
        l.select(root.appendingPathComponent("Offline"))
        check(await wait { l.root == nil && l.message.isEmpty && l.videos.isEmpty }, "Missing folder")
        l.select(root)
        check(await wait { l.videos == [a,b,c] }, "Recursive natural sorting and duplicate names")
        do {
            try JSONEncoder().encode(["video_directory":root.path]).write(to:root.appendingPathComponent("config.json"))
            let data = try JSONEncoder().encode(["A/Deel 2.mp4":2.0])
            let url = root.appendingPathComponent("progress.json")
            try data.write(to:url)
            let n = try l.importHistory(from:root)
            let after = try Data(contentsOf:url)
            check(n == 1 && data == after && l.progress(c) == 0,"Import read-only and path isolation")
            let extra = root.appendingPathComponent("Extra.MP4")
            try FileManager.default.copyItem(at:a,to:extra)
            check(await wait { l.videos.count == 4 },"Automatic refresh")
            try FileManager.default.removeItem(at:extra)
            l.refresh()
            check(await wait { l.videos.count == 3 },"Removal")
        } catch { print(error); exit(1) }
        p.open(b)
        p.open(c)
        p.open(a)
        check(await wait { p.file == a && p.position >= 1.95 && p.position < 3 && p.duration > 3 }, "Fast switching and resume")
        p.step(1)
        check(await wait { p.file == b && p.position > 0.3 }, "Next")
        p.step(-1)
        check(await wait { p.file == a && p.position > 2 }, "Previous and resume")
        p.seek(p.duration-0.6)
        check(await wait { p.file == b && p.position > 0.2 && l.progress(a) == 0 }, "Autoplay and reset completed video")
        l.autoplay = false
        p.open(c)
        check(await wait { p.position > 1.25 }, "Independent playback")
        check(l.neighbor(c,1) == nil,"No wraparound")
        NSApp.terminate(nil)
    }
}
