import SwiftUI
import PhotosUI
import CoreImage

struct WatermarkBatchView: View {
    @Environment(LUTStore.self) private var store

    @State private var controlTab = 0 // 0 = 版式, 1 = 文案与预设, 2 = 批量处理
    @State private var renderedPreview: UIImage?

    // Presets
    @State private var showingSavePresetAlert = false
    @State private var newPresetName = ""

    // Batch export
    @State private var batchPickerItems: [PhotosPickerItem] = []
    @State private var isBatchExporting = false
    @State private var batchCompleted = 0
    @State private var batchTotal = 0
    @State private var batchFailed = 0
    @State private var batchTask: Task<Void, Never>?

    @State private var isExportingSingle = false

    private var activeLUTName: String? {
        store.lutName(for: store.gradeSettings.lookLUTID)
            ?? store.lutName(for: store.gradeSettings.baseLUTID)
    }

    var body: some View {
        @Bindable var bindableStore = store

        NavigationStack {
            VStack(spacing: 0) {
                // Live watermark preview
                ZStack {
                    Color.black
                    if let img = renderedPreview {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .padding(14)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 290)

                // Template selector strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(WatermarkTemplate.allCases) { tpl in
                            Button {
                                store.watermarkConfig.template = tpl
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tpl.rawValue)
                                        .font(.caption.weight(.semibold))
                                    Text(tpl.subtitle)
                                        .font(.system(size: 10))
                                        .foregroundStyle(store.watermarkConfig.template == tpl ? .white.opacity(0.85) : .secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    store.watermarkConfig.template == tpl ? Color.accentColor : Color.white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 10)
                                )
                                .foregroundStyle(store.watermarkConfig.template == tpl ? .white : .primary)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                }
                .background(Color(white: 0.08))

                // Settings & Batch controls
                VStack(spacing: 8) {
                    Picker("选项", selection: $controlTab) {
                        Text("版式").tag(0)
                        Text("文案与预设").tag(1)
                        Text("批量处理").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.top, 8)

                    TabView(selection: $controlTab) {
                        layoutControls(config: $bindableStore.watermarkConfig).tag(0)
                        textAndPresetControls(config: $bindableStore.watermarkConfig).tag(1)
                        batchControls.tag(2)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
                .background(Color(white: 0.09))
            }
            .navigationTitle("边框与批量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await exportSinglePhoto() }
                    } label: {
                        if isExportingSingle {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("导出当前")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isExportingSingle || store.activePhotoData == nil)
                }
            }
            .onAppear { refreshPreview() }
            .onChange(of: store.watermarkConfig) { _, _ in refreshPreview() }
            .onChange(of: store.gradeSettings) { _, _ in refreshPreview() }
            .onChange(of: store.activePhotoData) { _, _ in refreshPreview() }
            .alert("保存水印预设", isPresented: $showingSavePresetAlert) {
                TextField("预设名称（如：LUMIX 拍立得）", text: $newPresetName)
                Button("保存") {
                    store.saveWatermarkPreset(name: newPresetName)
                    newPresetName = ""
                }
                Button("取消", role: .cancel) { newPresetName = "" }
            }
        }
    }

    // MARK: - Sub-Panels

