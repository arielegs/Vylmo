import AppKit

@main struct OpenMedia {
    @MainActor static func main() async {
        do { try await run() }
        catch { print("FAIL", error); exit(1) }
    }
    @MainActor static func run() async throws {
        let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true).standardizedFileURL
        let app = folder.appendingPathComponent("Vylmo.app")
        let id = Bundle(url:app)!.bundleIdentifier!
        guard id.hasPrefix("com.arielegs.vylmo.open-test.") else { throw CocoaError(.fileReadNoPermission) }
        let ws = NSWorkspace.shared
        var instance: NSRunningApplication?
        defer {
            if let instance, instance.bundleIdentifier == id { instance.terminate() }
        }
        let media = ["HDR10.mkv","Audio test.mp3","Film café.MP4","Audio test.flac","Audio test.m4a","Audio test.wav","Audio test.opus","Audio test.ogg","Film.webm","Film.mov"]
        for (i,name) in media.enumerated() {
            let url = folder.appendingPathComponent(name)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            let opened = try await ws.open([url],withApplicationAt:app,configuration:config)
            guard opened.bundleIdentifier == id else { throw CocoaError(.executableLoad) }
            if let old = instance, old.processIdentifier != opened.processIdentifier { throw CocoaError(.executableLoad) }
            instance = opened
            var ok = false
            for _ in 0..<90 {
                try await Task.sleep(nanoseconds:100_000_000)
                CFPreferencesAppSynchronize(id as CFString)
                let recent = CFPreferencesCopyAppValue("recent" as CFString,id as CFString) as? [String]
                if recent?.first == url.path, !opened.isTerminated {
                    ok = true
                    break
                }
            }
            guard ok else { print("FAIL opening",name); throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(nanoseconds:1_500_000_000)
            print("OPEN",i == 0 ? "launch" : "reuse",name,"foreground:",opened.isActive)
        }
        instance?.terminate()
        for _ in 0..<40 where instance?.isTerminated == false { try await Task.sleep(nanoseconds:100_000_000) }
        try await Task.sleep(nanoseconds:400_000_000)
        CFPreferencesAppSynchronize(id as CFString)
        for file in media {
            let path = folder.appendingPathComponent(file).path
            let time = CFPreferencesCopyAppValue(("time."+path) as CFString,id as CFString) as? Double ?? 0
            print(file,time)
            guard time > 0 else { throw CocoaError(.fileReadCorruptFile) }
        }
        UserDefaults.standard.removePersistentDomain(forName:id)
        print("PASS")
    }
}
