/**
 * [INPUT]: 读取 RGB 显示配置、StreamCube 已验证的三维样本及色相与饱和度。
 * [OUTPUT]: RetouchProfile 生成经 ColorSync 验证的 ICC 字节，不写文件或切换显示器。
 * [POS]: Color 的离线配置生成器。保留原显示器的原色和曲线，只在输出方向叠加调色。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import ColorSync
import Foundation
import simd

struct RetouchProfile {
    var saturation = 1.0
    var hue = 0.0
    var cube: StreamCube?
    var strength = 1.0

    var isNeutral: Bool { saturation == 1 && hue == 0 && (cube == nil || strength == 0) }

    enum Issue: LocalizedError {
        case unsupported, conversion, flat, changed

        var errorDescription: String? {
            switch self {
            case .unsupported: return "请先选择支持矩阵和曲线的 RGB 配置，例如显示器原始配置、sRGB 或 Display P3。"
            case .conversion: return "ColorSync 未通过转换检查。已保留原配置。"
            case .flat: return "色表使黑白对比过低，无法安全试用。"
            case .changed: return "显示器或色彩配置已更换，请重新生成。"
            }
        }
    }

    func generate(from data: Data, name: String) throws -> Data {
        guard data.startIndex == 0, data.count >= 128, data[12..<24] == Data("mntrRGB XYZ ".utf8),
              let base = ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue(),
              let linear = ColorSyncProfileCreateMutableCopy(base)?.takeRetainedValue(),
              let output = ColorSyncProfileCreateMutableCopy(base)?.takeRetainedValue()
        else { throw Issue.unsupported }
        for tag in ["A2B0", "B2A0", "D2B0", "B2D0"] where ColorSyncProfileContainsTag(base, tag as CFString) {
            throw Issue.unsupported
        }
        let matrix = try Self.primaries(base)
        for channel in ["r", "g", "b"] {
            let tag = (channel + "TRC") as CFString
            guard ColorSyncProfileContainsTag(base, tag) else { throw Issue.unsupported }
            // 将基础配置中的三条曲线暂换为恒等曲线。交给系统求正向与反向采样值。
            ColorSyncProfileSetTag(linear, tag, (Data("curv".utf8) + Data(count: 8)) as CFData)
            ColorSyncProfileRemoveTag(output, tag)
            ColorSyncProfileRemoveTag(output, (channel + "XYZ") as CFString)
        }
        let count = 2048
        let ramp = (0..<count).flatMap { Array(repeating: Float($0) / Float(count - 1), count: 3) }
        let encode = try Self.convert(ramp, from: linear, to: base)
        let decode = try Self.convert(ramp, from: base, to: linear)
        let scale = 65535.0 / 32768.0  // ICC 的 PCS XYZ 用 0x8000 表示 1.0。
        let forward = ICCTable.build(matrix: matrix_identity_double3x3, curves: decode, side: 2) { point, _ in
            (matrix * point) / scale
        }
        let backward = try outputTable(matrix: matrix.inverse * scale, curves: encode)
        ColorSyncProfileSetTag(output, "A2B0" as CFString, forward as CFData)
        ColorSyncProfileSetTag(output, "B2A0" as CFString, backward as CFData)
        if ColorSyncProfileContainsTag(output, "dscm" as CFString) {
            ColorSyncProfileRemoveTag(output, "dscm" as CFString)
        }
        let title = ICCTable.title(name, version: data[8])
        ColorSyncProfileSetTag(output, "desc" as CFString, title as CFData)
        guard let serialized = ColorSyncProfileCopyData(output, nil)?.takeRetainedValue() as Data?,
              let result = ColorSyncProfileCreate(serialized as CFData, nil)?.takeRetainedValue(),
              ColorSyncProfileVerify(result, nil, nil) else { throw Issue.conversion }

        // 走完真实转换路径，拒绝白色和黑色映射成同一亮度的配置。
        let ends = try Self.convert([0, 0, 0, 1, 1, 1], from: base, to: result)
        let weights: SIMD3<Float> = [0.2126, 0.7152, 0.0722]
        let difference = SIMD3<Float>(ends.suffix(3)) - SIMD3<Float>(ends.prefix(3))
        guard abs(simd_dot(difference, weights)) > 0.15 else { throw Issue.flat }
        return serialized
    }

    // MARK: - 显示器原色与颜色转换

    private static func primaries(_ profile: ColorSyncProfile) throws -> simd_double3x3 {
        func column(_ name: String) throws -> SIMD3<Double> {
            guard let bytes = ColorSyncProfileCopyTag(profile, name as CFString)?.takeRetainedValue() as Data?,
                  bytes.count >= 20, bytes.prefix(4) == Data("XYZ ".utf8) else { throw Issue.unsupported }
            return SIMD3<Double>((0..<3).map { index in
                let raw = bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8 + 4 * index, as: Int32.self) }
                return Double(Int32(bigEndian: raw)) / 65536
            })
        }
        let matrix = try simd_double3x3(column("rXYZ"), column("gXYZ"), column("bXYZ"))
        guard abs(matrix.determinant) > 0.001 else { throw Issue.unsupported }
        return matrix
    }

    static func convert(_ pixels: [Float], from source: ColorSyncProfile, to target: ColorSyncProfile) throws -> [Float] {
        func stage(_ profile: ColorSyncProfile, _ tag: CFString) -> [String: Any] {
            [kColorSyncProfile.takeUnretainedValue() as String: profile,
             kColorSyncRenderingIntent.takeUnretainedValue() as String: kColorSyncRenderingIntentRelative.takeUnretainedValue(),
             kColorSyncTransformTag.takeUnretainedValue() as String: tag]
        }
        let steps = [stage(source, kColorSyncTransformDeviceToPCS.takeUnretainedValue()),
                     stage(target, kColorSyncTransformPCSToDevice.takeUnretainedValue())]
        guard let transform = ColorSyncTransformCreate(steps as CFArray, nil)?.takeRetainedValue()
        else { throw Issue.conversion }
        var result = [Float](repeating: 0, count: pixels.count)
        let stride = pixels.count * MemoryLayout<Float>.stride
        guard ColorSyncTransformConvert(transform, pixels.count / 3, 1, &result, kColorSync32BitFloat, 0, stride,
                                        pixels, kColorSync32BitFloat, 0, stride, nil),
              result.allSatisfy(\.isFinite) else { throw Issue.conversion }
        return result
    }

    // MARK: - 三维色表

    private func outputTable(matrix: simd_double3x3, curves: [Float]) throws -> Data {
        let side = cube?.dimension ?? 33
        let samples = cube?.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard (2...65).contains(side), saturation.isFinite, hue.isFinite, strength.isFinite,
              (0..<3).allSatisfy({ simd_reduce_max(simd_abs(matrix[$0])) < 32767 })
        else { throw Issue.unsupported }
        let axis = simd_normalize(SIMD3<Double>(repeating: 1))
        let rotation = simd_quatd(angle: hue * .pi / 180, axis: axis)
        let weights = SIMD3<Double>(0.2126, 0.7152, 0.0722)
        return ICCTable.build(matrix: matrix, curves: curves, side: side) { point, index in
            var color = point
            if let samples {
                let mapped = SIMD3<Double>(Double(samples[index]), Double(samples[index + 1]), Double(samples[index + 2]))
                color += (mapped - color) * strength
            }
            let gray = SIMD3<Double>(repeating: simd_dot(color, weights))
            return gray + rotation.act(color - gray) * saturation
        }
    }
}

// 以 ICC.1 的 lut16Type 编码矩阵、输入曲线、三维网格和恒等输出曲线。
private enum ICCTable {
    static func build(matrix: simd_double3x3, curves: [Float], side: Int,
                      sample: (SIMD3<Double>, Int) -> SIMD3<Double>) -> Data {
        var data = Data("mft2".utf8) + Data(count: 4) + Data([3, 3, UInt8(side), 0])
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
        func unit(_ value: Double) { append(UInt16((max(0, min(1, value)) * 65535).rounded())) }
        for row in 0..<3 {
            for col in 0..<3 { append(Int32((matrix[col, row] * 65536).rounded())) }
        }
        append(UInt16(curves.count / 3))
        append(UInt16(2))
        for channel in 0..<3 {
            for i in stride(from: channel, to: curves.count, by: 3) { unit(Double(curves[i])) }
        }
        // ICC 的蓝色变化最快，.cube 的红色变化最快。
        for r in 0..<side {
            for g in 0..<side {
                for b in 0..<side {
                    let point = SIMD3<Double>(Double(r), Double(g), Double(b)) / Double(side - 1)
                    let result = sample(point, 4 * ((b * side + g) * side + r))
                    unit(result.x)
                    unit(result.y)
                    unit(result.z)
                }
            }
        }
        for _ in 0..<3 { unit(0); unit(1) }
        return data
    }

    static func title(_ name: String, version: UInt8) -> Data {
        func number(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
        if version >= 4 {
            let encoded = name.data(using: .utf16BigEndian) ?? Data()
            var tag = Data("mluc".utf8) + Data(count: 4) + number(1) + number(12)
            tag += Data("enUS".utf8) + number(encoded.count) + number(28) + encoded
            return tag
        }
        let ascii = Data(name.utf8) + Data([0])
        return Data("desc".utf8) + Data(count: 4) + number(ascii.count) + ascii + Data(count: 78)
    }
}
