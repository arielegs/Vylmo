import AppKit
import SwiftUI
import Combine

// AppKit's list normally consumes the plain space key. Scope the shortcut
// to the player window and leave text input, buttons and sheets alone.
final class PlaybackWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if [.mouseMoved,.leftMouseDown].contains(event.type) { PlayerModel.shared.activity() }
        super.sendEvent(event)
    }

    func handleShortcut(_ event:NSEvent) -> Bool {
        let player = PlayerModel.shared
        player.activity()
        if event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
           event.charactersIgnoringModifiers == "o", attachedSheet == nil {
            if !event.isARepeat { player.choose() }
            return true
        }
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty,
           attachedSheet == nil, !(firstResponder is NSTextView) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case " " where !(firstResponder is NSButton), "k":
                if !event.isARepeat { player.toggle() }
            case "m": if !event.isARepeat { player.muted.toggle() }
            case "c": if !event.isARepeat { player.captions() }
            case "f": if !event.isARepeat { toggleFullScreen(nil) }
            case "j", "\u{f702}": player.skip(-1)
            case "l", "\u{f703}": player.skip(1)
            default: return false
            }
            return true
        }
        return false
    }
}

@main
@MainActor
final class LocalPlayerApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settings: NSWindow?
    private var window: NSWindow?
    private var titleBinding: AnyCancellable?
    private let player = PlayerModel.shared

    static func main() {
        let language = UserDefaults.standard.string(forKey:"language") ?? "en"
        UserDefaults.standard.setVolatileDomain(["AppleLanguages":[language]],forName:UserDefaults.argumentDomain)
        let app = NSApplication.shared
        let delegate = LocalPlayerApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        player.test?.mark("launched")
        Preferences.shared.apply()
        installMenus()
        let content = NSHostingController(rootView: PlayerWindow(player: player, library: player.library))
        let main = PlaybackWindow(contentViewController: content)
        window = main
        main.delegate = self
        main.acceptsMouseMovedEvents = true
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak main] event in
            if let main, event.window === main, main.handleShortcut(event) { return nil }
            return event
        }
        main.isReleasedWhenClosed = false
        main.isRestorable = false
        main.styleMask = [.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView]
        main.toolbarStyle = .unified
        main.setContentSize(NSSize(width: 1080,height: 600))
        main.contentMinSize = NSSize(width: 720,height: 420)
        center(main, on: NSScreen.main)
        titleBinding = player.$file.sink { [weak main] url in
            main?.title = PlayerModel.title(url)
        }
        main.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        player.test?.mark("activated")
    }

    private func center(_ panel: NSWindow, on screen: NSScreen?) {
        guard let area = screen?.visibleFrame else { return }
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.setFrameOrigin(NSPoint(x: (area.midX - panel.frame.width / 2).rounded(),
                                     y: (area.midY - panel.frame.height / 2).rounded()))
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let window, !window.isVisible || window.isMiniaturized, !player.fullscreen {
            center(window, on: window.screen ?? NSScreen.main)
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { player.shutdown() }

    func application(_ application:NSApplication, open urls:[URL]) {
        if let first = urls.first, player.receive(first) {
            window?.deminiaturize(nil)
            window?.makeKeyAndOrderFront(nil)
        }
    }

    // Keep the live Metal layer in the native full-screen Space animation.
    private var windowedFrame: NSRect?
    func customWindowsToEnterFullScreen(for window: NSWindow) -> [NSWindow]? {
        windowedFrame = window.frame
        return [window]
    }
    func customWindowsToExitFullScreen(for window: NSWindow) -> [NSWindow]? {
        windowedFrame == nil ? nil : [window]
    }
    func window(_ window: NSWindow, startCustomAnimationToEnterFullScreenWithDuration duration: TimeInterval) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        window.styleMask.insert(.fullScreen)
        animate(window, to: screen.frame, duration: duration)
    }
    func window(_ window: NSWindow, startCustomAnimationToExitFullScreenWithDuration duration: TimeInterval) {
        window.styleMask.remove(.fullScreen)
        if let frame = windowedFrame { animate(window, to: frame, duration: duration) }
    }
    private func animate(_ window: NSWindow, to frame: NSRect, duration: TimeInterval) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            window.animator().setFrame(frame, display: true)
        }
    }

    private var previousSidebar: NavigationSplitViewVisibility?
    func windowWillEnterFullScreen(_ notification: Notification) {
        player.beginTransition()
        if Preferences.shared.hideSidebarInFullscreen {
            previousSidebar = player.sidebarVisibility
            player.sidebarVisibility = .detailOnly
        }
    }
    private func restoreSidebar() {
        guard let previousSidebar else { return }
        player.sidebarVisibility = previousSidebar
        self.previousSidebar = nil
    }
    func windowWillExitFullScreen(_ notification: Notification) { player.beginTransition() }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        restoreSidebar()
        window.styleMask.remove(.fullScreen)
        if let frame = windowedFrame { window.setFrame(frame,display:true) }
        player.endTransition()
    }
    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        window.styleMask.insert(.fullScreen)
        if let screen = window.screen { window.setFrame(screen.frame,display:true) }
        player.endTransition()
    }

    func windowDidEnterFullScreen(_ notification:Notification) {
        if let window { player.setFullscreen(true,window:window) }
    }
    func windowDidExitFullScreen(_ notification:Notification) {
        restoreSidebar()
        if let window { player.setFullscreen(false,window:window) }
    }

    func translate() {
        installMenus()
        window?.title = PlayerModel.title(player.file)
        settings?.title = tr("Settings","Instellingen")
        player.surface?.setAccessibilityLabel(tr("Video","Videobeeld"))
        player.refreshScreen()
        player.library.refresh()
        player.library.objectWillChange.send()
        player.objectWillChange.send()
    }

    @objc func showSettings() {
        if settings == nil {
            let view = SettingsView(library:player.library)
            let host = NSHostingController(rootView:view)
            let panel = NSWindow(contentViewController:host)
            panel.styleMask = [.titled,.closable]
            panel.setContentSize(host.view.fittingSize)
            panel.title = tr("Settings","Instellingen")
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.fullScreenAuxiliary]
            settings = panel
        }
        guard let settings else { return }
        settings.makeKeyAndOrderFront(nil)
        center(settings, on: window?.screen ?? NSScreen.main)
    }

    @objc private func chooseFolder() { player.folder() }
    @objc private func previous() { player.step(-1) }
    @objc private func next() { player.step(1) }
    @objc private func openVideo() { player.choose() }
    @objc private func togglePlayback() { player.toggle() }

    private func installMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = bar.addItem(withTitle:title, action:nil,keyEquivalent:"")
            let submenu = NSMenu(title:title)
            item.submenu = submenu
            return submenu
        }
        let app = menu("Vylmo")
        app.addItem(withTitle:tr("About Vylmo","Over Vylmo"),action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:tr("Settings…","Instellingen…"),action:#selector(showSettings),keyEquivalent:",").target = self
        app.addItem(.separator())
        app.addItem(withTitle:tr("Hide Vylmo","Verberg Vylmo"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:tr("Quit Vylmo","Stop Vylmo"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file = menu(tr("File","Archief"))
        file.addItem(withTitle:tr("Open File…","Open bestand…"),action:#selector(openVideo),keyEquivalent:"o").target = self
        file.addItem(withTitle:tr("Choose Folder…","Kies map…"),action:#selector(chooseFolder),keyEquivalent:"O").target = self
        file.addItem(.separator())
        file.addItem(withTitle:tr("Close Window","Sluit venster"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit = menu(tr("Edit","Wijzig"))
        for (name,selector,key) in [(tr("Cut","Knip"),"cut:","x"),(tr("Copy","Kopieer"),"copy:","c"),(tr("Paste","Plak"),"paste:","v"),(tr("Select All","Selecteer alles"),"selectAll:","a")] {
            edit.addItem(withTitle:name,action:NSSelectorFromString(selector),keyEquivalent:key)
        }
        let play = menu(tr("Playback","Afspelen"))
        let pause = play.addItem(withTitle:tr("Play or Pause","Afspelen of pauzeren"),action:#selector(togglePlayback),keyEquivalent:" ")
        pause.target = self
        pause.keyEquivalentModifierMask = []
        play.addItem(withTitle:tr("Previous File","Vorig bestand"),action:#selector(previous),keyEquivalent:"[").target = self
        play.addItem(withTitle:tr("Next File","Volgend bestand"),action:#selector(next),keyEquivalent:"]").target = self
        let view = menu(tr("View","Weergave"))
        let sidebar = view.addItem(withTitle:tr("Toggle Sidebar","Toon of verberg navigatiekolom"),action:#selector(PlayerModel.toggleSidebar),keyEquivalent:"s")
        sidebar.target = player
        sidebar.keyEquivalentModifierMask = [.control,.command]
        view.addItem(withTitle:tr("Full Screen","Volledig scherm"),action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f")
            .keyEquivalentModifierMask = [.control,.command]
        let windows = menu(tr("Window","Venster"))
        windows.addItem(withTitle:tr("Minimize","Minimaliseer"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"Zoom",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
}

struct PlayerWindow: View {
    @ObservedObject var player: PlayerModel
    @ObservedObject var library: Library
    private var name: String { PlayerModel.title(player.file) }

    var body: some View {
        NavigationSplitView(columnVisibility: $player.sidebarVisibility) {
            LibrarySidebar(player: player, library: library)
            .navigationSplitViewColumnWidth(min: 170, ideal: 220, max: 330)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if player.file != nil {
                    VStack(alignment: .leading, spacing: 7) {
                        Divider().padding(.bottom, 4)
                        Label(player.error == nil ? player.decoderLabel : tr("No decoder","Geen decoder"),
                              systemImage: "cpu")
                            .font(.callout.weight(.medium))
                        if !player.format.isEmpty {
                            Text(player.format).font(.caption).foregroundStyle(.secondary)
                        }
                        if player.file != nil && !player.audioOnly && !player.outputSummary.isEmpty && player.error == nil {
                            Text(player.outputSummary).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding([.horizontal, .bottom], 16)
                    .accessibilityElement(children: .combine)
                }
            }
        } detail: {
            VStack(spacing: 0) {
                VideoSurface()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .overlay {
                        if player.audioOnly && player.error == nil {
                            VStack(spacing:16) {
                                Image(systemName:"music.note").font(.system(size:56)).accessibilityHidden(true)
                                Text(name).font(.title2).lineLimit(2).multilineTextAlignment(.center)
                                Text(player.format).font(.callout).foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.white).padding(32)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            .background(.black).allowsHitTesting(false)
                        }
                        if player.file == nil && player.error == nil {
                            welcome
                        } else if player.decoder.isEmpty && player.error == nil {
                            ProgressView(tr("Loading…","Laden…")).padding().background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
                        }
                        if let delta = player.skipFeedback {
                            VStack(spacing: 4) {
                                Image(systemName: delta > 0 ? "goforward" : "gobackward")
                                    .font(.title2).accessibilityHidden(true)
                                Text("\(delta > 0 ? "+" : "−")\(abs(delta)) s")
                                    .font(.headline.monospacedDigit())
                            }
                            .foregroundStyle(.white)
                            .frame(width: 82, height: 76)
                            .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 18))
                            .padding(.horizontal, 48)
                            .frame(maxWidth: .infinity, alignment: delta > 0 ? .trailing : .leading)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                        }
                        if let message = player.error {
                            ContentUnavailableView(tr("Media unavailable","Media niet beschikbaar"), systemImage: "film",
                                                   description: Text(message))
                                .safeAreaInset(edge:.bottom) {
                                    Button(tr("Retry","Opnieuw proberen")) { if let file = player.file { player.open(file) } }.padding()
                                }
                                .background(.regularMaterial)
                        }
                    }
                if player.file != nil && !player.fullscreen {
                    Divider()
                    transport
                }
            }
            .overlay {
                if player.fullscreen && player.file != nil {
                    fullscreenBars
                }
            }
            .ignoresSafeArea(.container, edges: player.fullscreen ? .top : [])
            .navigationTitle(name)
            .dropDestination(for:URL.self) { urls,_ in
                guard let first = urls.first else { return false }
                return player.receive(first)
            }
            .toolbar {
                ToolbarItem(placement: .navigation) { sidebarButton }
                ToolbarItemGroup(placement: .primaryAction) {
                    if !player.fullscreen && player.file != nil { actions }
                }
            }
        }
        .frame(minWidth: 720, minHeight: 420)
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().scaledToFit().frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("Vylmo").font(.system(size: 28, weight: .bold)).padding(.top, 6)
            Text(tr("Drop a file or folder here", "Sleep hier een bestand of map naartoe"))
                .foregroundStyle(.secondary).padding(.top, 6)
            HStack(spacing: 10) {
                Button(action: player.choose) {
                    Label(tr("Open File…", "Open bestand…"), systemImage: "doc")
                }.buttonStyle(.borderedProminent)
                Button(action: player.folder) {
                    Label(tr("Choose Folder…", "Kies map…"), systemImage: "folder")
                }
            }
            .controlSize(.large).padding(.top, 24)
        }
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Both bars share one opacity animation. The video always keeps its full frame.
    private var fullscreenBars: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                sidebarButton
                Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                actions.fixedSize()
            }
            .labelStyle(.iconOnly)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.regularMaterial)
            Spacer()
            transport.background(.regularMaterial)
        }
        .opacity(player.hiddenControls ? 0 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: player.hiddenControls ? 0.26 : 0.16),
                   value: player.hiddenControls)
        .allowsHitTesting(!player.hiddenControls)
        .accessibilityHidden(player.hiddenControls)
    }

    private var sidebarButton: some View {
        Button {
            player.toggleSidebar()
        } label: {
            Label(tr("Sidebar","Navigatiekolom"), systemImage: "sidebar.left")
        }.help(tr("Toggle Sidebar","Toon of verberg navigatiekolom"))
    }

    @ViewBuilder private var actions: some View {
        Menu {
            Picker(tr("Playback Speed","Afspeelsnelheid"),selection:$player.speed) {
                ForEach(1...8,id: \.self) { i in
                    Text(String(format:"%g×",Double(i)/4)).tag(Double(i)/4)
                }
            }.pickerStyle(.inline)
        } label: { Text(String(format:"%g×",player.speed)) }
        .help(tr("Playback Speed","Afspeelsnelheid"))
        Button(action: player.choose) { Label(tr("Open File…","Open bestand…"), systemImage: "folder") }
            .help(tr("Open File… (⌘O)","Open bestand… (⌘O)"))
        Menu {
            Button(tr("Toggle Subtitles (C)","Ondertitels wisselen (C)"),action:player.captions)
                .disabled(!player.tracks.contains { $0.kind == "sub" })
            Picker(tr("Audio","Geluid"), selection: Binding(get: { player.audioID }, set: { player.select("audio",$0) })) {
                ForEach(player.tracks.filter { $0.kind == "audio" }) { Text($0.label).tag($0.number) }
            }.pickerStyle(.inline)
            Divider()
            Picker(tr("Subtitles","Ondertitels"), selection: Binding(get: { player.subtitleID }, set: { player.select("sub",$0) })) {
                Text(tr("Off","Uit")).tag(0)
                ForEach(player.tracks.filter { $0.kind == "sub" }) { Text($0.label).tag($0.number) }
            }.pickerStyle(.inline)
        } label: { Label(tr("Audio and Subtitles","Geluid en ondertitels"), systemImage: "captions.bubble") }
        .help(tr("Audio and Subtitles","Geluid en ondertitels"))
        Button { player.infoVisible.toggle() } label: {
            Label(tr("Playback Information","Afspeelinformatie"), systemImage: "info.circle")
        }
        .help(tr("Playback Information","Afspeelinformatie"))
        .popover(isPresented: $player.infoVisible, arrowEdge: .bottom) {
            PlaybackInfo(player: player)
        }
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button(action: player.toggle) {
                Image(systemName: player.paused ? "play.fill" : "pause.fill")
                    .frame(width: 18)
            }
            .help(player.paused ? tr("Play (Space)","Afspelen (spatie)") : tr("Pause (Space)","Pauzeren (spatie)"))
            .accessibilityLabel(player.paused ? tr("Play","Afspelen") : tr("Pause","Pauzeren"))
            Button { player.step(-1) } label: { Label(tr("Previous File","Vorig bestand"),systemImage:"backward.end.fill") }
                .labelStyle(.iconOnly).disabled(library.neighbor(player.file,-1) == nil)
            Button { player.step(1) } label: { Label(tr("Next File","Volgend bestand"),systemImage:"forward.end.fill") }
                .labelStyle(.iconOnly).disabled(library.neighbor(player.file,1) == nil)
            Text(time(player.hoverTime ?? player.scrub ?? player.position))
            Slider(value: Binding(get: { min(max(0,player.scrub ?? player.position),max(1,player.duration)) },
                                  set: { player.scrubTo($0) }),
                   in: 0...max(1,player.duration), onEditingChanged: { if !$0 { player.commitSeek() } })
                .overlay {
                    GeometryReader { geo in
                        Color.clear.onContinuousHover { phase in
                            if case .active(let point) = phase, geo.size.width > 0 {
                                player.hoverTime = min(1,max(0,point.x/geo.size.width))*player.duration
                            } else { player.hoverTime = nil }
                        }
                    }.allowsHitTesting(false)
                }
                .disabled(player.duration <= 0)
                .accessibilityLabel(tr("Position","Positie"))
                .accessibilityValue(time(player.scrub ?? player.position))
            Text(time(player.duration)).foregroundStyle(.secondary)
            Button { player.muted.toggle() } label: {
                Label(player.muted ? tr("Unmute","Geluid aan") : tr("Mute","Dempen"),
                      systemImage:player.muted ? "speaker.slash.fill":"speaker.wave.2.fill")
            }.labelStyle(.iconOnly)
            Volume(player:player).frame(minWidth:48,idealWidth:78,maxWidth:92)
            Text("\(Int(player.volume))%").font(.caption).frame(width:36)
                .foregroundStyle(player.volume > 100 ? Color.red : Color.secondary)
            Button { player.surface?.window?.toggleFullScreen(nil) } label: {
                Label(tr("Full Screen","Volledig scherm"),systemImage:"arrow.up.left.and.arrow.down.right")
            }.labelStyle(.iconOnly)
        }
        .monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    private func time(_ seconds: Double) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s/3600, s/60%60, s%60)
                         : String(format: "%d:%02d", s/60, s%60)
    }
}

struct PlaybackInfo: View {
    @ObservedObject var player: PlayerModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Playback Information","Afspeelinformatie")).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
                ForEach(player.details.indices, id: \.self) { i in
                    GridRow {
                        Text(player.details[i].0).foregroundStyle(.secondary)
                        Text(player.details[i].1).monospacedDigit()
                    }
                }
            }
            if player.hdr {
                Divider()
                Toggle(tr("Convert HDR to SDR","HDR naar SDR omzetten"), isOn: $player.forceSDR)
                    .help(tr("Compare SDR with automatic display settings.","Vergelijk de SDR-weergave met de automatische scherminstelling."))
            }
        }
        .padding(18).frame(minWidth: 315)
    }
}
