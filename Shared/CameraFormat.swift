import CoreMedia
import CoreMediaIO
import Foundation

enum CameraFormat {
    static let deviceID = UUID(uuidString: "54B88321-E404-4395-A021-41792606F74C")!
    static let sourceID = UUID(uuidString: "92E5263A-1909-4FE7-9CDC-4242AFE690E9")!
    static let sinkID = UUID(uuidString: "BFB37674-2011-427F-8DCB-9C28C64D74FC")!
    static let width = 1920
    static let height = 1080
    static let interval = CMTime(value: 1, timescale: 30)
    static let pixelFormat = kCVPixelFormatType_32BGRA

    // Read-only source property. The host writing to the sink never counts as a viewer.
    static let demand = CMIOExtensionProperty(rawValue: "4cc_mcmd_glob_0000")
    static let demandSelector = 0x6D63_6D64  // mcmd
}
