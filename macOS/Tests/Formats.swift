import AppKit
let ws = NSWorkspace.shared
let app = URL(fileURLWithPath:CommandLine.arguments.dropFirst().first ?? "dist/Vylmo.app").standardizedFileURL
let types = Bundle(url:app)!.object(forInfoDictionaryKey:"CFBundleDocumentTypes") as! [[String:Any]]
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:folder) }
var failed = false
for ext in types.flatMap({ $0["CFBundleTypeExtensions"] as! [String] }) {
    let url = folder.appendingPathComponent("sample."+ext)
    try Data().write(to:url)
    let ok = ws.urlsForApplications(toOpen:url).contains { $0.standardizedFileURL == app }
    print(ext,ok)
    failed = failed || !ok
}
if failed { throw CocoaError(.fileReadUnsupportedScheme) }
