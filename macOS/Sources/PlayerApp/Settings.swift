import SwiftUI
import UniformTypeIdentifiers

func tr(_ english: String, _ dutch: String) -> String {
    UserDefaults.standard.string(forKey:"language") == "nl" ? dutch : english
}

@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    static let intervals = [5, 10, 15, 30]
    @Published var skipSeconds = Preferences.intervals.first { $0 == UserDefaults.standard.integer(forKey:"skipSeconds") } ?? 5 {
        didSet { UserDefaults.standard.set(skipSeconds, forKey:"skipSeconds") }
    }
    @Published var hideSidebarInFullscreen = UserDefaults.standard.object(forKey:"hideSidebarInFullscreen") as? Bool ?? true {
        didSet { UserDefaults.standard.set(hideSidebarInFullscreen, forKey:"hideSidebarInFullscreen") }
    }
    @Published var language = UserDefaults.standard.string(forKey:"language") ?? "en" {
        didSet {
            UserDefaults.standard.set(language,forKey:"language")
            (NSApp.delegate as? LocalPlayerApp)?.translate()
        }
    }
    @Published var theme = UserDefaults.standard.string(forKey:"theme") ?? "system" {
        didSet { UserDefaults.standard.set(theme,forKey:"theme"); apply() }
    }
    func apply() {
        NSApp.appearance = theme == "system" ? nil : NSAppearance(named:theme == "dark" ? .darkAqua : .aqua)
    }
}

struct SettingsView: View {
    @ObservedObject var preferences = Preferences.shared
    @ObservedObject private var defaults = DefaultPlayer.shared
    @ObservedObject var library: Library
    var body: some View {
        Form {
            Section {
                Picker(tr("Language","Taal"),selection:$preferences.language) {
                    Text("English").tag("en")
                    Text("Nederlands").tag("nl")
                }
                Picker(tr("Appearance","Weergave"),selection:$preferences.theme) {
                    Text(tr("System","Systeem")).tag("system")
                    Text(tr("Light","Licht")).tag("light")
                    Text(tr("Dark","Donker")).tag("dark")
                }.pickerStyle(.segmented)
                Toggle(tr("Resume playback","Positie hervatten"),isOn:$library.resume)
                Toggle(tr("Autoplay next file","Automatisch doorspelen"),isOn:$library.autoplay)
                Picker(tr("Skip interval","Spoelinterval"), selection:$preferences.skipSeconds) {
                    ForEach(Preferences.intervals, id: \.self) { seconds in
                        Text("\(seconds) s").tag(seconds)
                    }
                }.pickerStyle(.segmented)
                Toggle(tr("Hide sidebar in full screen","Verberg zijbalk bij volledig scherm"), isOn:$preferences.hideSidebarInFullscreen)
            }
            Section(tr("Open with Vylmo on double-click","Open met Vylmo bij dubbelklikken")) {
                HStack {
                    Picker(tr("File type","Bestandstype"),selection:$defaults.selected) {
                        ForEach(Library.formats) { format in Text(format.label).tag(format.id) }
                    }
                    Button(tr("Set as Default…","Stel in als standaard…"),action:defaults.request)
                }
            }
            Section(tr("Keyboard shortcuts","Sneltoetsen")) {
                LabeledContent(tr("Play or pause","Afspelen of pauzeren"),value:tr("Space / K","Spatie / K"))
                LabeledContent(tr("Back / forward","Terug / vooruit"),value:"J / L    ← / →")
                LabeledContent(tr("Mute / subtitles / full screen","Dempen / ondertitels / volledig scherm"),value:"M / C / F")
            }
            Section("Vylmo 1.0.0 · libmpv") {
                Text(tr("Watch history stays on this Mac. Vylmo opens local files only.",
                        "Kijkgeschiedenis blijft op deze Mac. Vylmo opent alleen lokale bestanden."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).frame(width:460,height:600)
    }
}

final class VolumeSlider: NSSlider {
    override func scrollWheel(with event:NSEvent) {
        guard event.scrollingDeltaY != 0 else { return }
        doubleValue = min(maxValue,max(minValue,doubleValue + (event.scrollingDeltaY > 0 ? 5 : -5)))
        sendAction(action,to:target)
    }
}

struct Volume: NSViewRepresentable {
    let player: PlayerModel
    func makeNSView(context:Context) -> NSSlider {
        let slider = VolumeSlider(value:player.volume,minValue:0,maxValue:150,target:context.coordinator,
                                  action:#selector(Coordinator.update(_:)))
        return slider
    }
    func updateNSView(_ slider:NSSlider, context:Context) {
        slider.doubleValue = player.volume
        slider.setAccessibilityLabel("Volume")
        slider.trackFillColor = player.volume > 100 ? .systemRed : nil
    }
    func makeCoordinator() -> Coordinator { Coordinator(player) }
    @MainActor final class Coordinator: NSObject {
        let player: PlayerModel
        init(_ player:PlayerModel) { self.player = player }
        @objc func update(_ slider:NSSlider) { player.volume = slider.doubleValue.rounded() }
    }
}

@MainActor
final class DefaultPlayer: ObservableObject {
    static let shared = DefaultPlayer()
    @Published var selected = "org.matroska.mkv"
    func request() {
        guard let format = Library.formats.first(where: { $0.id == selected }),
              let type = UTType(format.id) else { NSSound.beep(); return }
        let alert = NSAlert()
        alert.messageText = tr("Open all ","Open alle ") + format.label + tr(" files with Vylmo?","-bestanden met Vylmo?")
        alert.informativeText = tr("This changes the default app for this file type on this Mac.",
                                   "Dit wijzigt de standaardapp voor dit bestandstype op deze Mac.")
        alert.addButton(withTitle:tr("Continue","Ga door"))
        alert.addButton(withTitle:tr("Cancel","Annuleer"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.setDefaultApplication(at:Bundle.main.bundleURL,toOpen:type) { error in
            if let error { DispatchQueue.main.async { NSApp.presentError(error) } }
        }
    }
}
