import SwiftUI
import PhotosUI
import AVKit
import AVFoundation
import CoreImage
import UniformTypeIdentifiers

private struct MovieTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("lutstudio_input_\(UUID().uuidString).\(received.file.pathExtension)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

struct StudioView: View {
    @Environment(LUTStore.self) private var store

    @State private var pickerItem: PhotosPickerItem?
    @State private var splitCompareMode = false
    @State private var controlMode = 0 // 0 = 双层 LUT, 1 = 基础微调

    @State private var originalPreview: UIImage?
    @State private var gradedPreview: UIImage?
    @State private var basePreviewCI: CIImage?

    @State private var player: AVPlayer?
    @State private var videoUpdateTask: Task<Void, Never>?

    @State private var isExporting = false
    @State private var exportProgress: Double = 0.0

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            VStack(spacing: 0) {
                previewStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)

                controlDock(settings: $bindableStore.gradeSettings)
                    .background(Color(white: 0.09))
            }
            .navigationTitle("调色对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    PhotosPicker(
                        selection: $pickerItem,
                        matching: .any(of: [.images, .videos])
                    ) {
                        Label("选素材", systemImage: "photo.on.rectangle.angled")
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.activeVideoURL == nil {
                        Button {
                            splitCompareMode.toggle()
                        } label: {
                            Image(systemName: splitCompareMode ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
                        }
                        .accessibilityLabel("切换分屏对比")
                    }

                    Button {
                        Task { await exportCurrentMedia() }
                    } label: {
                        if isExporting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("导出")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isExporting || (store.activePhotoData == nil && store.activeVideoURL == nil))
                }
            }
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadPickedItem(newItem) }
            }
            .onChange(of: store.activePhotoData) { _, _ in
                preparePhotoPreview()
            }
            .onChange(of: store.activeVideoURL) { _, newURL in
                prepareVideoPreview(url: newURL)
            }
            .onChange(of: store.gradeSettings) { _, _ in
                if store.activeVideoURL != nil {
                    scheduleVideoCompositionUpdate()
                } else {
                    renderPhotoPreview()
                }
            }
            .onAppear {
                if basePreviewCI == nil {
                    preparePhotoPreview()
                }
            }
            .overlay {
                if isExporting {
                    ZStack {
                        Color.black.opacity(0.65).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView(value: store.activeVideoURL != nil ? exportProgress : nil)
                                .frame(width: 180)
                                .tint(Color.accentColor)
                            Text(store.activeVideoURL != nil
                                 ? "正在硬件导出视频 \(Int((exportProgress * 100).rounded()))%…"
                                 : "正在导出高清成片到相册…")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                        }
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }

    // MARK: - Preview Stage

    @ViewBuilder
    private var previewStage: some View {
        if let _ = store.activeVideoURL, let player {
            VideoPlayer(player: player)
                .overlay(alignment: .topLeading) {
                    Text("视频实时预览")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .padding(12)
                }
        } else if let orig = originalPreview, let graded = gradedPreview {
            ZStack(alignment: .bottomLeading) {
                SplitCompareView(
                    originalImage: orig,
                    gradedImage: graded,
                    splitMode: splitCompareMode
                )

                if store.activePhotoData == nil {
                    Text("内置测试样张 · 点击左上角「选素材」导入你的照片或视频")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .padding(10)
                } else if !store.activePhotoEXIF.cameraDisplay.isEmpty || !store.activePhotoEXIF.exposureSummary().isEmpty {
                    let info = [store.activePhotoEXIF.cameraDisplay, store.activePhotoEXIF.exposureSummary(separator: .dot)]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    Text(info)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .padding(10)
                }
            }
        } else {
            ProgressView()
        }
    }

    // MARK: - Control Dock

    private func controlDock(settings: Binding<GradeSettings>) -> some View {
        VStack(spacing: 10) {
            HStack {
                Picker("面板", selection: $controlMode) {
                    Text("双层 LUT").tag(0)
                    Text("基础微调").tag(1)
                }
                .pickerStyle(.segmented)

                if store.activePhotoData != nil {
                    Button {
                        store.selectedTab = .watermark
                    } label: {
                        Label("加边框", systemImage: "photo.artframe")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.accentColor)
                }
            }
            .padding(.horizontal)
            .padding(.top, 10)

            if controlMode == 0 {
                dualLUTControls(settings: settings)
            } else {
                basicAdjustmentsControls(settings: settings)
            }
        }
        .frame(height: 255)
    }

    private func dualLUTControls(settings: Binding<GradeSettings>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Base LUT row
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("底层 LUT（如 V-Log 还原）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            Button("不使用底层 LUT") {
                                settings.wrappedValue.baseLUTID = nil
                            }
                            ForEach(store.luts) { lut in
                                Button {
                                    settings.wrappedValue.baseLUTID = lut.id
                                } label: {
                                    HStack {
                                        Text("\(lut.name) (\(lut.baseProfile))")
                                        if settings.wrappedValue.baseLUTID == lut.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(store.lutName(for: settings.wrappedValue.baseLUTID) ?? "未选择")
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.1), in: Capsule())
                        }
                    }

                    if settings.wrappedValue.baseLUTID != nil {
                        SliderRow(
                            title: "底层强度",
                            value: settings.baseIntensity,
                            range: 0...1,
                            defaultValue: 1.0,
                            isPercent: true
                        )
                    }
                }
                .padding(.horizontal)

                Divider().opacity(0.25).padding(.horizontal)

                // Look LUT strip
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("风格 LUT")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if settings.wrappedValue.lookLUTID != nil {
                            Text(store.lutName(for: settings.wrappedValue.lookLUTID) ?? "")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            lutChip(title: "原色", badge: nil, isSelected: settings.wrappedValue.lookLUTID == nil) {
                                settings.wrappedValue.lookLUTID = nil
                            }
                            ForEach(store.luts) { lut in
                                lutChip(
                                    title: lut.name,
                                    badge: lut.baseProfile,
                                    isSelected: settings.wrappedValue.lookLUTID == lut.id
                                ) {
                                    settings.wrappedValue.lookLUTID = lut.id
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    if settings.wrappedValue.lookLUTID != nil {
                        SliderRow(
                            title: "风格强度",
                            value: settings.lookIntensity,
                            range: 0...1,
                            defaultValue: 1.0,
                            isPercent: true
                        )
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func lutChip(title: String, badge: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isSelected ? Color.accentColor : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .foregroundStyle(isSelected ? .white : .primary)
        }
    }

    private func basicAdjustmentsControls(settings: Binding<GradeSettings>) -> some View {
        ScrollView {
            VStack(spacing: 6) {
                HStack {
                    Text("双击参数数值可归零")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("重置基础微调") {
                        settings.wrappedValue.resetAdjustments()
                    }
                    .font(.caption.weight(.medium))
                    .disabled(!settings.wrappedValue.hasAdjustments)
                }

                SliderRow(title: "曝光", value: settings.exposure, range: -2.0...2.0)
                SliderRow(title: "对比度", value: settings.contrast, range: -0.5...0.5)
                SliderRow(title: "高光抑制", value: settings.highlights, range: 0.0...1.0)
                SliderRow(title: "阴影提亮", value: settings.shadows, range: -0.5...1.0)
                SliderRow(title: "色温", value: settings.temperature, range: -1.0...1.0)
                SliderRow(title: "色调", value: settings.tint, range: -1.0...1.0)
                SliderRow(title: "饱和度", value: settings.saturation, range: -1.0...1.0)
                SliderRow(title: "胶片颗粒", value: settings.grain, range: 0.0...1.0, isPercent: true)
            }
            .padding(.horizontal)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Media Loading & Rendering

    private func loadPickedItem(_ item: PhotosPickerItem) async {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            if let movie = try? await item.loadTransferable(type: MovieTransferable.self) {
                store.setActiveVideo(url: movie.url)
                return
            }
        }
        if let data = try? await item.loadTransferable(type: Data.self) {
            store.setActivePhoto(data: data)
        } else {
            store.showToast("无法读取所选素材")
        }
    }

    private func preparePhotoPreview() {
        player?.pause()
        player = nil

        if let data = store.activePhotoData,
           let ci = ColorGradeEngine.shared.makePreviewCIImage(from: data, maxDimension: 1440) {
            basePreviewCI = ci
            originalPreview = ColorGradeEngine.shared.renderUIImage(from: ci)
            renderPhotoPreview()
        } else {
            let demo = SampleCardGenerator.makeSampleUIImage()
            originalPreview = demo
            basePreviewCI = CIImage(image: demo)
            renderPhotoPreview()
        }
    }

    private func renderPhotoPreview() {
        guard let base = basePreviewCI else { return }
        let baseLUT = store.parsedLUT(for: store.gradeSettings.baseLUTID)
        let lookLUT = store.parsedLUT(for: store.gradeSettings.lookLUTID)
        let out = ColorGradeEngine.shared.apply(
            to: base,
            settings: store.gradeSettings,
            baseLUT: baseLUT,
            lookLUT: lookLUT
        )
        gradedPreview = ColorGradeEngine.shared.renderUIImage(from: out)
    }

    private func prepareVideoPreview(url: URL?) {
        guard let url else {
            player?.pause()
            player = nil
            return
        }
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        self.player = avPlayer
        scheduleVideoCompositionUpdate()
        avPlayer.play()
    }

    private func scheduleVideoCompositionUpdate() {
        videoUpdateTask?.cancel()
        guard let url = store.activeVideoURL, let player else { return }
        let settings = store.gradeSettings
        let baseLUT = store.parsedLUT(for: settings.baseLUTID)
        let lookLUT = store.parsedLUT(for: settings.lookLUTID)

        videoUpdateTask = Task {
            try? await Task.sleep(for: .milliseconds(90))
            if Task.isCancelled { return }
            let asset = AVURLAsset(url: url)
            if let comp = try? await ColorGradeEngine.shared.makeVideoComposition(
                for: asset,
                settings: settings,
                baseLUT: baseLUT,
                lookLUT: lookLUT
            ) {
                if !Task.isCancelled {
                    player.currentItem?.videoComposition = comp
                }
            }
        }
    }

    private func exportCurrentMedia() async {
        isExporting = true
        exportProgress = 0.0
        defer { isExporting = false }

        let baseLUT = store.parsedLUT(for: store.gradeSettings.baseLUTID)
        let lookLUT = store.parsedLUT(for: store.gradeSettings.lookLUTID)

        do {
            if let videoURL = store.activeVideoURL {
                try await MediaExportService.exportVideoToLibrary(
                    assetURL: videoURL,
                    settings: store.gradeSettings,
                    baseLUT: baseLUT,
                    lookLUT: lookLUT
                ) { prog in
                    exportProgress = prog
                }
                store.showToast("视频已保存到系统相册")
            } else if let photoData = store.activePhotoData {
                let lutName = store.lutName(for: store.gradeSettings.lookLUTID)
                    ?? store.lutName(for: store.gradeSettings.baseLUTID)
                try await MediaExportService.savePhotoToLibrary(
                    imageData: photoData,
                    settings: store.gradeSettings,
                    watermark: .init(
                        template: .none,
                        aspectRatio: .original,
                        paddingPercent: 0,
                        separator: .dot,
                        darkTheme: false,
                        showCamera: false,
                        showLens: false,
                        showEXIF: false,
                        showLUTName: false,
                        showSignature: false,
                        customCamera: "",
                        customLens: "",
                        customEXIF: "",
                        customLUTName: "",
                        customAuthor: "",
                        signatureText: "",
                        titleText: ""
                    ),
                    exif: store.activePhotoEXIF,
                    lutDisplayName: lutName,
                    baseLUT: baseLUT,
                    lookLUT: lookLUT
                )
                store.showToast("高清照片已保存到系统相册")
            }
        } catch {
            store.showToast(error.localizedDescription)
        }
    }
}

enum SampleCardGenerator {
    static func makeSampleUIImage() -> UIImage {
        let size = CGSize(width: 960, height: 640)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.14, green: 0.22, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.62, green: 0.44, blue: 0.32, alpha: 1).cgColor,
                UIColor(red: 0.92, green: 0.78, blue: 0.60, alpha: 1).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0.0, 0.55, 1.0]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            // Color checker swatches for instant LUT feedback
            let swatches: [UIColor] = [
                UIColor(red: 0.78, green: 0.24, blue: 0.22, alpha: 1),
                UIColor(red: 0.85, green: 0.58, blue: 0.25, alpha: 1),
                UIColor(red: 0.36, green: 0.65, blue: 0.39, alpha: 1),
                UIColor(red: 0.23, green: 0.52, blue: 0.78, alpha: 1),
                UIColor(red: 0.88, green: 0.70, blue: 0.60, alpha: 1),
                UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1)
            ]
            for (idx, color) in swatches.enumerated() {
                color.setFill()
                let rect = CGRect(x: 48 + CGFloat(idx) * 86, y: 490, width: 68, height: 68)
                UIBezierPath(roundedRect: rect, cornerRadius: 10).fill()
            }
        }
    }
}
