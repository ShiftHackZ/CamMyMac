import CoreMediaIO
import Foundation
import OSLog

struct Destination: Equatable {
    let device: CMIODeviceID
    let sink: CMIOStreamID
}

/// Observes the source independently of the producer. Device-wide "running" includes the sink.
final class DemandMonitor {
    var onChange: ((_ isInstalled: Bool, _ destination: Destination?) -> Void)?
    private let system = CMIOObjectID(kCMIOObjectSystemObject)
    private var devices = address(kCMIOHardwarePropertyDevices)
    private var demand = address(CameraFormat.demandSelector)
    private var source: CMIOStreamID?
    private var destination: Destination?
    private lazy var deviceListener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.discover()
    }
    private lazy var demandListener: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in
        self?.readDemand()
    }

    func start() {
        CMIOObjectAddPropertyListenerBlock(system, &devices, .main, deviceListener)
        discover()
    }

    func discover() {
        let device = objectIDs(system, kCMIOHardwarePropertyDevices).first {
            string($0, address(kCMIODevicePropertyDeviceUID))?.uppercased() == CameraFormat.deviceID.uuidString
        }
        let streams = device.map { objectIDs($0, kCMIODevicePropertyStreams) } ?? []
        let newSource = streams.first { direction($0) == 1 }
        let newSink = streams.first { direction($0) == 0 }
        if source != newSource {
            if let source {
                CMIOObjectRemovePropertyListenerBlock(source, &demand, .main, demandListener)
            }
            source = newSource
            if let source {
                CMIOObjectAddPropertyListenerBlock(source, &demand, .main, demandListener)
            }
        }
        if let device, let newSink {
            destination = Destination(device: device, sink: newSink)
        } else {
            destination = nil
        }
        readDemand()
    }

    private func readDemand() {
        guard let source, let destination, let value = string(source, demand) else {
            onChange?(false, nil)
            return
        }
        #if DEBUG
            Logger(subsystem: "CamMyMac", category: "CMIO").notice("Demand \(value, privacy: .public)")
        #endif
        onChange?(true, value == "1" ? destination : nil)
    }
}

private func address(_ selector: Int) -> CMIOObjectPropertyAddress {
    CMIOObjectPropertyAddress(
        mSelector: UInt32(selector), mScope: UInt32(kCMIOObjectPropertyScopeGlobal),
        mElement: UInt32(kCMIOObjectPropertyElementMain))
}

private func objectIDs(_ object: CMIOObjectID, _ selector: Int) -> [CMIOObjectID] {
    var key = address(selector)
    var size: UInt32 = 0
    let stride = UInt32(MemoryLayout<CMIOObjectID>.stride)
    guard CMIOObjectGetPropertyDataSize(object, &key, 0, nil, &size) == 0,
        size > 0, size.isMultiple(of: stride)
    else { return [] }
    var ids = [CMIOObjectID](repeating: 0, count: Int(size / stride))
    var used: UInt32 = 0
    guard CMIOObjectGetPropertyData(object, &key, 0, nil, size, &used, &ids) == 0 else { return [] }
    return Array(ids.prefix(Int(used / stride)))
}

private func direction(_ stream: CMIOStreamID) -> UInt32? {
    var key = address(kCMIOStreamPropertyDirection)
    var value: UInt32 = 0
    var used: UInt32 = 0
    guard CMIOObjectGetPropertyData(stream, &key, 0, nil, 4, &used, &value) == 0 else { return nil }
    return value
}

private func string(_ object: CMIOObjectID, _ key: CMIOObjectPropertyAddress) -> String? {
    var key = key
    var value: Unmanaged<CFString>?
    var used: UInt32 = 0
    let size = UInt32(MemoryLayout.size(ofValue: value))
    guard CMIOObjectGetPropertyData(object, &key, 0, nil, size, &used, &value) == 0,
        used == size, let value
    else { return nil }
    return value.takeRetainedValue() as String
}
