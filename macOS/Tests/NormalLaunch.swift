import AppKit
import CoreGraphics

// Start a dedicated, unmodified instance through Launch Services with no
// arguments. Only the new instance is stopped. No mouse or keyboard events.
@main
struct NormalLaunch {
    @MainActor static func main() async throws {
        let path = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "dist/Vylmo.app").standardizedFileURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = true
        var results = [[String:Any]]()
        let ws = NSWorkspace.shared
        for trial in 1...3 {
            let existing = Set(ws.runningApplications.map(\.processIdentifier))
            let start = ProcessInfo.processInfo.systemUptime
            let app = try await ws.openApplication(at: path, configuration: config)
            let pid = app.processIdentifier
            guard !existing.contains(pid), app.bundleURL?.standardizedFileURL == path else {
                throw CocoaError(.executableLoad)
            }
            var record: [String:Any] = ["trial":trial,"result":"FAIL","arguments":[]]
            while ProcessInfo.processInfo.systemUptime - start < 5 {
                let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String:Any]] ?? []
                let active = ws.frontmostApplication?.processIdentifier == pid && app.isActive && !app.isHidden
                if active, let window = windows.first(where: { info in
                    guard info["kCGWindowOwnerPID"] as? Int32 == pid, info["kCGWindowLayer"] as? Int == 0,
                          let size = info["kCGWindowBounds"] as? [String:NSNumber] else { return false }
                    return (size["Width"]?.doubleValue ?? 0) >= 720 && (size["Height"]?.doubleValue ?? 0) >= 420
                }) {
                    let bounds = window["kCGWindowBounds"] as? [String:NSNumber]
                    record["elapsedSeconds"] = ProcessInfo.processInfo.systemUptime-start
                    record["width"] = bounds?["Width"]
                    record["height"] = bounds?["Height"]
                    record["frontmost"] = true
                    record["visible"] = true
                    record["result"] = "PASS"
                    break
                }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            try await Task.sleep(nanoseconds: 900_000_000)
            record["stillActive"] = app.isActive && !app.isHidden && !app.isTerminated
            if !app.isActive || app.isHidden { record["result"] = "FAIL" }
            results.append(record)
            print(record)
            let data = try JSONSerialization.data(withJSONObject:results, options:[.prettyPrinted,.sortedKeys])
            try data.write(to: URL(fileURLWithPath:"Tests/Results/normal-launch.json"), options:.atomic)
            app.terminate()
            for _ in 0..<50 where !app.isTerminated { try await Task.sleep(nanoseconds:100_000_000) }
            guard app.isTerminated, record["result"] as? String == "PASS" else { exit(1) }
        }
    }
}
