import SwiftUI

struct MediaFormat: Identifiable {
    let id: String
    let extensions: [String]
    let audio: Bool
    var label: String { extensions.joined(separator:" / ").uppercased() }
}

@MainActor
final class Library: ObservableObject {
    static let formats = (Bundle.main.object(forInfoDictionaryKey:"CFBundleDocumentTypes") as? [[String:Any]] ?? []).compactMap { item -> MediaFormat? in
        guard let extensions = item["CFBundleTypeExtensions"] as? [String],
              let identifiers = item["LSItemContentTypes"] as? [String],
              let id = identifiers.first else { return nil }
        return MediaFormat(id:id, extensions:extensions, audio:(item["CFBundleTypeName"] as? String)?.hasSuffix("Audio") == true)
    }
    static let types = formats.flatMap(\.extensions)
    static let audioTypes = Set(formats.filter(\.audio).flatMap(\.extensions))
    static func symbol(_ url:URL) -> String {
        audioTypes.contains(url.pathExtension.lowercased()) ? "music.note" : "film"
    }
    private let store: UserDefaults
    @Published private(set) var root: URL?
    @Published private(set) var videos: [URL] = []
    @Published private(set) var message = ""
    @Published private(set) var recent: [String]
    @Published var autoplay: Bool { didSet { store.set(autoplay, forKey:"autoplay") } }
    @Published var resume: Bool { didSet { store.set(resume, forKey:"resume") } }
    private var indices = [URL:Int]()
    private var scan: Task<Void,Never>?
    private var timer: Timer?

    init(store: UserDefaults = .standard) {
        self.store = store
        autoplay = store.object(forKey:"autoplay") as? Bool ?? true
        resume = store.object(forKey:"resume") as? Bool ?? true
        recent = store.stringArray(forKey:"recent") ?? []
        root = store.url(forKey:"root")
    }

    func select(_ folder: URL) {
        root = folder.standardizedFileURL
        store.set(root, forKey:"root")
        indices = [:]
        videos = []
        message = tr("Reading folder…","Map lezen…")
        watch()
    }

    func watch() {
        guard root != nil else { return }
        timer?.invalidate()
        scan?.cancel()
        scan = nil
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        guard let root, scan == nil else { return }
        let types = Self.types
        scan = Task { [weak self] in
            let result = await Task.detached(priority:.utility) {
                Self.index(root,types)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.scan = nil
            guard let (items, warning) = result else {
                self.timer?.invalidate()
                self.timer = nil
                self.store.removeObject(forKey:"root")
                self.root = nil
                self.indices = [:]
                self.videos = []
                self.message = ""
                return
            }
            if self.videos != items {
                self.indices = Dictionary(items.enumerated().map { ($1,$0) }, uniquingKeysWith: { first,_ in first })
                self.videos = items
            }
            if self.message != warning { self.message = warning }
        }
    }

    nonisolated private static func index(_ root:URL,_ types:[String]) -> ([URL],String)? {
        let fm = FileManager.default
        // Keep watching disconnected volumes and temporarily inaccessible folders.
        if !root.path.hasPrefix("/Volumes/") {
            do {
                if try fm.attributesOfItem(atPath:root.path)[.type] as? FileAttributeType == .typeRegular { return nil }
            } catch CocoaError.fileReadNoSuchFile { return nil }
              catch CocoaError.fileNoSuchFile { return nil }
              catch { /* The folder may require permission. */ }
        }
        var failed = false
        guard fm.isReadableFile(atPath:root.path),
              let files = fm.enumerator(at:root,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],
                  options:[.skipsHiddenFiles,.skipsPackageDescendants],
                  errorHandler:{ _,_ in failed = true; return true }) else {
            return ([], tr("Folder unavailable","Map niet bereikbaar"))
        }
        var found = [URL]()
        for case let url as URL in files {
            if url.lastPathComponent == "node_modules" { files.skipDescendants(); continue }
            guard types.contains(url.pathExtension.lowercased()),
                  let v = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            found.append(url)
        }
        found.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return (found, failed ? tr("Some folders are unreadable","Map deels onleesbaar") : found.isEmpty ? tr("No media files","Geen mediabestanden") : "")
    }

    func neighbor(_ url: URL?, _ step: Int) -> URL? {
        guard let url, let i = indices[url], videos.indices.contains(i+step) else { return nil }
        return videos[i+step]
    }

