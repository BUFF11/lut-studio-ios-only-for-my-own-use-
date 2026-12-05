import Foundation
import Observation

@Observable
@MainActor
final class OnlineCatalogService {
    var songyingItems: [OnlineLUTItem] = []
    var customItems: [OnlineLUTItem] = []

    var isLoadingSongying = false
    var isLoadingCustom = false

    var songyingError: String?
    var customError: String?

    var downloadingIDs: Set<String> = []

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        return URLSession(configuration: config)
    }()

    private let canonicalSongyingCategories: [(id: String, name: String)] = [
        ("113", "LUT上新"),
        ("32", "人像"),
        ("33", "户外"),
        ("34", "室内")
    ]

    // MARK: - 松影俱乐部 (panasonicshuma.cn 实时公开 LUT 库)

    func fetchSongyingCatalog() async {
        guard !isLoadingSongying else { return }
        isLoadingSongying = true
        songyingError = nil
        defer { isLoadingSongying = false }

        do {
            var categories = canonicalSongyingCategories
            if let entryURL = URL(string: "https://www.panasonicshuma.cn/RealtimeLUTLibrary/list.aspx?lcid=113"),
               let (entryData, _) = try? await fetchData(from: entryURL),
               let entryHTML = String(data: entryData, encoding: .utf8) {
                let discovered = parseSongyingTablistCategories(from: entryHTML)
                let existingIDs = Set(categories.map(\.id))
                for cat in discovered where !existingIDs.contains(cat.id) {
                    categories.append(cat)
                }
            }

            var collected: [OnlineLUTItem] = []
            var seenIDs: Set<String> = []

            for cat in categories {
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
                songyingError = "暂未获取到松影俱乐部公开列表，请检查网络连接后下拉刷新。"
            } else {
                songyingItems = collected
            }
        }
    }

    private func parseSongyingTablistCategories(from html: String) -> [(id: String, name: String)] {
        let tablistPattern = #"<div\s+class=["']tablist["'][^>]*>([\s\S]*?)</div>"#
        guard let tabRegex = try? NSRegularExpression(pattern: tablistPattern, options: [.caseInsensitive]),
              let tabMatch = tabRegex.firstMatch(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html)),
              tabMatch.numberOfRanges >= 2,
              let tabRange = Range(tabMatch.range(at: 1), in: html) else {
            return []
        }

        let tabHTML = String(html[tabRange])
        let linkPattern = #"<a\b[^>]*href=['"](?:https://www\.panasonicshuma\.cn)?/RealtimeLUTLibrary/list\.aspx\?lcid=(\d+)['"][^>]*>(.*?)</a>"#
        guard let linkRegex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }

        var results: [(String, String)] = []
        var seen: Set<String> = []
        let nsRange = NSRange(tabHTML.startIndex..<tabHTML.endIndex, in: tabHTML)

        for match in linkRegex.matches(in: tabHTML, range: nsRange) {
            guard match.numberOfRanges >= 3,
                  let r1 = Range(match.range(at: 1), in: tabHTML),
                  let r2 = Range(match.range(at: 2), in: tabHTML) else { continue }
            let lcid = String(tabHTML[r1])
            let rawTitle = decodeHTMLEntities(stripHTML(String(tabHTML[r2])))
            if !lcid.isEmpty, !rawTitle.isEmpty, !seen.contains(lcid) {
                seen.insert(lcid)
                results.append((lcid, rawTitle))
            }
        }
        return results
    }

    private func parseSongyingItems(from html: String, categoryName: String, lcid: String) -> [OnlineLUTItem] {
        let liPattern = #"<li\s+data-small=["']([^"']+)["'][^>]*>([\s\S]*?)</li>"#
        guard let liRegex = try? NSRegularExpression(pattern: liPattern, options: [.caseInsensitive]) else {
            return []
        }

        let nsHTML = html as NSString
        let matches = liRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var items: [OnlineLUTItem] = []

        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let rawPreviewPath = nsHTML.substring(with: match.range(at: 1))
            let body = nsHTML.substring(with: match.range(at: 2))

            guard let downloadURLString = firstMatch(
                in: body,
                pattern: #"href=["'](https://oss\.panasonicshuma\.cn/[^"'<>]+\.(?:zip|cube|vlt))["']"#
            ), let downloadURL = encodedURL(from: downloadURLString) else {
                continue
            }

            let previewURL = buildSongyingPreviewURL(from: rawPreviewPath)

            let rawHeading = firstMatch(in: body, pattern: #"<h2[^>]*>([\s\S]*?)</h2>"#) ?? ""
            let cleanedHeading = decodeHTMLEntities(stripHTML(rawHeading))
            let (author, title) = splitAuthorAndTitle(
                from: cleanedHeading,
                fallbackTitle: downloadURL.deletingPathExtension().lastPathComponent
            )

            let rawDesc = firstMatch(in: body, pattern: #"<p[^>]*>([\s\S]*?)</p>"#) ?? ""
            let description = decodeHTMLEntities(stripHTML(rawDesc))

            let baseProfile = inferBaseProfile(title: title, description: description)
            let fileKey = downloadURL.lastPathComponent
            let stableID = "songying_\(lcid)_\(fileKey)"

            items.append(OnlineLUTItem(
                id: stableID,
                title: title,
                author: author,
                category: categoryName,
                baseProfile: baseProfile,
                description: description,
                previewURL: previewURL,
                downloadURL: downloadURL,
                sourceChannel: .songying
            ))
        }
        return items
    }

    private func splitAuthorAndTitle(from heading: String, fallbackTitle: String) -> (author: String, title: String) {
        let trimmed = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ("松影俱乐部", fallbackTitle)
        }

        let withoutBy: String
        if trimmed.lowercased().hasPrefix("by") {
            withoutBy = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            withoutBy = trimmed
        }

        let parts = withoutBy.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
        if parts.count == 2 {
            return (String(parts[0]), String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return ("松影俱乐部", withoutBy.isEmpty ? fallbackTitle : withoutBy)
    }

    private func inferBaseProfile(title: String, description: String) -> String {
        let combined = (title + " " + description).uppercased()
        if combined.contains("V-LOG") || combined.contains("VLOG") {
            return "V-Log"
        }
        if combined.contains("CNED") || combined.contains("CINELIKE") {
            return "CNED2"
        }
        if combined.contains("PORT") {
            return "PORT"
        }
        if combined.contains("709") {
            return "Rec.709"
        }
        return "STD"
    }

    private func buildSongyingPreviewURL(from rawPath: String) -> URL? {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fullString: String
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            fullString = trimmed
        } else if trimmed.hasPrefix("/") {
            fullString = "https://www.panasonicshuma.cn\(trimmed)"
        } else {
            fullString = "https://www.panasonicshuma.cn/RealtimeLUTLibrary/\(trimmed)"
        }
        return encodedURL(from: fullString)
    }

    private func encodedURL(from raw: String) -> URL? {
        if let direct = URL(string: raw) {
            return direct
        }
        if let encoded = raw.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            return URL(string: encoded)
        }
        return nil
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
        req.setValue("https://www.panasonicshuma.cn/", forHTTPHeaderField: "Referer")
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
                previewURL: previewStr.flatMap { encodedURL(from: $0) },
                downloadURL: dlStr.flatMap { encodedURL(from: $0) },
                sourceChannel: channel
            )
        }
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private func stripHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
