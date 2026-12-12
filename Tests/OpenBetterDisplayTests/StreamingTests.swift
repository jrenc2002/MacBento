/**
 * [INPUT]: 使用合成颜色和内存色表，不读取屏幕
 * [OUTPUT]: 验证画面的几何变换、像素颜色和色表校验
 * [POS]: 防止串流的图像处理回归，独立于窗口和录屏授权
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CoreImage
import XCTest
@testable import OpenBetterDisplay

final class StreamingTests: XCTestCase {
    private let identity = """
    # 红色通道变化最快
    TITLE "identity"
    LUT_3D_SIZE 2
    DOMAIN_MIN 0 0 0
    DOMAIN_MAX 1 1 1
    0 0 0
    1 0 0
    0 1 0
    1 1 0
    0 0 1
    1 0 1
    0 1 1
    1 1 1 # 白色
    """

    func testCubeConversion() throws {
        let cube = try StreamCube(name: "identity.cube", text: identity)
        XCTAssertEqual(cube.dimension, 2)
        XCTAssertEqual(cube.data.count, 8 * 4 * MemoryLayout<Float>.stride)
        XCTAssertEqual(cube.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)[4..<8]) },
                       [1, 0, 0, 1])
    }

    func testPixelOutput() throws {
        let cube = try StreamCube(name: "identity.cube", text: identity)
        let bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        let red = CIImage(color: .red).cropped(to: bounds)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        try XCTSkipIf(context.createCGImage(red, from: bounds) == nil, "当前环境无法渲染 Core Image 测试图。")
        func pixel(_ mode: StreamImage.ColorMode) -> [UInt8] {
            var result = [UInt8](repeating: 0, count: 4)
            let image = StreamImage(color: mode, cube: cube).render(red, in: bounds)
            context.render(image, toBitmap: &result, rowBytes: 4,
                           bounds: CGRect(x: 8, y: 8, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return result
        }
        XCTAssertEqual(pixel(.custom), [255, 0, 0, 255])
        XCTAssertEqual(pixel(.invert), [0, 255, 255, 255])
    }

    func testRejectsInvalidTablesWithoutAllocatingUntrustedSizes() {
        for text in [String(identity.dropLast(15)), identity + "\n1 0 0",
                     identity.replacingOccurrences(of: "1 1 1", with: "nan 1 1"),
                     identity.replacingOccurrences(of: "DOMAIN_MIN 0", with: "DOMAIN_MIN -1"),
                     "LUT_3D_SIZE 65535", "", "0 0 0"] {
            XCTAssertThrowsError(try StreamCube(name: "bad.cube", text: text))
        }
    }

    func testCenteringCroppingAndMirroring() {
        let source = CGRect(x: 8, y: 10, width: 200, height: 100)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        var style = StreamImage()
        XCTAssertEqual(source.applying(style.transform(from: source, to: bounds)),
                       CGRect(x: 0, y: 25, width: 100, height: 50))
        style.fill = true
        XCTAssertEqual(source.applying(style.transform(from: source, to: bounds)),
                       CGRect(x: -50, y: 0, width: 200, height: 100))
        style.flipX = true
        style.flipY = true
        XCTAssertEqual(source.origin.applying(style.transform(from: source, to: bounds)),
                       CGPoint(x: 150, y: 100))
    }
}
