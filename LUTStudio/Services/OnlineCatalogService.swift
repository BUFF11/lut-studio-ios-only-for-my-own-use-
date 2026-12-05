import Foundation
import Observation

@Observable
@MainActor
final class OnlineCatalogService {
    var songyingItems: [OnlineLUTItem] = []
    var lumixItems: [OnlineLUTItem] = []
    var customItems: [OnlineLUTItem] = []

    var isLoadingSongying = false
    var isLoadingLumix = false
    var isLoadingCustom = false

    var songyingError: String?
    var lumixError: String?
    var customError: String?

    var downloadingIDs: Set<String> = []

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        return URLSession(configuration: config)
    }()

    // MARK: - 松影俱乐部 (panasonicshuma.cn public library)

    func fetchSongyingCatalog() async {
        guard !isLoadingSongying else { return }
        isLoadingSongying = true
        songyingError = nil
        defer { isLoadingSongying = false }

        do {
            guard let entryURL = URL(string: "https://www.panasonicshuma.cn/RealtimeLUTLibrary/list.aspx?lcid=113") else {
                return
            }
            let (entryData, _) = try await fetchData(from: entryURL)
            let entryHTML = String(data: entryData, encoding: .utf8) ?? ""

            var categories: [(id: String, name: String)] = parseSongyingCategories(from: entryHTML)
            if categories.isEmpty {
                categories = [
                    ("113", "25周年专属"),
                    ("32", "热门预设")
                ]
            }

            var collected: [OnlineLUTItem] = []
            var seenIDs: Set<String> = []

            for cat in categories.prefix(6) {
                guard let url = URL(string: "https://www.panasonicshuma.cn/RealtimeLUTLibrary/list.aspx?lcid=\(cat.id)") else {
                    continue
                }
                if let (data, _) = try? await fetchData(from: url),
                   let html = String(data: data, encoding: .utf8) {
                    let parsed = parseSongyingItems(from: html, categoryName: cat.name, lcid: cat.id)
                    for item in parsed where !seenIDs.contains(item.id) {
                        seenIDs.insert(item.id)
                        collected.append(item)
                    }
                }
            }

            if collected.isEmpty {
                songyingError = "暂未解析到松影俱乐部公开列表，请检查网络或稍后下拉刷新。"
            } else {
                songyingItems = collected
            }
        } catch {
            songyingError = "松影俱乐部加载失败：\(error.localizedDescription)"
        }
    }

    private func parseSongyingCategories(from html: String) -> [(id: String, name: String)] {
        let pattern = #"<a\b[^>]*href=["'](?:https://www\.panasonicshuma\.cn)?/RealtimeLUTLibrary/list\.aspx\?lcid=(\d+)["'][^>]*>(.*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var results: [(String, String)] = []
        var seen: Set<String> = []

        for match in regex.matches(in: html, range: nsRange) {
            guard match.numberOfRanges >= 3,
                  let r1 = Range(match.range(at: 1), in: html),
                  let r2 = Range(match.range(at: 2), in: html) else { continue }
            let lcid = String(html[r1])
            let rawTitle = stripHTML(String(html[r2]))
            if !lcid.isEmpty, !rawTitle.isEmpty, !seen.contains(lcid) {
                seen.insert(lcid)
                results.append((lcid, rawTitle))
            }
        }
        return results
    }

    private func parseSongyingItems(from html: String, categoryName: String, lcid: String) -> [OnlineLUTItem] {
        // Match download links to oss.panasonicshuma.cn and inspect surrounding HTML chunk for title/preview
        let linkPattern = #"href=["'](https://oss\.panasonicshuma\.cn/[^"'<>]+\.(?:zip|cube|vlt))["']"#
        guard let regex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]) else {
            return []
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var items: [OnlineLUTItem] = []

        for (index, match) in matches.enumerated() {
            guard match.numberOfRanges >= 2 else { continue }
            let downloadString = nsHTML.substring(with: match.range(at: 1))
            guard let downloadURL = URL(string: downloadString) else { continue }

            let contextStart = max(0, match.range.location - 1400)
            let contextLength = min(nsHTML.length - contextStart, 1800)
            let chunk = nsHTML.substring(with: NSRange(location: contextStart, length: contextLength))

            let previewURL = extractLastImageURL(in: chunk)
            let fileTitle = downloadURL.deletingPathExtension().lastPathComponent
            let title = extractTitle(in: chunk) ?? fileTitle
            let baseProfile = chunk.uppercased().contains("V-LOG") ? "V-Log" : "STD"

            let itemID = "songying_\(lcid)_\(index)_\(fileTitle)"
            items.append(OnlineLUTItem(
                id: itemID,
                title: title,
                author: "松影俱乐部",
                category: categoryName,
                baseProfile: baseProfile,
                description: "来自松影俱乐部公开 LUT 库（\(categoryName)）。",
                previewURL: previewURL,
                downloadURL: downloadURL,
                sourceChannel: .songying
            ))
        }
        return items
    }

    // MARK: - LUMIX 社区 (lumix-base.jpn.panasonic.com/lutapi/v2/)

    func fetchLumixCommunity() async {
        guard !isLoadingLumix else { return }
        isLoadingLumix = true
        lumixError = nil
        defer { isLoadingLumix = false }

        let candidateEndpoints = [
            "https://lumix-base.jpn.panasonic.com/lutapi/v2/luts?sort=ranking&limit=30",
            "https://lumix-base.jpn.panasonic.com/lutapi/v2/luts?sort=latest&limit=30",
            "https://lumix-base.jpn.panasonic.com/lutapi/v2/ranking",
            "https://lumix-base.jpn.panasonic.com/lutapi/v2/latest"
        ]

        for endpoint in candidateEndpoints {
            guard let url = URL(string: endpoint) else { continue }
            do {
                let (data, response) = try await fetchData(from: url)
                if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                    let parsed = parseFlexibleJSONCatalog(data: data, channel: .lumixCommunity)
                    if !parsed.isEmpty {
                        lumixItems = parsed
                        return
                    }
                }
            } catch {
                continue
            }
        }

        if lumixItems.isEmpty {
            lumixError = "LUMIX 社区公开接口当前不可达或需官方客户端鉴权，建议使用「松影俱乐部」或「自定义源」。"
        }
    }

    // MARK: - 自定义 JSON 源

    func fetchCustomFeeds(_ feeds: [CustomFeedConfig]) async {
        guard !feeds.isEmpty else {
            customItems = []
            customError = nil
            return
        }
        guard !isLoadingCustom else { return }
        isLoadingCustom = true
        customError = nil
        defer { isLoadingCustom = false }

        var all: [OnlineLUTItem] = []
        for feed in feeds {
            guard let url = URL(string: feed.urlString) else { continue }
            do {
                let (data, _) = try await fetchData(from: url)
                let items = parseFlexibleJSONCatalog(data: data, channel: .customFeed, fallbackCategory: feed.name)
                all.append(contentsOf: items)
            } catch {
                customError = "源「\(feed.name)」加载失败：\(error.localizedDescription)"
            }
        }
        customItems = all
    }

    // MARK: - Download & Install

    @discardableResult
    func downloadAndInstall(_ item: OnlineLUTItem, into store: LUTStore) async throws -> [LocalLUT] {
        guard let url = item.downloadURL else {
            throw NSError(domain: "LUTStudio", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "该条目暂无可用的下载链接。"
            ])
        }
        downloadingIDs.insert(item.id)
        defer { downloadingIDs.remove(item.id) }

        let (data, _) = try await fetchData(from: url)
        let installed = try store.installDownloadedData(
            data,
            suggestedFileName: url.lastPathComponent,
            meta: item
        )
        store.showToast("已下载并安装「\(item.title)」")
        return installed
    }

    // MARK: - Helpers

    private func fetchData(from url: URL) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        return try await session.data(for: req)
    }

    private func parseFlexibleJSONCatalog(
        data: Data,
        channel: OnlineLUTChannel,
        fallbackCategory: String = "精选"
    ) -> [OnlineLUTItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let rawList: [[String: Any]]
        if let arr = root as? [[String: Any]] {
            rawList = arr
        } else if let dict = root as? [String: Any] {
            if let arr = dict["items"] as? [[String: Any]] {
                rawList = arr
            } else if let arr = dict["luts"] as? [[String: Any]] {
                rawList = arr
            } else if let arr = dict["data"] as? [[String: Any]] {
                rawList = arr
            } else {
                rawList = []
            }
        } else {
            rawList = []
        }

        return rawList.enumerated().compactMap { idx, dict in
            let title = (dict["title"] as? String) ?? (dict["name"] as? String) ?? ""
            guard !title.isEmpty else { return nil }
            let id = (dict["id"] as? String) ?? "\(channel.rawValue)_\(idx)_\(title)"
            let author = (dict["author"] as? String)
                ?? ((dict["creator"] as? [String: Any])?["name"] as? String)
                ?? (dict["creator"] as? String)
                ?? "创作者"
            let category = (dict["category"] as? String) ?? (dict["cat"] as? String) ?? fallbackCategory
            let baseProfile = (dict["baseProfile"] as? String) ?? (dict["base_style"] as? String) ?? "STD"
            let desc = (dict["description"] as? String) ?? (dict["desc"] as? String) ?? ""

            let previewStr = (dict["previewUrl"] as? String) ?? (dict["thumbnail"] as? String) ?? (dict["preview"] as? String)
            let dlStr = (dict["downloadUrl"] as? String) ?? (dict["lut_url"] as? String) ?? (dict["url"] as? String)

            return OnlineLUTItem(
                id: id,
                title: title,
                author: author,
                category: category,
                baseProfile: baseProfile,
                description: desc,
                previewURL: previewStr.flatMap { URL(string: $0) },
                downloadURL: dlStr.flatMap { URL(string: $0) },
                sourceChannel: channel
            )
        }
    }

    private func extractLastImageURL(in chunk: String) -> URL? {
        let pattern = #"src=["']([^"']+\.(?:jpg|jpeg|png|webp))["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = chunk as NSString
        let matches = regex.matches(in: chunk, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last, last.numberOfRanges >= 2 else { return nil }
        let raw = ns.substring(with: last.range(at: 1))
        if raw.hasPrefix("http") {
            return URL(string: raw)
        }
        if raw.hasPrefix("/") {
            return URL(string: "https://www.panasonicshuma.cn\(raw)")
        }
        return URL(string: "https://www.panasonicshuma.cn/RealtimeLUTLibrary/\(raw)")
    }

    private func extractTitle(in chunk: String) -> String? {
        let pattern = #"<(?:h[1-6]|div|span|p)[^>]*class=["'][^"']*(?:title|name)[^"']*["'][^>]*>(.*?)</(?:h[1-6]|div|span|p)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = chunk as NSString
        if let match = regex.matches(in: chunk, range: NSRange(location: 0, length: ns.length)).last,
           match.numberOfRanges >= 2 {
            let text = stripHTML(ns.substring(with: match.range(at: 1)))
            if !text.isEmpty { return text }
        }
        return nil
    }

    private func stripHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