    private func layoutControls(config: Binding<WatermarkConfig>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("画幅比例")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PublishAspectRatio.allCases) { ratio in
                                Button {
                                    config.wrappedValue.aspectRatio = ratio
                                } label: {
                                    Text(ratio.rawValue)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(config.wrappedValue.aspectRatio == ratio ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                                        .foregroundStyle(config.wrappedValue.aspectRatio == ratio ? .white : .primary)
                                }
                            }
                        }
                    }
                }

                SliderRow(
                    title: "留白比例 (0–20%)",
                    value: config.paddingPercent,
                    range: 0...20,
                    defaultValue: 6.0,
                    formatString: "%.0f"
                )

                HStack {
                    Text("参数分隔符")
                        .font(.subheadline)
                    Spacer()
                    Picker("分隔符", selection: config.separator) {
                        ForEach(WatermarkSeparator.allCases) { sep in
                            Text(sep.rawValue).tag(sep)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }

                Toggle("深色画框背景", isOn: config.darkTheme)
                    .tint(Color.accentColor)
            }
            .padding()
        }
    }

    private func textAndPresetControls(config: Binding<WatermarkConfig>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Presets row
                HStack {
                    Text("常用预设")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("保存当前为预设") {
                        showingSavePresetAlert = true
                    }
                    .font(.caption.weight(.semibold))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.watermarkPresets) { preset in
                            HStack(spacing: 6) {
                                Button(preset.name) {
                                    store.watermarkConfig = preset.config
                                    store.showToast("已套用「\(preset.name)」")
                                }
                                .font(.caption.weight(.medium))
                                Button {
                                    store.deleteWatermarkPreset(preset)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.08), in: Capsule())
                        }
                    }
                }

                Divider().opacity(0.25)

                Group {
                    Toggle("显示相机型号", isOn: config.showCamera)
                    Toggle("显示镜头信息", isOn: config.showLens)
                    Toggle("显示曝光参数 (焦段/光圈/快门/ISO)", isOn: config.showEXIF)
                    Toggle("显示 LUT 名称", isOn: config.showLUTName)
                    Toggle("显示签名", isOn: config.showSignature)
                }
                .font(.subheadline)
                .tint(Color.accentColor)

                VStack(spacing: 8) {
                    TextField("签名文字（如：Shot on LUMIX）", text: config.signatureText)
                    TextField("大字标题覆盖（留空则自动用 LUT 名）", text: config.titleText)
                    TextField("自定义相机型号（留空自动读取 EXIF）", text: config.customCamera)
                    TextField("自定义作者名（可选）", text: config.customAuthor)
                }
                .textFieldStyle(.roundedBorder)
                .font(.subheadline)
            }
            .padding()
        }
    }

    private var batchControls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("当前批量配方")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("底层：\(store.lutName(for: store.gradeSettings.baseLUTID) ?? "无")  ·  风格：\(store.lutName(for: store.gradeSettings.lookLUTID) ?? "无")  ·  边框：\(store.watermarkConfig.template.rawValue)")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                PhotosPicker(
                    selection: $batchPickerItems,
                    maxSelectionCount: 50,
                    matching: .images
                ) {
                    Label(
                        batchPickerItems.isEmpty ? "选择多张照片（最多 50 张）" : "已选 \(batchPickerItems.count) 张照片（点击重选）",
                        systemImage: "photo.stack"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .disabled(isBatchExporting)

                if isBatchExporting {
                    VStack(spacing: 8) {
                        ProgressView(value: Double(batchCompleted), total: Double(max(batchTotal, 1)))
                            .tint(Color.accentColor)
                        HStack {
                            Text("正在导出 \(batchCompleted) / \(batchTotal)" + (batchFailed > 0 ? "（失败 \(batchFailed)）" : ""))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("取消", role: .destructive) {
                                batchTask?.cancel()
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                } else {
                    Button {
                        startBatchExport()
                    } label: {
                        Label("开始批量套用并保存到相册", systemImage: "square.and.arrow.down.on.square")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(batchPickerItems.isEmpty)
                }
            }
            .padding()
        }
    }

    // MARK: - Actions

    private func refreshPreview() {
        let baseLUT = store.parsedLUT(for: store.gradeSettings.baseLUTID)
        let lookLUT = store.parsedLUT(for: store.gradeSettings.lookLUTID)
        let lutName = activeLUTName

        let sourceCI: CIImage
        let exif: PhotoEXIF
        if let data = store.activePhotoData,
           let ci = ColorGradeEngine.shared.makePreviewCIImage(from: data, maxDimension: 1000) {
            sourceCI = ci
            exif = store.activePhotoEXIF
        } else {
            let sample = SampleCardGenerator.makeSampleUIImage()
            sourceCI = CIImage(image: sample) ?? CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 960, height: 640))
            exif = .sample
        }

        let gradedCI = ColorGradeEngine.shared.apply(
            to: sourceCI,
            settings: store.gradeSettings,
            baseLUT: baseLUT,
            lookLUT: lookLUT
        )
        if let gradedUI = ColorGradeEngine.shared.renderUIImage(from: gradedCI) {
            renderedPreview = WatermarkRenderer.render(
                image: gradedUI,
                exif: exif,
                lutName: lutName,
                config: store.watermarkConfig
            )
        }
    }

    private func exportSinglePhoto() async {
        guard let data = store.activePhotoData else { return }
        isExportingSingle = true
        defer { isExportingSingle = false }

        do {
            try await MediaExportService.savePhotoToLibrary(
                imageData: data,
                settings: store.gradeSettings,
                watermark: store.watermarkConfig,
                exif: store.activePhotoEXIF,
                lutDisplayName: activeLUTName,
                baseLUT: store.parsedLUT(for: store.gradeSettings.baseLUTID),
                lookLUT: store.parsedLUT(for: store.gradeSettings.lookLUTID)
            )
            store.showToast("边框成品已保存到相册")
        } catch {
            store.showToast(error.localizedDescription)
        }
    }

    private func startBatchExport() {
        let items = batchPickerItems
        guard !items.isEmpty else { return }

        isBatchExporting = true
        batchCompleted = 0
        batchTotal = items.count
        batchFailed = 0

        let settings = store.gradeSettings
        let watermark = store.watermarkConfig
        let lutName = activeLUTName
        let baseLUT = store.parsedLUT(for: settings.baseLUTID)
        let lookLUT = store.parsedLUT(for: settings.lookLUTID)

        batchTask = Task {
            let result = await MediaExportService.batchExportPhotos(
                items: items,
                settings: settings,
                watermark: watermark,
                lutDisplayName: lutName,
                baseLUT: baseLUT,
                lookLUT: lookLUT
            ) { completed, _, failed in
                batchCompleted = completed
                batchFailed = failed
            }
            isBatchExporting = false
            store.showToast("批量完成：成功 \(result.succeeded) 张，失败 \(result.failed) 张")
        }
    }
}
