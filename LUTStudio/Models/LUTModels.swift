import Foundation

enum LUTFormat: String, Codable, CaseIterable, Hashable {
    case cube
    case vlt

    var displayLabel: String {
        rawValue.uppercased()
    }
}

struct LocalLUT: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var fileName: String
    var format: LUTFormat
    var author: String
    var baseProfile: String
    var description: String
    var tags: [String]
    var isFavorite: Bool
    var isBuiltIn: Bool
    var createdAt: Date
    var dimension: Int
    var sourceID: String?

    init(
        id: UUID = UUID(),
        name: String,
        fileName: String,
        format: LUTFormat,
        author: String = "",
        baseProfile: String = "STD",
        description: String = "",
        tags: [String] = [],
        isFavorite: Bool = false,
        isBuiltIn: Bool = false,
        createdAt: Date = Date(),
        dimension: Int = 33,
        sourceID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.format = format
        self.author = author
        self.baseProfile = baseProfile
        self.description = description
        self.tags = tags
        self.isFavorite = isFavorite
        self.isBuiltIn = isBuiltIn
        self.createdAt = createdAt
        self.dimension = dimension
        self.sourceID = sourceID
    }
}

enum OnlineLUTChannel: String, CaseIterable, Identifiable, Codable {
    case lumixArchive = "LUMIX 全部"
    case songying = "松影俱乐部"
    case customFeed = "自定义源"

    var id: String { rawValue }
}

struct OnlineLUTItem: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let author: String
    let category: String
    let baseProfile: String
    let description: String
    let previewURL: URL?
    let downloadURL: URL?
    let sourceChannel: OnlineLUTChannel
    let fileSizeText: String
    let genreName: String
    let styleName: String
    let countryName: String
    let scenes: [String]
    let downloads: Int
    let releasedAt: String
    let beforePreviewURL: URL?
    let afterPreviewURL: URL?

    init(
        id: String,
        title: String,
        author: String,
        category: String,
        baseProfile: String,
        description: String,
        previewURL: URL? = nil,
        downloadURL: URL? = nil,
        sourceChannel: OnlineLUTChannel,
        fileSizeText: String = "",
        genreName: String = "",
        styleName: String = "",
        countryName: String = "",
        scenes: [String] = [],
        downloads: Int = 0,
        releasedAt: String = "",
        beforePreviewURL: URL? = nil,
        afterPreviewURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.category = category
        self.baseProfile = baseProfile
        self.description = description
        self.previewURL = previewURL
        self.downloadURL = downloadURL
        self.sourceChannel = sourceChannel
        self.fileSizeText = fileSizeText
        self.genreName = genreName
        self.styleName = styleName
        self.countryName = countryName
        self.scenes = scenes
        self.downloads = downloads
        self.releasedAt = releasedAt
        self.beforePreviewURL = beforePreviewURL
        self.afterPreviewURL = afterPreviewURL
    }
}

struct CustomFeedConfig: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var urlString: String

    init(id: UUID = UUID(), name: String, urlString: String) {
        self.id = id
        self.name = name
        self.urlString = urlString
    }
}

struct GradeSettings: Codable, Equatable, Hashable {
    var baseLUTID: UUID?
    var baseIntensity: Double
    var lookLUTID: UUID?
    var lookIntensity: Double
    var exposure: Double
    var contrast: Double
    var highlights: Double
    var shadows: Double
    var temperature: Double
    var tint: Double
    var saturation: Double
    var grain: Double

    static let identity = GradeSettings(
        baseLUTID: nil,
        baseIntensity: 1.0,
        lookLUTID: nil,
        lookIntensity: 1.0,
        exposure: 0.0,
        contrast: 0.0,
        highlights: 0.0,
        shadows: 0.0,
        temperature: 0.0,
        tint: 0.0,
        saturation: 0.0,
        grain: 0.0
    )

    var hasLUT: Bool {
        (baseLUTID != nil && baseIntensity > 0.001) ||
        (lookLUTID != nil && lookIntensity > 0.001)
    }

    var hasAdjustments: Bool {
        abs(exposure) > 0.001 ||
        abs(contrast) > 0.001 ||
        abs(highlights) > 0.001 ||
        abs(shadows) > 0.001 ||
        abs(temperature) > 0.001 ||
        abs(tint) > 0.001 ||
        abs(saturation) > 0.001 ||
        grain > 0.001
    }

    var isModified: Bool {
        hasLUT || hasAdjustments
    }

    mutating func resetAdjustments() {
        exposure = 0.0
        contrast = 0.0
        highlights = 0.0
        shadows = 0.0
        temperature = 0.0
        tint = 0.0
        saturation = 0.0
        grain = 0.0
    }
}

struct PhotoEXIF: Codable, Equatable, Hashable {
    var make: String
    var model: String
    var lens: String
    var focalLength: String
    var aperture: String
    var shutterSpeed: String
    var iso: String
    var dateTaken: String
    var pixelWidth: Int
    var pixelHeight: Int

