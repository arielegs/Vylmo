import AppKit
import ScreenCaptureKit

// Compiled into a separate test bundle by scripts/test-ui.sh.
@MainActor
enum UIProbe {
    static var failed = false
    static func check(_ condition: Bool, _ name: String) {
        print((condition ? "PASS " : "FAIL ") + name)
        failed = failed || !condition
    }
    static func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func key(_ w: NSWindow, _ text: String, _ code: UInt16,
                    _ flags: NSEvent.ModifierFlags = []) {
        for kind in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags,
                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil,
                                        characters: text, charactersIgnoringModifiers: text,
                                        isARepeat: false, keyCode: code) {
                NSApp.sendEvent(e)
            }
        }
    }

    static func click(_ window: NSWindow, at point: NSPoint) {
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [],
                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                     context: nil, eventNumber: 1, clickCount: 1, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    static func capture(_ w: NSWindow, _ file: String) async {
        do {
            let mine = try await SCShareableContent.currentProcess
            guard let window = mine.windows.first(where: { $0.windowID == w.windowNumber }),
                  let output = ProcessInfo.processInfo.environment["PLAYER_RESULTS"] else {
                print("No player window for image")
                return
            }
            let config = SCStreamConfiguration()
            config.width = Int(w.frame.width)
            config.height = Int(w.frame.height)
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let shot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let rep = NSBitmapImageRep(cgImage: shot)
            try rep.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: output).appendingPathComponent(file))
            print("Captured " + file)
        } catch { print("Snapshot unavailable: \(error.localizedDescription)") }
    }

    static func run() async {
        guard let demo = PlayerModel.demo else { exit(1) }
        if !ProcessInfo.processInfo.arguments.contains("--restart") { _ = PlayerModel.shared.receive(demo) }
        let player = PlayerModel.shared
        defer {
            print(failed ? "RESULT FAIL" : "RESULT PASS")
            NSApp.terminate(nil)
        }
        for _ in 0..<80 {
            if player.position > 0.6 { break }
            await wait(100)
        }
        guard let surface = player.surface, let window = surface.window else {
            check(false, "Window"); return
        }
        await wait(300)
        func centered(_ panel: NSWindow) -> Bool {
            guard let area = panel.screen?.visibleFrame else { return false }
            print("Panel",panel.frame,area)
            return abs(panel.frame.midX-area.midX) <= 1 && abs(panel.frame.midY-area.midY) <= 1
        }
        check(centered(window),"Main window centered")
        check(window.isVisible && window.isKeyWindow && NSApp.isActive, "Window opens in front without a click")
        check(player.decoder == "videotoolbox" && player.position > 0, "Demo with VideoToolbox")
        await capture(window, "venster.png")
        key(window, " ", 49)
        await wait(450)
        let at = player.position
        await wait(400)
        check(player.paused && player.position == at, "Space pauses playback")
        key(window, " ", 49)
        await wait(600)
        check(!player.paused && player.position > at, "Space resumes playback")
        let middle = NSPoint(x: surface.bounds.midX, y: surface.bounds.midY)
        click(window, at: surface.convert(middle, to: nil))
        await wait(Int(NSEvent.doubleClickInterval*1000)+350)
        check(player.paused, "Mouse click in video pauses")
        let frame = surface.convert(surface.bounds, to: nil)
        let buttonCenter = NSPoint(x: frame.minX + 35, y: frame.minY / 2)
        click(window, at: buttonCenter)
        await wait(650)
        check(!player.paused && player.position > at, "Native play button resumes")
        if player.paused { player.pause(false) }
        let initialWidth = surface.bounds.width
        let selector = #selector(PlayerModel.toggleSidebar)
        NSApp.sendAction(selector, to: player, from: nil)
        await wait(800)
        check(abs(surface.bounds.width - initialWidth) > 100, "Toggle sidebar")
        NSApp.sendAction(selector, to: player, from: nil)
        await wait(800)
        check(abs(surface.bounds.width - initialWidth) < 3, "Restore sidebar")
        let oldFrame = window.frame
        window.setContentSize(NSSize(width: 780, height: 465))
        await wait(600)
        await capture(window, "compact.png")
        check(surface.bounds.width > 300 && surface.bounds.height > 200 && !player.paused, "Resize")
        window.setFrame(oldFrame, display: true)
        await wait(300)
        func hasMenu(_ title:String) -> Bool { NSApp.mainMenu?.item(withTitle:title) != nil }
        check(hasMenu("File") && Preferences.shared.language == "en","English by default")
        key(window,",",43,.command)
        await wait(450)
        let settings = NSApp.windows.first { $0.title == "Settings" && $0.isVisible }
        check(settings != nil,"Settings via Command-comma")
        if let settings {
            check(centered(settings),"Settings centered")
            settings.setFrameOrigin(.zero)
            settings.close()
            (NSApp.delegate as? LocalPlayerApp)?.showSettings()
            check(centered(settings),"Settings centered on reopen")
        }
        Preferences.shared.language = "nl"
        await wait(350)
        check(hasMenu("Archief") && settings?.title == "Instellingen" && UserDefaults.standard.string(forKey:"language") == "nl","Dutch interface and saved preference")
        Preferences.shared.language = "en"
        await wait(300)
        check(hasMenu("File") && settings?.title == "Settings","Switch back to English")
        settings?.close()
        window.makeKeyAndOrderFront(nil)
        await wait(300)
        key(window,"m",46)
        check(player.read("mute") == "yes","Mute shortcut")
        player.volume = 115
        player.speed = 1.5
        check(Double(player.read("speed")) == 1.5 && Double(player.read("volume")) == 115 && !player.muted,"Speed and volume")
        player.volume = 75
        player.speed = 1
        key(window,"k",40)
        await wait(400)
        let pos = player.position
        key(window,"j",38)
        check((player.skipFeedback ?? 0) < 0,"Backward feedback")
        await wait(550)
        check(player.paused && abs(player.position-max(0,pos-5)) < 0.3,"K and J shortcuts")
        key(window,"l",37)
        check(player.skipFeedback == 5,"Forward feedback")
        await wait(550)
        check(abs(player.position-max(5,pos)) < 0.35,"L shortcut")
        await wait(400)
        check(player.skipFeedback == nil,"Skip feedback fades")
        Preferences.shared.skipSeconds = 15
        check(UserDefaults.standard.integer(forKey:"skipSeconds") == 15,"Save skip interval")
        Preferences.shared.skipSeconds = 5
        key(window,"k",40)
        func testOpen(_ label:String) async {
            NSApp.activate(ignoringOtherApps:true)
            window.makeKeyAndOrderFront(nil)
            await wait(600)
            key(window, "o", 31, .command)
            for _ in 0..<25 where window.attachedSheet == nil { await wait(100) }
            let panel = player.openPanel
            check(panel != nil && window.attachedSheet === panel,label)
            panel?.cancel(nil)
            await wait(700)
            check(window.attachedSheet == nil && player.file == PlayerModel.demo, "Cancel keeps current video")
        }
        await testOpen("Command-O opens native panel")
        let next = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Tweede clip.mp4")
        check(!player.receive(URL(string:"https://example.org/test.mp4")!),"Reject remote URL")
        check(player.receive(next),"Accept local video")
        await wait(1400)
        check(player.file == next && player.read("path") == next.path && player.position > 0
            && player.decoder == "videotoolbox", "Play second local file via model")
        await capture(window, "tweede.png")
        let hdr = next.deletingLastPathComponent().appendingPathComponent("HDR10.mkv")
        player.open(hdr)
        for _ in 0..<60 {
            if player.hdr && player.tracks.count == 4 && player.position > 0.6 { break }
            await wait(100)
        }
        check(player.hdr && player.tracks.count == 4, "Switch SDR to HDR with tracks")
        window.makeKeyAndOrderFront(nil)
        await wait(350)
        let wasOn = player.subtitleID > 0
        key(window,"c",8)
        for _ in 0..<20 where (player.subtitleID > 0) == wasOn { await wait(100) }
        check((player.subtitleID > 0) != wasOn,"C toggles subtitles")
        player.select("sub",1)
        await wait(600)
        player.select("audio",2)
        await wait(400)
        player.open(next)
        await wait(800)
        player.open(hdr)
        await wait(1900)
        check(player.audioID == 2 && player.subtitleID == 1,"Restore track choices")
        await capture(window,"hdr-window.png")
        player.pause(true)
        await wait(400)
        let before = player.position
        player.forceSDR = true
        await wait(450)
        check(surface.edrLimit == 1 && player.paused,"Switch to SDR while paused")
        player.sleep()
        player.wake()
        await wait(1400)
        check(player.paused && abs(player.position-before)<0.3 && player.subtitleID == 1,
              "Paused wake preserves position and subtitle")
        player.forceSDR = false
        player.open(demo)
        await wait(2100)
        check(!player.hdr && !surface.wantsEDR && !player.paused && player.position > 0,
              "Switch HDR to SDR demo")
        await capture(window,"after-hdr.png")
        let entered = Task { @MainActor in
            for await _ in NotificationCenter.default.notifications(named:NSWindow.didEnterFullScreenNotification,object:window) { return }
        }
        await wait(100)
        key(window,"f",3)
        await entered.value
        await wait(500)
        check(window.styleMask.contains(.fullScreen),"Full screen")
        let shownFrame = surface.convert(surface.bounds,to:nil)
        check(shownFrame.minX < 3 && Preferences.shared.hideSidebarInFullscreen,"Hide sidebar by default")
        await capture(window,"fullscreen-shown.png")
        await wait(3400)
        let idleFrame = surface.convert(surface.bounds,to:nil)
        print("Video frames",shownFrame,idleFrame,"toolbar",window.toolbar?.isVisible as Any)
        check(player.hiddenControls && window.toolbar?.isVisible != true && window.titleVisibility == .hidden
              && idleFrame == shownFrame && surface.bounds.height > 0,"Full screen hides both bars without resizing video")
        await capture(window,"fullscreen-idle.png")
        if let move = NSEvent.mouseEvent(with:.mouseMoved,location: NSPoint(x:idleFrame.midX,y:idleFrame.midY),
            modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
            context:nil,eventNumber:1,clickCount:0,pressure:0) { window.sendEvent(move) }
        await wait(600)
        check(!player.hiddenControls && player.fullscreen
              && surface.convert(surface.bounds,to:nil) == shownFrame,"Mouse movement restores both bars")
        await capture(window,"fullscreen-restored.png")
        if window.styleMask.contains(.fullScreen) { key(window,"f",3); await wait(1400) }
        for _ in 0..<30 where !window.isKeyWindow || window.styleMask.contains(.fullScreen) { await wait(100) }
        for _ in 0..<40 where player.fullscreen || window.toolbar?.isVisible != true { await wait(100) }
        print("Exit state",player.fullscreen,window.styleMask.contains(.fullScreen),window.toolbar?.isVisible as Any,window.titleVisibility.rawValue)
        await capture(window,"window-restored.png")
        check(!player.fullscreen && !window.styleMask.contains(.fullScreen) && window.toolbar?.isVisible == true,"Exit full screen and restore toolbar")
        await wait(400)
        check(surface.convert(surface.bounds,to:nil).minX > 100,"Restore sidebar after full screen")
        await testOpen("Command-O after full screen")
        Preferences.shared.hideSidebarInFullscreen = false
        window.toggleFullScreen(nil)
        for _ in 0..<40 where !player.fullscreen { await wait(100) }
        await wait(500)
        check(player.fullscreen && surface.convert(surface.bounds,to:nil).minX > 100,"Keep sidebar when disabled")
        window.toggleFullScreen(nil)
        for _ in 0..<40 where player.fullscreen { await wait(100) }
    }
}
