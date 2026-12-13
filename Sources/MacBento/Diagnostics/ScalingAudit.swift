/**
 * [INPUT]: ScalingInstallation 复核磁盘快照与型号。ScalingAvailability 归一化系统模式的方向和渲染像素。
 * [OUTPUT]: ScalingAudit 按已安装的每种尺寸和密度核对当前可用性，保留未识别条目的原始位置。
 * [POS]: 缩放面板、模式浏览器与只读命令共用的核验逻辑。只解读已核验文件，不读取草稿或推断模式的来源。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ScalingAudit {
    typealias Size = DisplayOverride.Size

    struct Row: Identifiable {
        var id: Size { size }
        let size: Size
        // 未请求的密度为 nil，不能计入缺失数。
        let high: Bool?
        let standard: Bool?
    }

    let rows: [Row]
    let name: String?
    let unknownIndices: [Int]
    let readOnly: Bool
    var highCount: Int { rows.filter { $0.high == true }.count }
    var standardCount: Int { rows.filter { $0.standard == true }.count }
    var missingCount: Int {
        rows.reduce(0) { $0 + ($1.high == false ? 1 : 0) + ($1.standard == false ? 1 : 0) }
    }
    var unknownCount: Int { unknownIndices.count }

    init?(model: DisplayOverride, state: ScalingInstallation.State, modes: [DisplayMode], rotated: Bool) {
        self.init(model: model, state: state, available: ScalingAvailability(modes: modes, rotated: rotated))
    }

    init?(model: DisplayOverride, state: ScalingInstallation.State, available: ScalingAvailability) {
        guard case let .managed(data) = state,
              ScalingInstallation(model: model).classify(data) == state,
              let file = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }

        let label = file["DisplayProductName"] as? String
        name = label
        let entries = file["scale-resolutions"]
        var high = Set<Size>()
        var standard = Set<Size>()
        var unknown = [Int]()
        // 未识别的内容留在原始快照，拒绝用新草稿覆盖。位置从 1 开始。
        for (index, item) in (entries as? [Any] ?? []).enumerated() {
            guard let bytes = item as? Data, let request = Self.decode(bytes) else {
                unknown.append(index + 1)
                continue
            }
            if request.high { high.insert(request.size) } else { standard.insert(request.size) }
        }
        let sizes = high.union(standard).sorted { ($0.width, $0.height) < ($1.width, $1.height) }
        rows = sizes.map { size in
            Row(size: size,
                high: high.contains(size) ? available.high.contains(size) : nil,
                standard: standard.contains(size) ? available.standard.contains(size) : nil)
        }
        unknownIndices = unknown
        let knownKeys = ["DisplayVendorID", "DisplayProductID", "DisplayProductName", "scale-resolutions"]
        let invalidType = (entries != nil && !(entries is [Any])) ||
            (file["DisplayProductName"] != nil && label == nil)
        let empty = sizes.isEmpty && label?.isEmpty != false
        readOnly = invalidType || empty || !unknown.isEmpty || !Set(file.keys).isSubset(of: knownKeys)
    }

    // MARK: - 只取配置和系统的交集。保留该尺寸实际可用的每种刷新率。
    func matchingModes(in modes: [DisplayMode], rotated: Bool) -> Set<DisplayMode> {
        let requests = Dictionary(uniqueKeysWithValues: rows.map { ($0.size, $0) })
        return Set(modes.filter { mode in
            guard let entry = ScalingAvailability.normalize(mode, rotated: rotated),
                  let row = requests[entry.size] else { return false }
            return (entry.high ? row.high : row.standard) == true
        })
    }

    // MARK: - 复用编码器逐字节比对。不能仅凭长度或双倍尺寸猜测标志。
    private static func decode(_ data: Data) -> (size: Size, high: Bool)? {
        guard data.count == 12 || data.count == 16 else { return nil }
        let (w, h) = data.withUnsafeBytes { bytes in
            (Int(bytes.loadUnaligned(as: UInt32.self).bigEndian),
             Int(bytes.loadUnaligned(fromByteOffset: 4, as: UInt32.self).bigEndian))
        }
        if let size = Size(width: w, height: h), size.encoded(as: .standard) == data {
            return (size, false)
        }
        guard let size = Size(width: w / 2, height: h / 2),
              size.encoded(as: .highDensity) == data || size.encoded(as: .compatible) == data else { return nil }
        return (size, true)
    }
}
