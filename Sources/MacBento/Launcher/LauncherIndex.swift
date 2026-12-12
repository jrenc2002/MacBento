/**
 * [INPUT]: 文件系统提供应用包的公开名称和标识。UserDefaults 只存用户收藏的标识。
 * [OUTPUT]: LauncherIndex 按名称、拼音和首字母排序匹配结果，维护当前键盘选择。
 * [POS]: 启动页的本地索引。建立索引时不取图标、不启动应用，关闭页面即可释放。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation

struct LauncherItem: Identifiable, Sendable {
    let id: String
    let name: String
    let url: URL
    private let terms: [String]
    private let initials: [String]

    init(id: String, name: String, url: URL, aliases: [String] = []) {
        self.id = id
        self.name = name
        self.url = url
        var full = Set<String>()
        var short = Set<String>()
        for label in Set([name, url.deletingPathExtension().lastPathComponent] + aliases) {
            full.insert(Self.normalize(label))
            let latin = label.unicodeScalars.contains(where: { $0.properties.isIdeographic })
                ? label.applyingTransform(.mandarinToLatin, reverse: false) ?? label : label
            full.insert(Self.normalize(latin))
            let words = latin.split { !$0.isLetter && !$0.isNumber }
            if words.count > 1 { short.insert(Self.normalize(String(words.compactMap(\.first)))) }
        }
        terms = full.filter { !$0.isEmpty }
        initials = Array(short)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX")).filter { !$0.isWhitespace }
    }

    func rank(_ word: String) -> Int? {
        if terms.contains(word) { return 0 }
        if terms.contains(where: { $0.hasPrefix(word) }) { return 1 }
        if initials.contains(word) { return 2 }
        if initials.contains(where: { $0.hasPrefix(word) }) { return 3 }
        if terms.contains(where: { $0.contains(word) }) { return 4 }
        return nil
    }
}

struct LauncherIndex {
    private static let favoriteKey = "LauncherFavorites"
    private var items: [LauncherItem] = []
    private(set) var favorites: Set<String>
    private(set) var results: [LauncherItem] = []
    private(set) var selection: String?
    var query = "" { didSet { filter() } }
    var favoritesOnly = false { didSet { filter() } }

    init(defaults: UserDefaults = .standard) {
        favorites = Set(defaults.stringArray(forKey: Self.favoriteKey) ?? [])
    }

    // MARK: - 先选系统应用，再选公共和个人目录中的同标识副本。
    static var roots: [URL] {
        [URL(fileURLWithPath: "/System/Applications"),
         URL(fileURLWithPath: "/Applications"),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    static func scan(roots: [URL] = roots) async -> [LauncherItem] {
        var seen = Set<String>()
        var apps: [LauncherItem] = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .localizedNameKey]
        for root in roots {
            for directory in [root, root.appendingPathComponent("Utilities")] {
                guard let urls = try? FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
                ) else { continue }
                for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    if Task.isCancelled { return [] }
                    guard url.pathExtension.lowercased() == "app",
                          let info = try? url.resourceValues(forKeys: keys),
                          info.isDirectory == true, info.isSymbolicLink != true,
                          let metadata = CFBundleCopyInfoDictionaryForURL(url as CFURL) as? [String: Any],
                          metadata["CFBundlePackageType"] as? String == "APPL" else { continue }
                    let identifier = metadata["CFBundleIdentifier"] as? String
                    let id = identifier.flatMap { $0.isEmpty ? nil : $0.lowercased() } ?? url.path
                    guard seen.insert(id).inserted else { continue }
                    let filename = url.deletingPathExtension().lastPathComponent
                    var name = info.localizedName ?? filename
                    if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
                    let aliases = ["CFBundleDisplayName", "CFBundleName"].compactMap { metadata[$0] as? String }
                    apps.append(LauncherItem(id: id, name: name, url: url, aliases: aliases))
                }
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - 匹配时保留同分项原有的名称顺序。输入新词后回到首项。
    mutating func replace(with apps: [LauncherItem]) {
        items = apps
        filter(preserving: selection)
    }

    mutating func toggleFavorite(_ id: String, defaults: UserDefaults = .standard) {
        if !favorites.insert(id).inserted { favorites.remove(id) }
        defaults.set(favorites.sorted(), forKey: Self.favoriteKey)
        filter(preserving: selection)
    }

    private mutating func filter(preserving previous: String? = nil) {
        let words = query.split(whereSeparator: \.isWhitespace).map { LauncherItem.normalize(String($0)) }
        let candidates = favoritesOnly ? items.filter { favorites.contains($0.id) } : items
        if words.isEmpty {
            results = candidates
        } else {
            var ranked: [(item: LauncherItem, score: Int)] = []
            for item in candidates {
                let scores = words.compactMap(item.rank)
                if scores.count == words.count { ranked.append((item, scores.reduce(0, +))) }
            }
            results = ranked.sorted { $0.score < $1.score }.map(\.item)
        }
        selection = results.contains { $0.id == previous } ? previous : results.first?.id
    }

    var selected: LauncherItem? { results.first { $0.id == selection } }

    mutating func move(by delta: Int) {
        guard let index = results.firstIndex(where: { $0.id == selection }) else { return }
        selection = results[min(results.count - 1, max(0, index + delta))].id
    }
}
