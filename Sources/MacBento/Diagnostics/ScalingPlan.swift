/**
 * [INPUT]: 接收面板原生尺寸、用户填写的逻辑边界、固定宽度或放大率步长、单独指定的尺寸和型号名称。
 * [OUTPUT]: ScalingPlan 按宽度或放大率生成并合并尺寸，标注重复项并编码。ScalingAvailability 按逻辑与渲染像素精确核对两种密度。
 * [POS]: 预览和安装使用同一个计算结果。待编辑的文本可以为空，绝不把未确认的模式当成可用模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ScalingPlan: Equatable, Codable {
    typealias Size = DisplayOverride.Size
    static let limit = 256
    static let magnificationSteps = [1, 2, 5]

    struct Row: Equatable, Codable, Identifiable {
        var id = UUID()
        var width = ""
        var height = ""
        var size: Size? {
            guard let w = Int(width), let h = Int(height) else { return nil }
            return Size(width: w, height: h)
        }
    }

    enum Issue: String, LocalizedError {
        case missingNative = "未读到原生尺寸。请填写面板的宽和高。"
        case invalid = "请填写正整数。留空或填写 0 使用默认边界。"
        case bounds = "最大尺寸必须大于最小尺寸。"
        case range = "这个范围无法容纳两个同比例尺寸。请扩大范围或减小步长。"
        case tooMany = "最多生成 256 个尺寸。请缩小范围或增大步长。"
        case overflow = "尺寸过大，无法编码双倍像素。"
        case invalidName = "显示名称最多 128 个字符，不能包含控制字符。"
        var errorDescription: String? { rawValue }
    }

    var flexible = false
    var panel = Row()
    var minimum = Row()
    var maximum = Row()
    var step = 32
    // 旧草稿没有此项，沿用已保存的像素步长。
    var magnificationStep: Int?
    var custom = [Row]()
    var includeStandard = true
    var name = ""

    func panelSize(native: Size?) -> Size? {
        panel.width.isEmpty && panel.height.isEmpty ? native : panel.size
    }

    struct Result {
        let sizes: [Size]
        let data: Data
        var repeated = Set<Size>()
    }

    func prepare(for model: DisplayOverride, native: Size?) throws -> Result {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard label.count <= 128, label.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw Issue.invalidName
        }
        var sizes = Set(flexible ? try generated(native: native) : [])
        var repeated = Set<Size>()
        for row in custom {
            if let size = row.size {
                if !sizes.insert(size).inserted { repeated.insert(size) }
            } else if let w = Int(row.width), let h = Int(row.height), w > 0, h > 0 { throw Issue.overflow }
            else if [row.width, row.height].contains(where: {
                !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } && Int($0) == nil
            }) { throw Issue.overflow }
        }
        guard sizes.count <= Self.limit else { throw Issue.tooMany }
        let ordered = sizes.sorted { ($0.width, $0.height) < ($1.width, $1.height) }
        let formats: [DisplayOverride.Encoding] = includeStandard ? [.highDensity, .standard] : [.highDensity]
        let data = try model.encode(record: nil, sizes: ordered, formats: formats, name: label)
        return Result(sizes: ordered, data: data, repeated: repeated)
    }

    // MARK: - 所有边界都在面板未旋转时计算。避免把当前渲染尺寸当成面板物理尺寸。
    private func generated(native: Size?) throws -> [Size] {
        guard let basis = panelSize(native: native) else {
            throw Issue.missingNative
        }
        func bound(_ text: String, default value: Int) throws -> Int {
            if text.isEmpty { return value }
            guard let n = Int(text), n >= 0 else { throw Issue.invalid }
            guard n <= Int(UInt32.max / 2) else { throw Issue.overflow }
            return n == 0 ? value : n
        }
        let minW = try bound(minimum.width, default: max(1, basis.width / 3))
        let maxW = try bound(maximum.width, default: basis.width)
        let minH = try bound(minimum.height, default: 1)
        let maxH = try bound(maximum.height, default: Int(UInt32.max / 2))
        guard minW < maxW, minH < maxH, (1...Int(UInt32.max / 2)).contains(step) else { throw Issue.bounds }
        let ratio = Double(basis.height) / Double(basis.width)
        // 用高度约束裁剪宽度区间。只遍历可生成的宽度，避免极大输入拖住主线程。
        let start = max(minW, Int(ceil((Double(minH) - 0.5) / ratio)))
        let stop = min(maxW, Int(ceil((Double(maxH) + 0.5) / ratio)) - 1)
        guard start < stop else { throw Issue.range }
        let widths: [Int]
        if let spacing = magnificationStep {
            widths = try Self.percentWidths(basis: basis.width, within: start...stop, spacing: spacing)
        } else {
            let offset = (start - minW + step - 1) / step
            let first = minW + step * offset
            guard first < stop else { throw Issue.range }
            guard (stop - first) / step < Self.limit else { throw Issue.tooMany }
            widths = Array(stride(from: first, through: stop, by: step))
        }
        var sizes: [Size] = []
        for w in widths {
            let h = Int((Double(w) * ratio).rounded())
            if (minH...maxH).contains(h), let size = Size(width: w, height: h) { sizes.append(size) }
        }
        guard sizes.count >= 2 else { throw Issue.range }
        return sizes
    }

    // MARK: - 放大率为面板宽度除以桌面宽度。先按百分比定位，再按桌面宽度取整。
    // 设 N = 面板宽度 × 200。宽度 w 对应 N/(2w+1) < p ≤ N/(2w-1)。
    // 每轮直接跳过会产生相同宽度的百分比。极窄桌面也只遍历不同尺寸。
    private static func percentWidths(basis: Int, within bounds: ClosedRange<Int>, spacing: Int) throws -> [Int] {
        guard magnificationSteps.contains(spacing) else { throw Issue.invalid }
        let numerator = basis * 200
        func last(atLeast width: Int) -> Int { numerator / (2 * width - 1) / spacing }
        var index = last(atLeast: bounds.upperBound + 1) + 1
        let end = last(atLeast: bounds.lowerBound)
        var widths: [Int] = []
        while index <= end {
            guard widths.count < limit else { throw Issue.tooMany }
            let percent = index * spacing
            let width = (numerator + percent) / (2 * percent)
            widths.append(width)
            index = last(atLeast: width) + 1
        }
        return widths
    }
}

struct ScalingAvailability {
    private(set) var high = Set<DisplayOverride.Size>()
    private(set) var standard = Set<DisplayOverride.Size>()

    static func normalize(_ mode: DisplayMode, rotated: Bool) -> (size: DisplayOverride.Size, high: Bool)? {
        guard let size = DisplayOverride.Size(width: rotated ? mode.height : mode.width,
                                             height: rotated ? mode.width : mode.height) else { return nil }
        if mode.pixelWidth == mode.width * 2, mode.pixelHeight == mode.height * 2 { return (size, true) }
        if mode.pixelWidth == mode.width, mode.pixelHeight == mode.height { return (size, false) }
        return nil
    }

    init(modes: [DisplayMode], rotated: Bool) {
        for mode in modes {
            guard let request = Self.normalize(mode, rotated: rotated) else { continue }
            if request.high { high.insert(request.size) } else { standard.insert(request.size) }
        }
    }

    func status(_ size: DisplayOverride.Size) -> String {
        switch (high.contains(size), standard.contains(size)) {
        case (true, true): "HiDPI 和标准"
        case (true, false): "HiDPI"
        case (false, true): "仅标准"
        case (false, false): "尚未提供"
        }
    }
}
