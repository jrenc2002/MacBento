/**
 * [INPUT]: 工作区的原生尺寸标志、VirtualStore 的在线实体屏清单和 CameraArea 已知面板。
 * [OUTPUT]: VirtualMatch 分别给出整块面板、摄像头下方区域和自定比例的首选桌面尺寸。仅显式选择时向草稿追加关联。
 * [POS]: 虚拟屏创建页的纯计算。宽高比以精确整数倍换算，保留刷新率与编辑中的其他模式。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct VirtualMatch: Identifiable, Equatable {
    typealias Size = (width: Int, height: Int)
    let uuid, name: String
    let width, height: Int
    var belowCamera = false

    var id: String { "\(uuid)/\(width)x\(height)" }
    var title: String {
        let suffix = belowCamera ? " · 摄像头下方" : ""
        return "\(name)\(suffix) · \(width) × \(height)"
    }

    static func options(_ screens: [DisplayInfo], physical: [String: String]) -> [Self] {
        let counts = Dictionary(grouping: screens, by: \.uuid)
        var choices: [Self] = []
        for screen in screens {
            guard !screen.uuid.isEmpty, counts[screen.uuid]?.count == 1, let name = physical[screen.uuid],
                  let w = screen.scaleReference?.nativeWidth, let h = screen.scaleReference?.nativeHeight,
                  (1...16384).contains(w), (1...16384).contains(h) else { continue }
            choices.append(Self(uuid: screen.uuid, name: name, width: w, height: h))
            if screen.builtIn, let bottom = CameraArea.belowCameraHeight(width: w, height: h) {
                choices.append(Self(uuid: screen.uuid, name: name, width: w, height: bottom, belowCamera: true))
            }
        }
        return choices
    }

    func mode(hiDPI: Bool) -> Size? {
        Self.custom(width: width, height: height, longEdge: max(width, height) / (hiDPI ? 2 : 1), hiDPI: hiDPI)
    }

    // MARK: - 虚拟屏系统接口只接受整数尺寸。选取最接近期望长边的整数倍，不单独舍入短边。
    static func custom(width: Int, height: Int, longEdge: Int, hiDPI: Bool) -> Size? {
        let limit = hiDPI ? 8192 : 16384
        guard (1...16384).contains(width), (1...16384).contains(height),
              (200...limit).contains(longEdge) else { return nil }
        let divisor = Int(VirtualMode.divisor(UInt32(width), UInt32(height)))
        let w = width / divisor, h = height / divisor
        let longer = max(w, h)
        let minimum = 1 + 199 / min(w, h)
        let maximum = limit / longer
        guard minimum <= maximum else { return nil }
        let multiple = max(minimum, min(maximum, (longEdge + longer / 2) / longer))
        return (w * multiple, h * multiple)
    }
}

extension VirtualDraft {
    mutating func apply(_ size: VirtualMatch.Size, associate source: VirtualMatch?) {
        setPrimary(width: size.width, height: size.height)
        if let source { profile.link.members[source.uuid] = source.name }
    }
}
