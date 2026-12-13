/**
 * [INPUT]: 接收 CoreDisplay 为当前屏幕给出的设备路径，依赖 IOKit 读取时序编号与候选颜色表。
 * [OUTPUT]: DisplaySignal 提供检测轮次、设备路径和当前物理时序。SignalFormat 给出驱动候选格式及可比对的 SkyLight 描述。
 * [POS]: Advanced 的只读传输诊断。SignalTarget 将候选表用于交叉核验。仅凭它无法判断当前选中项。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import IOKit

struct DisplaySignal: Sendable {
    let revision: Int?
    let path: String?
    let timingID: Int?
    let width, height: Int
    let refresh: Double?
    let transport: String?
    let candidates: [SignalFormat]

    // MARK: - 只查目标路径。时序在读取期间变化时丢弃旧表。
    static func read(at path: String, revision: Int? = nil) -> Self? {
        guard path.hasPrefix("IOService:/") else { return nil }
        let entry = IORegistryEntryCopyFromPath(kIOMainPortDefault, path as CFString)
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        guard let id = property("DPTimingModeId") as? Int,
              let timings = property("TimingElements") as? [[String: Any]],
              let active = timings.first(where: { $0["ID"] as? Int == id }),
              let width = property("DisplayWidth") as? Int,
              let height = property("DisplayHeight") as? Int else { return nil }
        let transport = property("Transport") as? [String: String]
        guard property("DPTimingModeId") as? Int == id else { return nil }
        return Self(active: active, width: width, height: height, transport: transport, revision: revision, path: path)
    }

    init?(active: [String: Any], width: Int, height: Int, transport: [String: String]?,
          revision: Int? = nil, path: String? = nil) {
        guard width > 0, height > 0,
              let horizontal = active["HorizontalAttributes"] as? [String: Any],
              let vertical = active["VerticalAttributes"] as? [String: Any],
              horizontal["Active"] as? Int == width,
              vertical["Active"] as? Int == height else { return nil }
        self.revision = revision
        self.path = path
        timingID = active["ID"] as? Int
        self.width = width
        self.height = height
        let rates = ["PreciseSyncRate", "SyncRate"].compactMap { vertical[$0] as? Int }
        refresh = rates.first(where: { $0 > 0 }).map { Double($0) / 65536 }
        self.transport = Self.connection(transport)
        let unsafe = Set(active["UnsafeColorElementIDs"] as? [Int] ?? [])
        let compressed = Set(active["DSCRequiredColorElementIDs"] as? [Int] ?? [])
        let colors = active["ColorModes"] as? [[String: Any]] ?? []
        var unique = Set<Int>()
        candidates = colors.compactMap { row -> SignalFormat? in
            guard let id = row["ID"] as? Int, row["IsVirtual"] as? Bool == false,
                  !unsafe.contains(id), unique.insert(id).inserted else { return nil }
            return SignalFormat(id: id, row: row, compressed: compressed.contains(id))
        }.sorted { $0.id < $1.id }
    }

    private static func connection(_ values: [String: String]?) -> String? {
        var segments = [String]()
        for key in ["Upstream", "Downstream"] {
            guard let name = values?[key], !name.isEmpty else { continue }
            let label = name == "DP" ? "DisplayPort" : name
            if segments.last != label { segments.append(label) }
        }
        return segments.isEmpty ? nil : segments.joined(separator: " → ")
    }

    var timing: String {
        let pixels = "\(width) × \(height)"
        guard let refresh else { return pixels }
        return pixels + " · " + refresh.formatted(.number.precision(.fractionLength(0...2))) + " Hz"
    }
}

// MARK: - IOAV 的 DynamicRange 表示信号电平。高动态范围由 EOTF 表达。
struct SignalFormat: Sendable, Identifiable {
    let id: Int
    let link: SignalMode?
    let encoding, depth, range, transfer, color: String
    let compressed: Bool

    init?(id: Int, row: [String: Any], compressed: Bool) {
        guard let codec = row["PixelEncoding"] as? Int, let bits = row["Depth"] as? Int, bits > 0,
              let levels = row["DynamicRange"] as? Int, let curve = row["EOTF"] as? Int else { return nil }
        self.id = id
        link = SignalMode.ioAV(depth: bits, levels: levels, transfer: curve, encoding: codec)
        self.compressed = compressed
        encoding = Self.encodings[codec] ?? "编码 \(codec)"
        depth = "\(bits) 位"
        range = [0: "全范围", 1: "有限范围"][levels] ?? "范围未知"
        transfer = [0: "SDR", 1: "HDR 伽马", 2: "HDR PQ", 3: "HDR HLG"][curve] ?? "曲线 \(curve)"
        color = (row["Colorimetry"] as? Int).map { Self.standards[$0] ?? "色彩标准 \($0)" } ?? "色彩标准未知"
    }

    private static let encodings = [
        0: "RGB 4:4:4", 1: "YCbCr 4:2:0", 2: "YCbCr 4:2:2", 3: "YCbCr 4:4:4",
        4: "杜比视界", 5: "杜比视界（HDMI）", 6: "YCbCr 4:2:2（DP）", 7: "YCbCr 4:2:2（HDMI）",
        8: "低延迟杜比视界 YCbCr 4:2:2", 9: "低延迟杜比视界 YCbCr 4:2:2（DP）",
        10: "低延迟杜比视界 YCbCr 4:2:2（HDMI）", 11: "低延迟杜比视界 YCbCr 4:4:4",
        12: "低延迟杜比视界 RGB 4:4:4"
    ]
    private static let standards = [
        0: "BT.601", 1: "BT.709", 2: "xvYCC601", 3: "xvYCC709", 4: "sYCC601",
        5: "Adobe YCC601", 6: "BT.2020 YcCbcCrc", 7: "BT.2020 YCbCr", 8: "杜比视界",
        9: "BT.2020 RGB", 10: "sRGB", 11: "scRGB", 12: "scRGB 定点", 13: "Adobe RGB",
        14: "DCI-P3 D65", 15: "DCI-P3 影院", 16: "默认 RGB"
    ]
}
