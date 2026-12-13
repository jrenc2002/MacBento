/**
 * [INPUT]: 接收模式、收藏、原生宽度与 ModeInspection 的渲染位数。不查询设备。
 * [OUTPUT]: ModeFilter 按多选项和搜索词筛出同序的模式，区分自动与精确刷新率。
 * [POS]: 模式浏览器与离线测量共用的纯筛选器。格式化结果只保留到本次搜索结束。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct ModeFilter: Equatable {
    enum Density: String, CaseIterable {
        case all = "全部", high = "HiDPI", low = "LoDPI"
    }

    var query = ""
    var density = Density.all
    var aspects: Set<String> = []
    var rates: Set<Int> = []
    var depths: Set<Int> = []
    var favoritesOnly = false

    var configured: Set<DisplayMode>?

    func results(in modes: [DisplayMode], favorites: Set<String>, nativeWidth: Int? = nil,
                 inspections: [DisplayMode: ModeInspection] = [:]) -> [DisplayMode] {
        if self == ModeFilter() { return modes }
        var text = query.lowercased()
        if text.contains("％") { text = text.replacingOccurrences(of: "％", with: "%") }
        if text.contains("×") || text.contains("*") || (text.contains("x") && text.contains(where: \.isWhitespace)) {
            text = text.replacingOccurrences(of: #"(?<=[0-9])\s*[x×*]\s*(?=[0-9])"#, with: "x",
                                              options: .regularExpression)
        }
        let terms = text.split(whereSeparator: \.isWhitespace)
        let words = terms.filter { !$0.hasSuffix("%") }
        var magnification: (percent: Double, precision: Double)?
        for term in terms where term.hasSuffix("%") {
            let digits = term.dropLast().replacingOccurrences(of: ",", with: ".")
            guard magnification == nil, !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == "." }),
                  let value = Double(digits), value.isFinite, value > 0 else { return [] }
            let decimals = digits.firstIndex(of: ".").map { digits.distance(from: $0, to: digits.endIndex) - 1 } ?? 0
            guard decimals <= 1 else { return [] }
            magnification = (value, decimals == 0 ? 1 : 10)
        }
        // 同一刷新率可覆盖数百个不同尺寸。每次搜索只格式化一次，不跨页面缓存。
        var ratesByValue = [Int: String]()
        return modes.filter { mode in
            if let configured, !configured.contains(mode) { return false }
            if let request = magnification {
                guard let nativeWidth, nativeWidth > 0, mode.width > 0 else { return false }
                let actual = Double(nativeWidth) * 100 / Double(mode.width)
                guard (actual * request.precision).rounded() == (request.percent * request.precision).rounded()
                else { return false }
            }
            if favoritesOnly && !favorites.contains(mode.id) { return false }
            if density != .all && (density == .high) != mode.hiDPI { return false }
            if !rates.isEmpty && !rates.contains(mode.milliHz) { return false }
            if !aspects.isEmpty && !aspects.contains(Self.ratio(mode)) { return false }
            if !depths.isEmpty {
                guard let depth = inspections[mode]?.depth, depths.contains(depth) else { return false }
            }
            guard !words.isEmpty else { return true }
            let dimensions = "\(mode.width)x\(mode.height) \(mode.pixelWidth)x\(mode.pixelHeight)"
            let densityName = mode.hiDPI ? "hidpi" : "lodpi"
            return words.allSatisfy { term in
                if dimensions.contains(term) || densityName.contains(term) { return true }
                let rate: String
                if let label = ratesByValue[mode.milliHz] {
                    rate = label
                } else {
                    rate = mode.rate.replacingOccurrences(of: " ", with: "").lowercased()
                    ratesByValue[mode.milliHz] = rate
                }
                return rate.contains(term) || Self.ratio(mode).contains(term)
            }
        }
    }

    static func ratio(_ mode: DisplayMode) -> String {
        let w = mode.width, h = mode.height
        guard w > 0, h > 0 else { return "未知" }
        // 部分缩放模式会舍入一行或一列，例如 1366 × 768 和 1710 × 1068。
        let landscape = w >= h
        let long = Double(max(w, h)), short = Double(min(w, h))
        for (x, y) in [(16, 9), (16, 10), (4, 3), (3, 2), (21, 9), (32, 9)] {
            if abs(short - long * Double(y) / Double(x)) < 1 {
                return landscape ? "\(x):\(y)" : "\(y):\(x)"
            }
        }
        var a = w, b = h
        while b != 0 { (a, b) = (b, a % b) }
        return "\(w / a):\(h / a)"
    }
}
