// Wrap the supplied Windows artwork as a multi-resolution ICO file on a Mac.
// PNG entries are accepted by modern Windows. The source PNG remains unchanged.
import Foundation

let assets = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("Assets")
let source = assets.appendingPathComponent("Windows.png")
let sizes = [16,20,24,32,40,48,64,96,128,256]

func u16(_ n: Int) -> Data { Data([UInt8(n & 255),UInt8((n >> 8) & 255)]) }
func u32(_ n: Int) -> Data { u16(n) + u16(n >> 16) }

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: tmp) }
var directory = u16(0) + u16(1) + u16(sizes.count)
var data = Data()
for size in sizes {
    let path = tmp.appendingPathComponent("\(size).png")
    let convert = Process()
    convert.executableURL = URL(fileURLWithPath:"/usr/bin/sips")
    convert.arguments = ["-z",String(size),String(size),source.path,"--out",path.path]
    convert.standardOutput = FileHandle.nullDevice
    try convert.run()
    convert.waitUntilExit()
    guard convert.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
    let png = try Data(contentsOf: path)
    let side = UInt8(size & 255)
    directory += Data([side, side, 0, 0])
    directory += u16(1) + u16(32)
    directory += u32(png.count) + u32(6 + 16*sizes.count + data.count)
    data += png
}
try (directory+data).write(to:assets.appendingPathComponent("Player.ico"),options:.atomic)
