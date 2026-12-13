/**
 * [INPUT]: MonitorConnection 核实唯一外接屏。DisplayCatalog 提供 UUID。IOKit 动态提供 DisplayPort 设备与 CEC 通道。
 * [OUTPUT]: CECDevice 按次检测连接并发送 CECCommand。电源指令在触发前复核直连、独立桌面和请求有效期。
 * [POS]: Hardware 私有系统接口边界。仅经 DisplayHardware 串行调用，Intel 和接口缺失时停止。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreGraphics
import Foundation
import IOKit

enum CECDevice {
    @MainActor static func checkDisplay(_ id: CGDirectDisplayID, uuid: String) throws {
        #if arch(arm64)
        try checkTarget(id, uuid)
        guard AdvancedDisplayAPI.isVirtual(id) == false else { throw CECError.display }
        #else
        throw CECError.platform
        #endif
    }

    static func detect(_ id: CGDirectDisplayID, uuid: String) throws -> CECConnection {
        #if arch(arm64)
        return try connect(id, uuid).connection
        #else
        throw CECError.platform
        #endif
    }

    static func send(_ command: CECCommand, to connection: CECConnection,
                     checkPower: () throws -> Void = {}) throws {
        #if arch(arm64)
        let id = connection.displayID, uuid = connection.uuid
        func verify() throws {
            guard case .power = command else { return }
            guard connection.input != nil, CGDisplayIsActive(id) == 1,
                  CGDisplayIsInMirrorSet(id) == 0 else { throw CECError.power }
            try checkPower()
        }
        try verify()
        let session = try connect(id, uuid)
        guard session.connection == connection else { throw CECError.changed }
        try connection.send(command, via: session.channel, beforePowerTrigger: verify) {
            let current = try detect(id, uuid: uuid)
            try verify()
            return current
        }
        #else
        throw CECError.platform
        #endif
    }

    #if arch(arm64)
    private static func checkTarget(_ id: CGDirectDisplayID, _ uuid: String) throws {
        guard DisplayCatalog.isOnline(id), DisplayCatalog.identity(id) == uuid else { throw CECError.changed }
        guard CGDisplayIsBuiltin(id) == 0, CGDisplayIsAsleep(id) == 0 else { throw CECError.display }
    }

    private static func connect(_ id: CGDirectDisplayID, _ uuid: String) throws
        -> (connection: CECConnection, channel: NativeCECChannel) {
        try checkTarget(id, uuid)
        let av = try MonitorConnection.cecPort(for: id)
        let channel = try NativeCECChannel.unique()
        let connection = try CECConnection(displayID: id, uuid: uuid, avID: av.registryID,
                                           dpID: channel.registryID, edid: av.edid, channel: channel)
        try checkTarget(id, uuid)
        return (connection, channel)
    }
    #endif
}

#if arch(arm64)
// MARK: - 只接受已存在的通道。既不建立隧道，也不改写系统分配的播放地址。

private struct NativeCECChannel: CECChannel {
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Read = @convention(c) (CFTypeRef, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias Write = @convention(c) (CFTypeRef, UInt32, UnsafeRawPointer, UInt32) -> IOReturn
    private static let library = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)

    let registryID: UInt64
    private let device: CFTypeRef
    private let receive: Read
    private let transmit: Write

    static func unique() throws -> Self {
        guard let library, let initDevice = dlsym(library, "IODPDeviceCreateWithService"),
              let read = dlsym(library, "IODPDeviceReadDPCD"),
              let write = dlsym(library, "IODPDeviceWriteDPCD") else { throw CECError.interface }
        let create = unsafeBitCast(initDevice, to: Create.self)
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPDPDeviceProxy"),
                                           &iterator) == KERN_SUCCESS else { throw CECError.path }
        defer { IOObjectRelease(iterator) }
        var selected: Self?
        var unreadable = false
        while case let entry = IOIteratorNext(iterator), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS, id != 0,
                  let device = create(nil, entry)?.takeRetainedValue() else {
                unreadable = true
                continue
            }
            let candidate = Self(registryID: id, device: device, receive: unsafeBitCast(read, to: Read.self),
                                 transmit: unsafeBitCast(write, to: Write.self))
            guard let capability = try? candidate.read(.capability) else {
                unreadable = true
                continue
            }
            guard capability & 1 != 0 else { continue }
            guard selected == nil else { throw CECError.ambiguous }
            selected = candidate
        }
        guard IOIteratorIsValid(iterator) != 0 else { throw CECError.changed }
        guard let selected else { throw unreadable ? CECError.read : CECError.unsupported }
        return selected
    }

    func read(_ register: CECRegister) throws -> UInt16 {
        var result: UInt16 = 0
        let size: UInt32 = register == .logicalMask ? 2 : 1
        guard receive(device, register.rawValue, &result, size) == KERN_SUCCESS else { throw CECError.read }
        guard size != 1 || result != 0xff else { throw CECError.read }
        return UInt16(littleEndian: result)
    }

    func write(_ step: CECTransfer) throws {
        let bytes = step.bytes
        let result = try bytes.withUnsafeBytes { buffer -> IOReturn in
            guard let base = buffer.baseAddress else { throw CECError.write }
            return transmit(device, step.address, base, UInt32(buffer.count))
        }
        guard result == KERN_SUCCESS else { throw CECError.write }
    }

    func wait() { Thread.sleep(forTimeInterval: 0.004) }
}
#endif
