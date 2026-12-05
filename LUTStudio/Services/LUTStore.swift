import Foundation
import Observation
import UIKit

@Observable
@MainActor
final class LUTStore {
    var luts: [LocalLUT] = []
    var watermarkPresets: [WatermarkPreset] = []
    var customFeeds: [CustomFeedConfig] = []

    // Active studio session state
    var selectedTab: AppTab = .studio
    var gradeSettings: GradeSettings = .identity
    var watermarkConfig: WatermarkConfig = .defaultConfig
    var activePhotoData: Data?
    var activePhotoEXIF: PhotoEXIF = .empty
    var activeVideoURL: URL?

    // Toast notification
    var toastMessage: String?

    private let rootDirectory: URL
    private let lutsDirectory: URL
    private let libraryJSONURL: URL
    private let presetsJSONURL: URL
    private let feedsJSONURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.rootDirectory = docs.appendingPathComponent("LUTStudio", isDirectory: true)
        self.lutsDirectory = rootDirectory.appendingPathComponent("LUTs", isDirectory: true)
        self.libraryJSONURL = rootDirectory.appendingPathComponent("library.json")
        self.presetsJSONURL = rootDirectory.appendingPathComponent("presets.json")
        self.feedsJSONURL = rootDirectory.appendingPathComponent("feeds.json")

