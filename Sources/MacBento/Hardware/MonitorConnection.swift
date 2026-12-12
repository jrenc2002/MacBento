/**
 * [INPUT]: 依赖 CoreGraphics 的在线清单、IOKit 设备树与 DDC 报文。
 * [OUTPUT]: 提供按设备匹配的端口记录、硬件 EDID、分段能力、VCP 查询与受限写入。CEC 另需唯一外接屏及其端口编号。
 * [POS]: Hardware 的系统边界。只有唯一匹配的外接屏才能接收命令。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import IOKit
import IOKit.graphics
import IOKit.i2c

// --- 屏幕身份。EDID 的厂商编号用大端，产品编号与序号用小端。 ---
struct MonitorIdentity: Equatable {
    let vendor: UInt32
    let product: UInt32
    let serial: UInt32

    init(display: CGDirectDisplayID) {
        vendor = CGDisplayVendorNumber(display)
        product = CGDisplayModelNumber(display)
        serial = CGDisplaySerialNumber(display)
    }

    init?(edid: Data) {
        self.init(uncheckedEDID: edid)
        guard edid.prefix(128).reduce(UInt8(0), &+) == 0 else { return nil }
    }

    // 诊断页需要保留校验失败的原始数据。硬件访问始终使用上方的校验入口。
    init?(uncheckedEDID edid: Data) {
        let block = Array(edid.prefix(128))
        guard block.count == 128, block.starts(with: [0, 255, 255, 255, 255, 255, 255, 0]) else { return nil }
        vendor = UInt32(block[8]) << 8 | UInt32(block[9])
        product = UInt32(block[10]) | UInt32(block[11]) << 8
        serial = block[12...15].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }

    func check(_ id: CGDirectDisplayID, singleExternal: Bool = false) throws {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            throw HardwareError.noDevice
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let expected = count
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            throw HardwareError.noDevice
        }
        if singleExternal {
            var actual: UInt32 = 0
            guard count == expected, CGGetOnlineDisplayList(0, nil, &actual) == .success, actual == count else {
                throw CECError.changed
            }
        }
        let external = ids.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 }
        if singleExternal, external.count != 1 { throw CECError.ambiguous }
        let matches = external.filter { MonitorIdentity(display: $0) == self }
        guard matches.contains(id) else { throw HardwareError.noDevice }
        guard matches.count == 1 else { throw HardwareError.ambiguous }
    }

    // 部分 Apple 芯片机型仅在 DisplayPort 状态节点保留系统记录。此处不发起总线读取。
    func portEDID(for id: CGDirectDisplayID) -> Data? {
        do { try check(id) } catch { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateDisplayPort"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var match: Data?
        while case let entry = IOIteratorNext(iterator), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            guard let bytes = IORegistryEntryCreateCFProperty(entry, "EDID" as CFString, nil, 0)?
                .takeRetainedValue() as? Data, MonitorIdentity(uncheckedEDID: bytes) == self else { continue }
            guard match == nil else { return nil }
            match = bytes
        }
        return match
    }
}

private protocol MonitorBus {
    var edid: Data { get }
    func exchange(_ request: [UInt8], replySize: Int) throws -> [UInt8]
}

struct MonitorConnection {
    private let id: CGDirectDisplayID
    private let identity: MonitorIdentity
    private let bus: any MonitorBus
    var edid: Data { bus.edid }

    // CEC 使用独立的 DisplayPort 设备。只在唯一外接屏和唯一外接 AV 服务之间建立联系。
    static func cecPort(for id: CGDirectDisplayID) throws -> (edid: Data, registryID: UInt64) {
        let identity = MonitorIdentity(display: id)
        try identity.check(id, singleExternal: true)
        let av = try AVBus.match(identity, singleExternal: true)
        guard av.registryID != 0 else { throw CECError.path }
        return (av.edid, av.registryID)
    }

    init(display: CGDirectDisplayID) throws {
        id = display
        identity = MonitorIdentity(display: display)
        try identity.check(display)
        #if arch(arm64)
        bus = try AVBus.match(identity)
        #else
        bus = try FramebufferBus(display: display, identity: identity)
        #endif
    }

    func read(_ feature: DDCFeature) throws -> DDCReading {
        let bytes = try bus.exchange(DDC.request(feature), replySize: DDC.replySize)
        return try DDC.decode(bytes, for: feature)
    }

    func readVCP(_ code: UInt8) throws -> DDCReading {
        let bytes = try bus.exchange(DDC.query(code), replySize: DDC.replySize)
        return try DDC.decodeValue(bytes, code: code)
    }

    func capabilityFragment(offset: UInt16) throws -> [UInt8] {
        let request = DDCCapabilities.request(offset: offset)
        let bytes = try bus.exchange(request, replySize: DDCCapabilities.replySize)
        return try DDCCapabilities.fragment(bytes, offset: offset)
    }

    func write(_ value: UInt16, to feature: DDCFeature) throws {
        try identity.check(id)
        _ = try bus.exchange(DDC.request(feature, value: value), replySize: 0)
    }
}

// --- Apple 芯片。动态解析非公开接口，系统移除符号时仅停用该通道。 ---
private struct AVBus: MonitorBus {
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private static let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    let service: CFTypeRef
    let edid: Data
    let registryID: UInt64

    static func match(_ identity: MonitorIdentity, singleExternal: Bool = false) throws -> AVBus {
        guard let library, let constructor = dlsym(library, "IOAVServiceCreateWithService"),
              let reader = dlsym(library, "IOAVServiceCopyEDID") else { throw HardwareError.unavailable }
        let open = unsafeBitCast(constructor, to: Create.self)
        let copy = unsafeBitCast(reader, to: CopyEDID.self)
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator)
                == KERN_SUCCESS else { throw HardwareError.unavailable }
        defer { IOObjectRelease(iterator) }
        var match: AVBus?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)
            guard location?.takeRetainedValue() as? String == "External",
                  let av = open(nil, entry)?.takeRetainedValue() else { continue }
            var result: Unmanaged<CFData>?
            guard copy(av, &result) == KERN_SUCCESS, let result else { continue }
            let data = result.takeRetainedValue() as Data
            guard MonitorIdentity(edid: data) == identity else {
                if singleExternal, !data.isEmpty { throw CECError.ambiguous }
                continue
            }
            guard match == nil else { throw HardwareError.ambiguous }
            var registryID: UInt64 = 0
            if singleExternal, IORegistryEntryGetRegistryEntryID(entry, &registryID) != KERN_SUCCESS {
                throw CECError.path
            }
            match = AVBus(service: av, edid: data, registryID: registryID)
        }
        if singleExternal, IOIteratorIsValid(iterator) == 0 { throw CECError.changed }
        guard let match else { throw HardwareError.unavailable }
        return match
    }

    func exchange(_ request: [UInt8], replySize: Int) throws -> [UInt8] {
        guard let library = Self.library, let send = dlsym(library, "IOAVServiceWriteI2C"),
              let receive = dlsym(library, "IOAVServiceReadI2C") else { throw HardwareError.unavailable }
        let address = UInt32(DDC.target >> 1)
        let write = unsafeBitCast(send, to: Transfer.self)
        var packet = request
        guard write(service, address, UInt32(DDC.host), &packet, UInt32(request.count)) == KERN_SUCCESS else {
            throw replySize > 0 ? HardwareError.noReply : HardwareError.writeFailed
        }
        // 规范要求发送后留出至少 40 ms 查询时间或 50 ms 写入时间。
        Thread.sleep(forTimeInterval: 0.055)
        guard replySize > 0 else { return [] }
        let read = unsafeBitCast(receive, to: Transfer.self)
        var reply = [UInt8](repeating: 0, count: replySize)
        guard read(service, address, 0, &reply, UInt32(replySize)) == KERN_SUCCESS else {
            throw HardwareError.noReply
        }
        return reply
    }
}

// --- Intel。只允许在已读到有效答复的同一条总线上写入。 ---
private final class FramebufferBus: MonitorBus {
    private let framebuffer: io_service_t
    private var selected: UInt32?
    let edid: Data

    init(display: CGDirectDisplayID, identity: MonitorIdentity) throws {
        typealias Port = @convention(c) (CGDirectDisplayID) -> io_service_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGDisplayIOServicePort") else {
            throw HardwareError.unavailable
        }
        framebuffer = unsafeBitCast(symbol, to: Port.self)(display)
        guard framebuffer != 0,
              let info = IODisplayCreateInfoDictionary(framebuffer, 0)?.takeRetainedValue() as? [String: Any],
              let data = info[kIODisplayEDIDKey] as? Data, MonitorIdentity(edid: data) == identity else {
            throw HardwareError.unavailable
        }
        edid = data
    }

    func exchange(_ request: [UInt8], replySize: Int) throws -> [UInt8] {
        var count: UInt32 = 0
        guard IOFBGetI2CInterfaceCount(framebuffer, &count) == KERN_SUCCESS else {
            throw HardwareError.unavailable
        }
        if replySize == 0 && selected == nil { throw HardwareError.writeFailed }
        for index in 0..<count where selected == nil || selected == index {
            var interface: io_service_t = 0
            guard IOFBCopyI2CInterfaceForBus(framebuffer, index, &interface) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(interface) }
            var channel: IOI2CConnectRef?
            guard IOI2CInterfaceOpen(interface, 0, &channel) == KERN_SUCCESS, let channel else { continue }
            defer { IOI2CInterfaceClose(channel, 0) }
            if let result = transfer(channel, request, replySize) {
                selected = index
                return result
            }
        }
        throw replySize > 0 ? HardwareError.noReply : HardwareError.writeFailed
    }

    private func transfer(_ channel: IOI2CConnectRef, _ payload: [UInt8], _ replySize: Int) -> [UInt8]? {
        let packet = [DDC.host] + payload
        var reply = [UInt8](repeating: 0, count: replySize)
        var request = IOI2CRequest()
        request.sendAddress = UInt32(DDC.target)
        request.sendBytes = UInt32(packet.count)
        request.sendTransactionType = IOOptionBits(kIOI2CSimpleTransactionType)
        if replySize > 0 {
            request.replyAddress = UInt32(DDC.target | 1)
            request.replyBytes = UInt32(replySize)
            request.replyTransactionType = IOOptionBits(kIOI2CDDCciReplyTransactionType)
            request.minReplyDelay = 55_000_000
        }
        let status = packet.withUnsafeBytes { send in
            reply.withUnsafeMutableBytes { receive in
                request.sendBuffer = vm_address_t(UInt(bitPattern: send.baseAddress))
                if replySize > 0 { request.replyBuffer = vm_address_t(UInt(bitPattern: receive.baseAddress)) }
                return IOI2CSendRequest(channel, 0, &request)
            }
        }
        guard status == KERN_SUCCESS, request.result == KERN_SUCCESS else { return nil }
        if replySize == 0 {
            Thread.sleep(forTimeInterval: 0.055)
            return []
        }
        guard request.replyBytes >= 3, request.replyBytes <= replySize, reply[0] == DDC.target else { return nil }
        let size = Int(reply[1] & 0x7F) + 3
        guard size <= request.replyBytes, reply.prefix(size).reduce(UInt8(0x50), ^) == 0 else { return nil }
        return Array(reply.prefix(size))
    }
}
