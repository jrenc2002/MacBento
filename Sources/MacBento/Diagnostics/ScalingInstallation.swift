/**
 * [INPUT]: DisplayOverride 提供数值型号和固定目录。ScalingPlan.Result 提供已验证的 XML。
 * [OUTPUT]: ScalingInstallation 核对已安装文件，生成安装、更新和移除请求。系统授权后逐字节复查。
 * [POS]: 只有缩放面板的确认操作可以调用 apply。普通导出、命令行和单元测试均不请求管理员权限。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import CryptoKit
import Foundation

struct ScalingInstallation {
    enum State: Equatable {
        case absent, managed(Data), conflict

        var installed: Bool {
            if case .managed = self { return true }
            return false
        }
    }

    enum Issue: String, LocalizedError {
        case conflict = "已有其他配置或文件已变动。请先检查原文件。"
        case noChange = "文件与当前配置相同。"
        case invalid = "无法生成有效的型号配置。"
        case cancelled = "已取消授权，未更改系统配置。"
        case denied = "写入没有完成。请检查管理员授权、目录权限及已有文件。"
        case unverified = "无法核对写入结果。请重新读取系统配置。"
        var errorDescription: String? { rawValue }
    }

    let model: DisplayOverride
    private static let sizeLimit = 48 * 1024

    // MARK: - 校验标记放在 XML 注释中。它不增加系统配置字段或个人偏好数据。
    private static func marked(_ data: Data) throws -> Data {
        guard let start = data.range(of: Data("<plist ".utf8))?.lowerBound else { throw Issue.invalid }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let marker = Data("<!-- MacBento scaling v1 \(digest) -->\n".utf8)
        var copy = data
        copy.insert(contentsOf: marker, at: start)
        guard copy.count <= sizeLimit else { throw Issue.invalid }
        return copy
    }

    func classify(_ data: Data) -> State {
        guard data.count <= Self.sizeLimit,
              let marker = data.range(of: Data("<!-- MacBento scaling v1 ".utf8)),
              let end = data.range(of: Data(" -->\n".utf8), in: marker.upperBound..<data.endIndex) else {
            return .conflict
        }
        var original = data
        original.removeSubrange(marker.lowerBound..<end.upperBound)
        guard (try? Self.marked(original)) == data,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["DisplayVendorID"] as? UInt32 == model.vendor,
              plist["DisplayProductID"] as? UInt32 == model.product else { return .conflict }
        return .managed(data)
    }

    func read() -> State {
        let url = model.installURL
        let manager = FileManager.default
        guard !manager.fileExists(atPath: url.appendingPathExtension("plist").path) else { return .conflict }
        do {
            let attrs = try manager.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let count = attrs[.size] as? Int, count <= Self.sizeLimit else { return .conflict }
            return classify(try Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .absent
        } catch { return .conflict }
    }

    struct Change {
        fileprivate let previous: State
        fileprivate let expected: State
        fileprivate let model: DisplayOverride
        let instructions: String

        var authorizationSource: String {
            let script = "cd /Library || exit 1\n" + instructions
            let quoted = script.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return """
            try
                do shell script "\(quoted)" with administrator privileges
                return "done"
            on error number n
                return n as string
            end try
            """
        }
    }

    func state(for result: ScalingPlan.Result) throws -> State {
        try model.validate(nil)
        guard model.product > 0 else { throw Issue.invalid }
        let data = try Self.marked(result.data)
        guard classify(data) == .managed(data) else { throw Issue.invalid }
        return .managed(data)
    }

    func change(from state: State, to result: ScalingPlan.Result?) throws -> Change {
        try model.validate(nil)
        guard model.product > 0 else { throw Issue.invalid }
        let expected = try result.map { try self.state(for: $0) } ?? .absent
        guard state != expected else { throw Issue.noChange }

        // MARK: - 脚本只接受十六进制型号和 Base64。文件名、原始文本和用户路径不进入命令。
        var script = """
        set -eu
        unset CDPATH
        umask 022
        owner=$(/usr/bin/id -u)
        check_directory() {
          [ "$(/usr/bin/stat -f '%u' .)" = "$owner" ] || exit 1
          mode=$(/usr/bin/stat -f '%Lp' .)
          [ "$((0$mode & 0022))" = 0 ] || exit 1
        }
        check_directory
        for part in Displays Contents Resources Overrides \(model.vendorFolder)
        do
          [ ! -L "$part" ] || exit 1
          if [ ! -d "$part" ]; then /bin/mkdir "$part"; fi
          cd -P "$part"
          check_directory
        done
        file=\(model.fileName)
        lock=".MacBento-$file.lock"
        /bin/mkdir -m 700 "$lock"
        trap '/bin/rm -f "$lock/new"; /bin/rmdir "$lock"' EXIT
        [ ! -L "$file" ] && [ ! -L "$file.plist" ] && [ ! -e "$file.plist" ] || exit 1

        """
        if case let .managed(next) = expected {
            script += """
            /usr/bin/printf '%s' '\(next.base64EncodedString())' | /usr/bin/base64 -D > "$lock/new"
            /usr/bin/plutil -lint "$lock/new" > /dev/null
            /bin/chmod 644 "$lock/new"

            """
        }
        switch state {
        case .absent:
            script += """
            [ ! -e "$file" ] || exit 1
            /bin/ln "$lock/new" "$file"
            """
        case let .managed(previous):
            guard classify(previous) == state else { throw Issue.conflict }
            script += """
            [ -f "$file" ] || exit 1
            /usr/bin/printf '%s' '\(previous.base64EncodedString())' | /usr/bin/base64 -D | /usr/bin/cmp -s - "$file"

            """
            script += result == nil ? "/bin/rm \"$file\"" : "/bin/mv -f \"$lock/new\" \"$file\""
        case .conflict:
            throw Issue.conflict
        }
        return Change(previous: state, expected: expected, model: model, instructions: script)
    }

    // MARK: - 目录固定为 /Library。单次授权由系统完成，应用不读取或保存管理员密码。
    func apply(_ change: Change) async throws {
        guard model == change.model, read() == change.previous else { throw Issue.conflict }
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-"]
            let input = Pipe(), output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(change.authorizationSource.utf8))
            try input.fileHandleForWriting.close()
            let reply = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let value = String(decoding: reply, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if value == "-128" { throw Issue.cancelled }
            guard process.terminationStatus == 0, value == "done" else { throw Issue.denied }
            guard read() == change.expected else { throw Issue.unverified }
        }.value
    }
}