        try? FileManager.default.createDirectory(at: lutsDirectory, withIntermediateDirectories: true)
        loadAll()
    }

    func fileURL(for lut: LocalLUT) -> URL {
        lutsDirectory.appendingPathComponent(lut.fileName)
    }

    func parsedLUT(for id: UUID?) -> ParsedLUT? {
        guard let id, let lut = luts.first(where: { $0.id == id }) else { return nil }
        return ColorGradeEngine.shared.parsedLUT(for: lut, fileURL: fileURL(for: lut))
    }

    func lutName(for id: UUID?) -> String? {
        guard let id else { return nil }
        return luts.first(where: { $0.id == id })?.name
    }

    var allTags: [String] {
        let set = Set(luts.flatMap(\.tags))
        return set.sorted()
    }

    // MARK: - Persistence

    private func loadAll() {
        if let data = try? Data(contentsOf: libraryJSONURL),
           let decoded = try? JSONDecoder().decode([LocalLUT].self, from: data) {
            self.luts = decoded
        }

        let seeded = BuiltInLUTGenerator.seedIfNeeded(into: lutsDirectory, existing: luts)
        if !seeded.isEmpty {
            luts.append(contentsOf: seeded)
            saveLibrary()
        }

        if let data = try? Data(contentsOf: presetsJSONURL),
           let decoded = try? JSONDecoder().decode([WatermarkPreset].self, from: data) {
            self.watermarkPresets = decoded
        } else {
            self.watermarkPresets = [
                WatermarkPreset(name: "LUMIX 经典白边", config: .defaultConfig),
                WatermarkPreset(name: "暗夜极简签名", config: WatermarkConfig(
                    template: .signatureBorder,
                    aspectRatio: .portrait4x5,
                    paddingPercent: 8.0,
                    separator: .dot,
                    darkTheme: true,
                    showCamera: true,
                    showLens: false,
                    showEXIF: true,
                    showLUTName: true,
                    showSignature: true,
                    customCamera: "",
                    customLens: "",
                    customEXIF: "",
                    customLUTName: "",
                    customAuthor: "",
                    signatureText: "Shot on LUMIX",
                    titleText: ""
                ))
            ]
            savePresets()
        }

        if let data = try? Data(contentsOf: feedsJSONURL),
           let decoded = try? JSONDecoder().decode([CustomFeedConfig].self, from: data) {
            self.customFeeds = decoded
        }
    }

    private func saveLibrary() {
        if let data = try? JSONEncoder().encode(luts) {
            try? data.write(to: libraryJSONURL, options: .atomic)
        }
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(watermarkPresets) {
            try? data.write(to: presetsJSONURL, options: .atomic)
        }
    }

    private func saveFeeds() {
        if let data = try? JSONEncoder().encode(customFeeds) {
            try? data.write(to: feedsJSONURL, options: .atomic)
        }
    }

    // MARK: - Import & Install

    @discardableResult
    func importFile(at url: URL) throws -> [LocalLUT] {
        let needsStop = url.startAccessingSecurityScopedResource()
        defer {
            if needsStop { url.stopAccessingSecurityScopedResource() }
        }

        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()
        let baseTitle = url.deletingPathExtension().lastPathComponent

        if ext == "zip" {
            let extracted = try ZipExtractor.extractLUTFiles(from: data)
            var imported: [LocalLUT] = []
            for file in extracted {
                let fExt = (file.fileName as NSString).pathExtension.lowercased()
                let title = (file.fileName as NSString).deletingPathExtension
                if let item = try? installLUTData(
                    file.data,
                    fileExtension: fExt,
                    name: title,
                    author: "本地导入",
                    baseProfile: inferBaseProfile(from: title),
                    description: "",
                    tags: ["导入"],
                    sourceID: nil
                ) {
                    imported.append(item)
                }
            }
            if imported.isEmpty {
                throw ZipExtractorError.noLUTFilesFound
            }
            showToast("成功导入 \(imported.count) 个 LUT")
            return imported
        } else if ext == "cube" || ext == "vlt" {
            let item = try installLUTData(
                data,
                fileExtension: ext,
                name: baseTitle,
                author: "本地导入",
                baseProfile: inferBaseProfile(from: baseTitle),
                description: "",
                tags: ["导入"],
                sourceID: nil
            )
            showToast("已导入「\(item.name)」")
            return [item]
        } else {
            throw NSError(domain: "LUTStudio", code: 100, userInfo: [
                NSLocalizedDescriptionKey: "仅支持 .cube、.vlt 或包含它们的 .zip 文件。"
            ])
        }
    }

    @discardableResult
    func installDownloadedData(
        _ data: Data,
        suggestedFileName: String,
        meta: OnlineLUTItem
    ) throws -> [LocalLUT] {
        let ext = (suggestedFileName as NSString).pathExtension.lowercased()
        if ext == "zip" || data.starts(with: [0x50, 0x4B]) {
            let extracted = try ZipExtractor.extractLUTFiles(from: data)
            var installed: [LocalLUT] = []
            for (idx, file) in extracted.enumerated() {
                let fExt = (file.fileName as NSString).pathExtension.lowercased()
                let displayName = extracted.count == 1
                    ? meta.title
                    : "\(meta.title) - \((file.fileName as NSString).deletingPathExtension)"
                if let item = try? installLUTData(
                    file.data,
                    fileExtension: fExt,
                    name: displayName,
                    author: meta.author,
                    baseProfile: meta.baseProfile,
                    description: meta.description,
                    tags: [meta.category].filter { !$0.isEmpty },
                    sourceID: idx == 0 ? meta.id : "\(meta.id)_\(idx)"
                ) {
                    installed.append(item)
                }
            }
            if installed.isEmpty {
                throw ZipExtractorError.noLUTFilesFound
            }
            return installed
        }

        let resolvedExt = (ext == "vlt" || ext == "cube") ? ext : "cube"
        let item = try installLUTData(
            data,
            fileExtension: resolvedExt,
            name: meta.title,
            author: meta.author,
            baseProfile: meta.baseProfile,
            description: meta.description,
            tags: [meta.category].filter { !$0.isEmpty },
            sourceID: meta.id
        )
        return [item]
    }

    private func installLUTData(
        _ data: Data,
        fileExtension: String,
        name: String,
        author: String,
        baseProfile: String,
        description: String,
        tags: [String],
        sourceID: String?
    ) throws -> LocalLUT {
        let parsed = try LUTParser.parse(data: data, fileExtension: fileExtension)
        let format: LUTFormat = fileExtension.lowercased() == "vlt" ? .vlt : .cube
        let id = UUID()
        let storedFileName = "\(id.uuidString).\(format.rawValue)"
        let destination = lutsDirectory.appendingPathComponent(storedFileName)
        try data.write(to: destination, options: .atomic)

        let finalName = (parsed.title?.isEmpty == false && name.isEmpty) ? parsed.title! : name
        let lut = LocalLUT(
            id: id,
            name: finalName.isEmpty ? "未命名 LUT" : finalName,
            fileName: storedFileName,
            format: format,
            author: author,
            baseProfile: baseProfile.isEmpty ? "STD" : baseProfile,
            description: description,
            tags: tags,
            isFavorite: false,
            isBuiltIn: false,
            dimension: parsed.dimension,
            sourceID: sourceID
        )
        luts.insert(lut, at: 0)
        saveLibrary()
        return lut
    }

    private func inferBaseProfile(from name: String) -> String {
        let upper = name.uppercased()
        if upper.contains("V-LOG") || upper.contains("VLOG") {
            return "V-Log"
        }
        return "STD"
    }

    // MARK: - Library Mutations

    func toggleFavorite(_ lut: LocalLUT) {
        guard let idx = luts.firstIndex(where: { $0.id == lut.id }) else { return }
        luts[idx].isFavorite.toggle()
        saveLibrary()
    }

    func updateTags(for lut: LocalLUT, tags: [String]) {
        guard let idx = luts.firstIndex(where: { $0.id == lut.id }) else { return }
        luts[idx].tags = tags
        saveLibrary()
    }

    func deleteLUT(_ lut: LocalLUT) {
        guard !lut.isBuiltIn else {
            showToast("内置基础 LUT 不可删除")
            return
        }
        let url = fileURL(for: lut)
        try? FileManager.default.removeItem(at: url)
        ColorGradeEngine.shared.invalidateCache(for: lut.id)
        luts.removeAll { $0.id == lut.id }
        if gradeSettings.baseLUTID == lut.id { gradeSettings.baseLUTID = nil }
        if gradeSettings.lookLUTID == lut.id { gradeSettings.lookLUTID = nil }
        saveLibrary()
    }

    // MARK: - Studio Assignments

    func assignAsBaseLUT(_ lut: LocalLUT) {
        gradeSettings.baseLUTID = lut.id
        gradeSettings.baseIntensity = 1.0
        selectedTab = .studio
        showToast("已设为底层 LUT：\(lut.name)")
    }

    func assignAsLookLUT(_ lut: LocalLUT) {
        gradeSettings.lookLUTID = lut.id
        gradeSettings.lookIntensity = 1.0
        selectedTab = .studio
        showToast("已设为风格 LUT：\(lut.name)")
    }

    func setActivePhoto(data: Data) {
        activeVideoURL = nil
        activePhotoData = data
        activePhotoEXIF = EXIFReader.read(from: data)
    }

    func setActiveVideo(url: URL) {
        activePhotoData = nil
        activePhotoEXIF = .empty
        activeVideoURL = url
    }

    // MARK: - Watermark Presets & Custom Feeds

    func saveWatermarkPreset(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        watermarkPresets.insert(WatermarkPreset(name: trimmed, config: watermarkConfig), at: 0)
        savePresets()
        showToast("已保存预设「\(trimmed)」")
    }

    func deleteWatermarkPreset(_ preset: WatermarkPreset) {
        watermarkPresets.removeAll { $0.id == preset.id }
        savePresets()
    }

    func addCustomFeed(name: String, urlString: String) {
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return }
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        customFeeds.append(CustomFeedConfig(
            name: displayName.isEmpty ? "自定义 LUT 源" : displayName,
            urlString: trimmedURL
        ))
        saveFeeds()
    }

    func removeCustomFeed(_ feed: CustomFeedConfig) {
        customFeeds.removeAll { $0.id == feed.id }
        saveFeeds()
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            if self?.toastMessage == message {
                self?.toastMessage = nil
            }
        }
    }
}
