import Foundation
import Photos
import PhotosUI
import SwiftUI
import AVFoundation
import CoreImage
import UIKit

enum MediaExportError: LocalizedError {
    case photoPermissionDenied
    case renderFailed
    case videoExportSessionFailed(String)

    var errorDescription: String? {
        switch self {
        case .photoPermissionDenied:
            return "请在系统「设置 → 隐私与安全性 → 照片」中允许 LUT Studio 访问相册。"
        case .renderFailed:
            return "图像渲染失败，请重试。"
        case .videoExportSessionFailed(let msg):
            return "视频导出失败：\(msg)"
        }
    }
}

enum MediaExportService {
    static func requestPhotoAddAuthorization() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return status == .authorized || status == .limited
    }

    static func savePhotoToLibrary(
        imageData: Data,
        settings: GradeSettings,
        watermark: WatermarkConfig,
        exif: PhotoEXIF,
        lutDisplayName: String?,
        baseLUT: ParsedLUT?,
        lookLUT: ParsedLUT?,
        context: CIContext? = nil
    ) async throws {
        guard await requestPhotoAddAuthorization() else {
            throw MediaExportError.photoPermissionDenied
        }

        let jpegData: Data = try autoreleasepool {
            guard let sourceCI = CIImage(data: imageData, options: [.applyOrientationProperty: true]) else {
                throw MediaExportError.renderFailed
            }
            let gradedCI = ColorGradeEngine.shared.apply(
                to: sourceCI,
                settings: settings,
                baseLUT: baseLUT,
                lookLUT: lookLUT
            )
            guard let gradedUI = ColorGradeEngine.shared.renderUIImage(from: gradedCI, context: context) else {
                throw MediaExportError.renderFailed
            }
            let finalUI = WatermarkRenderer.render(
                image: gradedUI,
                exif: exif,
                lutName: lutDisplayName,
                config: watermark
            )
            guard let data = finalUI.jpegData(compressionQuality: 0.95) else {
                throw MediaExportError.renderFailed
            }
            return data
        }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: jpegData, options: nil)
        }
    }

    static func exportVideoToLibrary(
        assetURL: URL,
        settings: GradeSettings,
        baseLUT: ParsedLUT?,
        lookLUT: ParsedLUT?,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard await requestPhotoAddAuthorization() else {
            throw MediaExportError.photoPermissionDenied
        }

        let asset = AVURLAsset(url: assetURL)
        let composition = try await ColorGradeEngine.shared.makeVideoComposition(
            for: asset,
            settings: settings,
            baseLUT: baseLUT,
            lookLUT: lookLUT
        )

        guard let exportSession = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw MediaExportError.videoExportSessionFailed("无法创建导出会话")
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lutstudio_export_\(UUID().uuidString).mov")
        try? FileManager.default.removeItem(at: outputURL)

        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mov
        exportSession.videoComposition = composition
        exportSession.shouldOptimizeForNetworkUse = true

        let progressTask = Task { @MainActor in
            while !Task.isCancelled {
                onProgress(Double(exportSession.progress))
                try? await Task.sleep(for: .milliseconds(120))
            }
        }

        await exportSession.export()
        progressTask.cancel()
        await onProgress(1.0)

        if exportSession.status != .completed {
            let reason = exportSession.error?.localizedDescription ?? "未知错误"
            try? FileManager.default.removeItem(at: outputURL)
            throw MediaExportError.videoExportSessionFailed(reason)
        }

        defer { try? FileManager.default.removeItem(at: outputURL) }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: outputURL, options: nil)
        }
    }

    static func batchExportPhotos(
        items: [PhotosPickerItem],
        settings: GradeSettings,
        watermark: WatermarkConfig,
        lutDisplayName: String?,
        baseLUT: ParsedLUT?,
        lookLUT: ParsedLUT?,
        onProgress: @escaping @MainActor (Int, Int, Int) -> Void
    ) async -> (succeeded: Int, failed: Int) {
        let granted = await requestPhotoAddAuthorization()
        guard granted else {
            return (0, items.count)
        }

        let batchContext = ColorGradeEngine.shared.makeBatchExportContext()
        var succeeded = 0
        var failed = 0
        let total = items.count

        for (index, item) in items.enumerated() {
            if Task.isCancelled { break }
            do {
                guard let rawData = try await item.loadTransferable(type: Data.self) else {
                    failed += 1
                    await onProgress(index + 1, total, failed)
                    continue
                }
                let exif = EXIFReader.read(from: rawData)
                try await savePhotoToLibrary(
                    imageData: rawData,
                    settings: settings,
                    watermark: watermark,
                    exif: exif,
                    lutDisplayName: lutDisplayName,
                    baseLUT: baseLUT,
                    lookLUT: lookLUT,
                    context: batchContext
                )
                succeeded += 1
            } catch {
                failed += 1
            }
            await onProgress(index + 1, total, failed)
        }

        return (succeeded, failed)
    }
}