    func remember(_ url: URL) {
        guard recent.first != url.path else { return }
        recent = [url.path] + recent.filter { $0 != url.path }.prefix(19)
        store.set(recent,forKey:"recent")
    }

    func progress(_ url:URL) -> Double { store.double(forKey:"time."+url.path) }
    func save(_ url:URL, _ time: Double) {
        guard time.isFinite, time >= 0 else { return }
        store.set(time,forKey:"time."+url.path)
    }

    func importHistory(from folder: URL) throws -> Int {
        let decoder = JSONDecoder()
        func data(_ name:String) throws -> Data { try Data(contentsOf:folder.appendingPathComponent(name+".json")) }
        struct Config: Decodable { let video_directory: String }
        let config = try decoder.decode(Config.self,from:data("config"))
        guard config.video_directory == root?.path else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let times = try decoder.decode([String:Double].self,from:data("progress"))
        let last = try? decoder.decode([String:String].self,from:data("last_played"))["last_played"]
        var count = 0
        for url in videos {
            let key = relative(url)
            if let t = times[key], t.isFinite, t >= 0, store.object(forKey:"time."+url.path) == nil {
                save(url,t)
                count += 1
            }
            if key == last && recent.isEmpty { remember(url) }
        }
        return count
    }
    func relative(_ url:URL) -> String {
        guard let root else { return url.lastPathComponent }
        return url.pathComponents.dropFirst(root.pathComponents.count).joined(separator:"/")
    }
}

struct LibrarySidebar: View {
    @ObservedObject var player: PlayerModel
    @ObservedObject var library: Library

    private func mediaRow(_ url: URL, title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .lineLimit(1).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    if FileManager.default.fileExists(atPath: url.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } else {
                        let alert = NSAlert()
                        alert.messageText = tr("File unavailable", "Bestand niet beschikbaar")
                        alert.informativeText = url.path
                        alert.runModal()
                    }
                } label: {
                    Label(tr("Show in Finder", "Toon in Finder"), systemImage: "folder")
                }
            }
            .help(url.path + " · " + Duration.seconds(library.progress(url)).formatted(.time(pattern: .minuteSecond)))
            .tag(url)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action:player.folder) { Label(tr("Choose Folder…","Kies map…"),systemImage:"folder.badge.plus") }
                Spacer()
                Menu {
                    Menu("Recent") {
                        ForEach(library.recent,id: \.self) { path in
                            Button(path) { player.open(URL(fileURLWithPath:path)) }
                        }
                    }.disabled(library.recent.isEmpty)
                    Toggle(tr("Autoplay next file","Automatisch doorspelen"),isOn:$library.autoplay)
                    Toggle(tr("Resume playback","Positie hervatten"),isOn:$library.resume)
                    Divider()
                    Button(tr("Refresh","Ververs"),action:library.refresh)
                    Button(tr("Import Watch History…","Importeer kijkgeschiedenis…"),action:player.importHistory)
                        .disabled(library.videos.isEmpty)
                } label: { Label(tr("Library","Bibliotheek"),systemImage:"ellipsis.circle") }
                .labelStyle(.iconOnly).fixedSize()
            }.padding(.horizontal,12).padding(.vertical,8)
            ScrollViewReader { proxy in
                List(selection:Binding<URL?>(get:{player.file},set:{ url in
                    if let url, url != player.file { player.open(url) }
                })) {
                    Section(library.root?.lastPathComponent ?? (player.file == nil ? "" : "Media")) {
                        if !library.message.isEmpty { Text(library.message).foregroundStyle(.secondary) }
                        if let file = player.file, library.neighbor(file,0) == nil {
                            let title = file == PlayerModel.demo ? PlayerModel.title(file) + " · Demo" : file.lastPathComponent
                            mediaRow(file, title: title, icon: "play.circle")
                        }
                        ForEach(library.videos,id: \.self) { url in
                            mediaRow(url, title: library.relative(url),
                                     icon: player.file == url ? "play.circle.fill" : Library.symbol(url))
                        }
                    }
                }
                .listStyle(.sidebar)
                .onChange(of:player.file) { _,url in if let url { proxy.scrollTo(url,anchor:.center) } }
                .onChange(of:library.videos) { _,_ in if let file = player.file { proxy.scrollTo(file,anchor:.center) } }
            }
        }
    }
}