    static let empty = PhotoEXIF(
        make: "",
        model: "",
        lens: "",
        focalLength: "",
        aperture: "",
        shutterSpeed: "",
        iso: "",
        dateTaken: "",
        pixelWidth: 0,
        pixelHeight: 0
    )

    static let sample = PhotoEXIF(
        make: "Panasonic",
        model: "LUMIX S9",
        lens: "LUMIX S 35mm F1.8",
        focalLength: "35mm",
        aperture: "f/1.8",
        shutterSpeed: "1/250s",
        iso: "ISO 200",
        dateTaken: "2026-03-25",
        pixelWidth: 6000,
        pixelHeight: 4000
    )

    var brandDisplay: String {
        let upper = make.uppercased()
        if upper.contains("PANASONIC") { return "LUMIX" }
        if upper.contains("APPLE") { return "iPhone" }
        if upper.contains("SONY") { return "SONY" }
        if upper.contains("FUJIFILM") { return "FUJIFILM" }
        if upper.contains("CANON") { return "Canon" }
        if upper.contains("NIKON") { return "Nikon" }
        if upper.contains("LEICA") { return "LEICA" }
        return make.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var cameraDisplay: String {
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedModel.isEmpty { return brandDisplay }
        if trimmedModel.uppercased().hasPrefix("LUMIX") || trimmedModel.uppercased().hasPrefix("IPHONE") {
            return trimmedModel
        }
        let brand = brandDisplay
        if brand.isEmpty { return trimmedModel }
        return "\(brand) \(trimmedModel)"
    }

    func exposureSummary(separator: WatermarkSeparator = .space) -> String {
        let parts = [focalLength, aperture, shutterSpeed, iso]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: separator.stringValue)
    }
}

enum WatermarkTemplate: String, CaseIterable, Identifiable, Codable, Hashable {
    case none = "无边框"
    case classicBorder = "经典白边"
    case signatureBorder = "白边签名"
    case bigTitleOverlay = "大字叠加"
    case galleryDoubleLine = "画廊双行"
    case blurFrame = "高斯模糊画框"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .none: return "原图导出"
        case .classicBorder: return "底部信息栏 · 机型与参数"
        case .signatureBorder: return "留白边框 · 居中落款签名"
        case .bigTitleOverlay: return "画面内大字 · LUT 风格标题"
        case .galleryDoubleLine: return "四边画廊框 · 双行居中排版"
        case .blurFrame: return "模糊背景 · 悬浮卡片质感"
        }
    }
}

enum WatermarkSeparator: String, CaseIterable, Identifiable, Codable, Hashable {
    case space = "空格"
    case dot = "圆点 ·"
    case pipe = "竖线 |"

    var id: String { rawValue }

    var stringValue: String {
        switch self {
        case .space: return "   "
        case .dot: return " · "
        case .pipe: return " | "
        }
    }
}

enum PublishAspectRatio: String, CaseIterable, Identifiable, Codable, Hashable {
    case original = "原比例"
    case square1x1 = "1:1"
    case portrait3x4 = "3:4"
    case portrait4x5 = "4:5"
    case landscape16x9 = "16:9"

    var id: String { rawValue }

    var ratioValue: CGFloat? {
        switch self {
        case .original: return nil
        case .square1x1: return 1.0
        case .portrait3x4: return 3.0 / 4.0
        case .portrait4x5: return 4.0 / 5.0
        case .landscape16x9: return 16.0 / 9.0
        }
    }
}

struct WatermarkConfig: Codable, Equatable, Hashable {
    var template: WatermarkTemplate
    var aspectRatio: PublishAspectRatio
    var paddingPercent: Double
    var separator: WatermarkSeparator
    var darkTheme: Bool
    var showCamera: Bool
    var showLens: Bool
    var showEXIF: Bool
    var showLUTName: Bool
    var showSignature: Bool
    var customCamera: String
    var customLens: String
    var customEXIF: String
    var customLUTName: String
    var customAuthor: String
    var signatureText: String
    var titleText: String

    static let defaultConfig = WatermarkConfig(
        template: .classicBorder,
        aspectRatio: .original,
        paddingPercent: 6.0,
        separator: .dot,
        darkTheme: false,
        showCamera: true,
        showLens: true,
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
    )
}

struct WatermarkPreset: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var config: WatermarkConfig

    init(id: UUID = UUID(), name: String, config: WatermarkConfig) {
        self.id = id
        self.name = name
        self.config = config
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case discover = "发现"
    case local = "本地库"
    case studio = "调色"
    case watermark = "边框批量"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .discover: return "sparkles"
        case .local: return "cube.transparent"
        case .studio: return "slider.horizontal.3"
        case .watermark: return "photo.artframe"
        }
    }
}
