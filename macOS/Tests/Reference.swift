import AVFoundation
import Foundation

// Independent decode of the same Main 10 file. Inspect encoded Y' at neutral patches
// before display adaptation, using Apple's AVFoundation instead of libmpv.
@main
struct Reference {
    static func main() async throws {
        let asset = AVURLAsset(url: URL(fileURLWithPath: "Tests/Media/HDR10.mp4"))
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: tracks[0], outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        ])
        reader.add(output)
        guard reader.startReading(), let sample = output.copyNextSampleBuffer(),
              let frame = CMSampleBufferGetImageBuffer(sample) else {
            throw reader.error ?? CocoaError(.fileReadCorruptFile)
        }
        defer { reader.cancelReading() }
        CVPixelBufferLockBaseAddress(frame,.readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame,.readOnly) }
        let row = CVPixelBufferGetBytesPerRowOfPlane(frame,0)
        let base = CVPixelBufferGetBaseAddressOfPlane(frame,0)!.advanced(by: row*270).assumingMemoryBound(to: UInt16.self)
        let codes = (0..<4).map { Int(base[480+$0*960] >> 6) }
        let levels: [Double] = codes.map { code in
            let n = pow((Double(code)-64.0)/876.0,32.0/2523.0)
            let v = max(0,n-3424.0/4096.0)/(2413.0/128.0 - 2392.0/128.0*n)
            return 10000*pow(v,16384.0/2610.0)
        }
        let info: [String:Any] = ["AVFoundationY10": codes, "PQ_nits": levels,
                   "width": CVPixelBufferGetWidth(frame),"height": CVPixelBufferGetHeight(frame)]
        let data = try JSONSerialization.data(withJSONObject: info,options:[.prettyPrinted,.sortedKeys])
        try data.write(to: URL(fileURLWithPath:"Tests/Results/reference.json"))
        print(String(decoding:data,as:UTF8.self))
        guard zip(levels,[10.0,100,400,1000]).allSatisfy({abs($0/$1-1)<0.04}) else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}
