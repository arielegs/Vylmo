import SwiftUI
import AppKit
import Combine
import MPVBridge
import UniformTypeIdentifiers
import VideoToolbox

struct MediaTrack: Identifiable, Equatable {
    let kind: String
    let number: Int
    let label: String
    let language: String
    let signature: String
    var id: String { "\(kind)-\(number)" }
}

@MainActor
final class PlayerModel: ObservableObject {
    static let shared = PlayerModel()
    static let demo = Bundle.main.url(forResource: "Avondlicht", withExtension: "mp4")
    static func title(_ url: URL?) -> String {
        guard let url else { return "Vylmo" }
        return url == demo ? tr("Evening Light","Avondlicht") : url.deletingPathExtension().lastPathComponent
    }
    @Published var file: URL?
    @Published var paused = true
    @Published var decoder = ""
    @Published var audioOnly = false
    @Published var format = ""
    @Published var sidebarVisibility: NavigationSplitViewVisibility = .all
    @objc func toggleSidebar() {
        sidebarVisibility = sidebarVisibility == .detailOnly ? .all : .detailOnly
    }

    @Published private(set) var skipFeedback: Int?
    private var hideFeedback: Task<Void, Never>?

    func skip(_ direction: Int) {
        guard let core, file != nil, duration > 0 else { return }
        let step = direction * Preferences.shared.skipSeconds
        let target = min(duration, max(0, position + Double(step)))
        let delta = Int((target - position).rounded())
        guard target != position, check(player_seek(core, target)) else { return }
        position = target
        hideFeedback?.cancel()
        skipFeedback = delta == 0 ? direction : delta
        hideFeedback = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) { self?.skipFeedback = nil }
        }
    }

    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var error: String?
    @Published var tracks: [MediaTrack] = []
    @Published var audioID = 0
    @Published var subtitleID = 0
    @Published var scrub: Double?
    private var seekWork: DispatchWorkItem?
    @Published var hdr = false
    @Published var forceSDR = false { didSet { refreshScreen() } }
    @Published var outputSummary = ""
    @Published var infoVisible = false
    @Published var details = [(String,String)]()
    private var lastDisplayLimit: CGFloat = -1
    private var sleeping = false
    private var resumePlaying = false
    private var sleepPosition = 0.0
    private var observers: [NSObjectProtocol] = []
    private var displayObserver: NSObjectProtocol?
    private var pendingWake: DispatchWorkItem?
    weak var surface: VideoView?
    private var core: OpaquePointer?
    private var timer: Timer?
    let library = Library()
    private var requestedFile: URL?
    private var idle: DispatchWorkItem?
    @Published private(set) var hiddenControls = false
    @Published private(set) var fullscreen = false

    func beginTransition() {
        guard let core, !paused, !audioOnly, test == nil else { return }
        surface?.beginTransition(core)
    }

    func endTransition() {
        surface?.endTransition()
    }

    func setFullscreen(_ active: Bool, window: NSWindow) {
        fullscreen = active
        window.titleVisibility = active ? .hidden : .visible
        window.titlebarAppearsTransparent = active
        window.toolbar?.isVisible = !active
        // Let SwiftUI lay out both bars before sizing the final framebuffer.
        DispatchQueue.main.async { [weak self] in self?.endTransition() }
        activity()
    }

    @Published var hoverTime: Double?
    @Published var muted = false { didSet { setOption("mute",muted ? "yes":"no") } }
    @Published var volume = 100.0 {
        didSet {
            setOption("volume",String(volume))
            if muted { muted = false }
        }
    }
    @Published var speed = 1.0 { didSet { setOption("speed",String(speed)) } }
    private func setOption(_ name:String,_ value:String) {
        if let core { _ = check(player_set(core,name,value)) }
    }

    func activity() {
        idle?.cancel()
        if hiddenControls { hiddenControls = false }
        guard fullscreen else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.fullscreen, !self.paused, self.error == nil, !self.infoVisible, self.scrub == nil,
                  let window = self.surface?.window, window.isKeyWindow,
                  window.styleMask.contains(.fullScreen), !NSWorkspace.shared.isVoiceOverEnabled else { return }
            self.hiddenControls = true
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        idle = work
        DispatchQueue.main.asyncAfter(deadline:.now()+3,execute:work)
    }

    func receive(_ url:URL) -> Bool {
        guard url.isFileURL else { return false }
        if url.hasDirectoryPath { library.select(url); return true }
        guard Library.types.contains(url.pathExtension.lowercased()) else { return false }
        if core == nil { requestedFile = url } else { open(url) }
        return true
    }

    func captions() {
        if let track = tracks.first(where: { $0.kind == "sub" }) {
            select("sub",subtitleID == 0 ? track.number : 0)
        }
    }
    private var ready = false
    private var finished = false
    private var savedAt = 0.0

    func checkpoint() {
        guard let file, test == nil, ready, file != Self.demo, !finished, duration > 0 else { return }
        library.save(file,position)
        savedAt = ProcessInfo.processInfo.systemUptime
    }

    func step(_ delta: Int) {
        if let next = library.neighbor(file,delta) { open(next) }
    }

    func folder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = tr("Choose Folder","Kies map")
        panel.directoryURL = library.root
        guard let window = surface?.window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            if response == .OK, let url = panel.url { self?.library.select(url) }
        }
    }

    func importHistory() {
        guard let root = library.root else { return }
        let alert = NSAlert()
        alert.messageText = tr("Import watch history?","Kijkgeschiedenis importeren?")
        alert.informativeText = tr("Only missing positions for ","Alleen ontbrekende posities voor ") + root.path + tr(" will be imported from Local Video Player."," worden overgenomen uit Local Video Player.")
        alert.addButton(withTitle:tr("Import","Importeer"))
        alert.addButton(withTitle:tr("Cancel","Annuleer"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let folder = URL.applicationSupportDirectory.appendingPathComponent("Local-Video-Player")
        let result = NSAlert()
        do {
            let count = try library.importHistory(from:folder)
            result.messageText = String(count) + tr(" positions imported"," posities geïmporteerd")
        } catch {
            result.messageText = tr("No matching history found","Geen passende geschiedenis gevonden")
            result.informativeText = tr("Check the original video folder and the data in ","Controleer of de oude app dezelfde map gebruikte en of de gegevens bestaan in ") + folder.path
        }
        result.runModal()
    }

    let test = PlaybackTest.make()
    var decoderLabel: String {
        if file == nil { return tr("No file open","Geen bestand geopend") }
        if audioOnly { return "Audio" }
        switch decoder {
        case "videotoolbox": return "VideoToolbox"
        case "videotoolbox-copy": return tr("VideoToolbox (copy)","VideoToolbox (kopie)")
        case "no": return "Software"
        default: return decoder.isEmpty ? tr("Loading…","Laden…") : decoder
        }
    }

    func attach(_ view: VideoView) {
        guard core == nil else { return }
        surface = view
        var status: Int32 = 0
        core = player_create(test?.software == true ? 1 : 0, { _ in
            DispatchQueue.main.async { PlayerModel.shared.render() }
        }, &status)
        if !check(status) { return }
        test?.mark("mpv")
        watchScreen()
        forceSDR = test?.sdr ?? false
        if let test {
            guard let input = test.input ?? Self.demo else { test.fail("Missing test media"); return }
            open(input)
        }
        else {
            library.watch()
            if let requestedFile { open(requestedFile); self.requestedFile = nil }
            else if let last = library.recent.first, FileManager.default.isReadableFile(atPath:last) {
                open(URL(fileURLWithPath:last), pausedAtStart:true)
            }
        }
        test?.mark("open")
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func shutdown() {
        checkpoint()
        timer?.invalidate()
        timer = nil
        guard let core else { return }
        endTransition()
        self.core = nil
        surface?.openGLContext?.makeCurrentContext()
        pendingWake?.cancel()
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        surface?.discardFrames()
        player_destroy(core)
        NSOpenGLContext.clearCurrentContext()
    }

    private(set) var openPanel: NSOpenPanel?
    func choose() {
        guard openPanel == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Library.formats.compactMap { UTType($0.id) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard let window = surface?.window else { return }
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self] response in
            self?.openPanel = nil
            if response == .OK, let url = panel.url { self?.open(url) }
        }
    }

    func open(_ url: URL, pausedAtStart: Bool = false) {
        guard let core, url.isFileURL else { return }
        endTransition()
        pendingWake?.cancel()
        checkpoint()
        ready = false
        finished = false
        sleeping = false
        error = nil
        seekWork?.cancel()
        scrub = nil
        tracks = []
        audioID = 0
        subtitleID = 0
        applyRange(false)
        decoder = ""
        audioOnly = false
        format = ""
        speed = 1
        file = url
        hideFeedback?.cancel()
        skipFeedback = nil
        position = 0
        duration = 0
        let start = test == nil && library.resume && url != Self.demo ? library.progress(url) : 0
        if check(player_open(core, url.path, url == Self.demo ? 1 : 0, start, pausedAtStart ? 1 : 0)) {
            paused = pausedAtStart
        }
    }

    func pause(_ value: Bool) {
        guard let core else { return }
        activity()
        if check(player_pause(core, value ? 1 : 0)) { paused = value }
    }

    func toggle() {
        guard let file else { return }
        if read("eof-reached") == "yes" || error != nil { open(file) }
        else { pause(!paused) }
    }

    @discardableResult
    private func check(_ code: Int32) -> Bool {
        guard code < 0 else { return true }
        error = String(cString: player_error(code))
        paused = true
        decoder = ""
        test?.fail(error ?? "libmpv")
        return false
    }

    func read(_ key: String) -> String {
        guard let core, let text = player_read(core, key) else { return "" }
        defer { player_release(text) }
        return String(cString: text)
    }

    private func poll() {
        guard let core, check(player_events(core)), error == nil else { return }
        guard let file, read("path") == file.path else { return }
        let current = read("hwdec-current")
        let transfer = read("video-params/gamma")
        if !transfer.isEmpty { test?.mark("transfer"); applyRange(["pq", "hlg"].contains(transfer)) }
        let limit = surface?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        if limit != lastDisplayLimit { refreshScreen() }
        let aid = Int(read("aid")) ?? 0, sid = Int(read("sid")) ?? 0
        if audioID != aid { audioID = aid }
        if subtitleID != sid { subtitleID = sid }
        if let count = Int(read("track-list/count")), count > 0, tracks.isEmpty {
            tracks = (0..<count).compactMap { i in
                let base = "track-list/\(i)/"
                let kind = read(base+"type")
                guard ["audio","sub"].contains(kind), let number = Int(read(base+"id")) else { return nil }
                let name = [read(base+"lang").uppercased(),read(base+"title"),read(base+"codec").uppercased()]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                let signature = [name,read(base+"forced"),read(base+"default")].joined(separator:"|")
                return MediaTrack(kind:kind, number:number, label:"\(number)  \(name)",
                                  language:read(base+"lang"),signature:signature)
            }
            if test == nil {
                for kind in ["audio","sub"] {
                    guard let saved = UserDefaults.standard.stringArray(forKey:"track."+kind), saved.count == 3 else { continue }
                    let list = tracks.filter { $0.kind == kind }
                    if saved[0] == "off" { select(kind,0,remember:false); continue }
                    let matches = list.filter { $0.signature == saved[0] }
                    let i = Int(saved[2]) ?? 0
                    if let track = matches.indices.contains(i) ? matches[i] : matches.first ?? list.first(where: { !saved[1].isEmpty && $0.language == saved[1] }) {
                        select(kind,track.number,remember:false)
                    }
                }
            }
        }
        if infoVisible && audioOnly {
            details = [(tr("Source","Bron"),format),(tr("Channels","Kanalen"),read("audio-params/channels")),
                       (tr("Output","Uitvoer"),read("current-ao"))]
        } else if infoVisible || test != nil {
            details = [("Decoder",decoderLabel),(tr("Source","Bron"),format),(tr("Transfer","Overdracht"),transfer.uppercased()),
                       (tr("Primaries","Primairen"),read("video-params/primaries")),
                       ("Pixels",read("video-params/hw-pixelformat").isEmpty ? read("video-params/pixelformat") : read("video-params/hw-pixelformat")),
                       (tr("Output","Uitvoer"),outputSummary),(tr("Target format","Doelformaat"),"Metal · RGBA16F"),
                       (tr("Display headroom","Schermruimte"), String(format:"%.2f× / %.2f×",limit,surface?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)),
                       (tr("Dropped frames","Gemiste frames"), read("frame-drop-count")),(tr("Decoder drops","Decoderverlies"),read("decoder-frame-drop-count")),
                       (tr("A/V offset","A/V-verschil"), String(format:"%.0f ms",(Double(read("avsync")) ?? 0)*1000))]
        }
        let w = read("width"), h = read("height")
        let audioCodec = w.isEmpty ? read("audio-codec-name") : ""
        let sound = w.isEmpty && !audioCodec.isEmpty && aid > 0
        if audioOnly != sound { audioOnly = sound }
        let active = sound ? "audio" : current
        if active != decoder { decoder = active }
        let info = sound ? audioCodec.uppercased() + " · " + read("audio-params/samplerate") + " Hz" : w.isEmpty ? "" : "\(w) × \(h) · \(read("video-format").uppercased())"
        if format != info { format = info }
        let stopped = read("pause") == "yes"
        if paused != stopped { paused = stopped }
        let seconds = Double(read("time-pos")) ?? 0
        if seconds != position { position = seconds }
        let length = Double(read("duration")) ?? 0
        if duration != length { duration = length }
        if test == nil, file != Self.demo, length > 0, !sleeping, (!w.isEmpty || audioOnly) {
            if !ready {
                ready = true
                library.remember(file)
                savedAt = ProcessInfo.processInfo.systemUptime
            }
            if read("eof-reached") == "yes" {
                if !finished {
                    finished = true
                    library.save(file,0)
                    if library.autoplay { step(1) }
                }
            } else {
                finished = false
                if ProcessInfo.processInfo.systemUptime - savedAt >= 5 { checkpoint() }
            }
        }
        test?.tick(self)
    }

    func render(force: Bool = false) {
        guard let core, let view = surface, !view.transitioning, let context = view.openGLContext else { return }
        context.makeCurrentContext()
        guard player_update(core) != 0 || force else { return }
        do {
            try view.drawFrame(core, hdr: hdr, probe: test)
        } catch {
            self.error = error.localizedDescription
            test?.fail(error.localizedDescription)
        }
    }

    private func applyRange(_ value: Bool) {
        guard hdr != value, let core else { return }
        guard check(player_set(core,"target-prim",value ? "bt.2020" : "bt.709")),
              check(player_set(core,"target-trc",value ? "pq" : "srgb")),
              check(player_set(core,"target-peak",value ? "10000" : "auto")) else { return }
        hdr = value
        refreshScreen()
    }

    func refreshScreen() {
        guard let surface else { return }
        surface.configure(hdr: hdr, forceSDR: forceSDR)
        let limit = surface.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        lastDisplayLimit = limit
        outputSummary = !hdr ? "SDR" : (surface.wantsEDR && limit > 1 ?
                        String(format:"HDR · EDR %.2f×",limit) : tr("HDR to SDR","HDR naar SDR"))
        surface.redraw()
    }

    func select(_ kind: String, _ id: Int, remember: Bool = true) {
        guard let core, ["audio","sub"].contains(kind) else { return }
        guard check(player_set(core,kind == "audio" ? "aid" : "sid",id == 0 ? "no" : String(id))),
              remember, test == nil else { return }
        var value = ["off","","0"]
        if let track = tracks.first(where: { $0.kind == kind && $0.number == id }) {
            let index = tracks.filter { $0.kind == kind && $0.signature == track.signature && $0.number < id }.count
            value = [track.signature,track.language,String(index)]
        }
        UserDefaults.standard.set(value,forKey:"track."+kind)
    }

    func scrubTo(_ t: Double) {
        scrub = t
        seekWork?.cancel()
        let next = DispatchWorkItem { [weak self] in self?.commitSeek() }
        seekWork = next
        DispatchQueue.main.asyncAfter(deadline: .now()+0.16, execute: next)
    }

    func commitSeek() {
        seekWork?.cancel()
        guard let t = scrub else { return }
        scrub = nil
        position = t
        seek(t)
    }

    func seek(_ seconds: Double) {
        guard file != nil, let core else { return }
        _ = check(player_seek(core,seconds))
    }

    private func watchScreen() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    if note.name == NSWorkspace.willSleepNotification || note.name == NSWorkspace.screensDidSleepNotification {
                        self?.sleep()
                    } else { self?.wake() }
                }
            })
        }
        displayObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeScreenNotification,
            object: surface?.window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshScreen() }
        }
    }

    func sleep() {
        pendingWake?.cancel()
        guard !sleeping, !decoder.isEmpty, error == nil else { return }
        sleeping = true
        resumePlaying = !paused
        sleepPosition = Double(read("time-pos")) ?? position
        pause(true)
    }

    func wake() {
        pendingWake?.cancel()
        let action = DispatchWorkItem { [weak self] in
            guard let self, let core = self.core else { return }
            self.surface?.discardFrames()
            self.refreshScreen()
            guard self.sleeping, let file = self.file else { return }
            self.sleeping = false
            // Recreate the decoder and output for this file, preserving playback state.
            _ = self.check(player_resume(core,file.path,self.sleepPosition,self.resumePlaying ? 0 : 1,
                                         Int32(self.audioID),Int32(self.subtitleID)))
        }
        pendingWake = action
        DispatchQueue.main.asyncAfter(deadline: .now()+0.35,execute: action)
    }
}
