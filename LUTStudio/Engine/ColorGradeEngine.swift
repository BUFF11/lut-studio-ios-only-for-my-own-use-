import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import AVFoundation
import Metal
import UIKit

final class ColorGradeEngine {
    static let shared = ColorGradeEngine()

    let previewContext: CIContext
    private let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private let cacheLock = NSLock()
    private var parsedCache: [UUID: (mtime: Date, lut: ParsedLUT)] = [:]

    private init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.previewContext = CIContext(mtlDevice: device, options: [
                .workingColorSpace: sRGBColorSpace,
                .outputColorSpace: sRGBColorSpace
            ])
        } else {
            self.previewContext = CIContext(options: [
                .workingColorSpace: sRGBColorSpace,
                .outputColorSpace: sRGBColorSpace
            ])
        }
    }

    func makeBatchExportContext() -> CIContext {
        if let device = MTLCreateSystemDefaultDevice() {
            return CIContext(mtlDevice: device, options: [
                .workingColorSpace: sRGBColorSpace,
                .outputColorSpace: sRGBColorSpace,
                .cacheIntermediates: false
            ])
        }
        return CIContext(options: [
            .workingColorSpace: sRGBColorSpace,
            .outputColorSpace: sRGBColorSpace,
            .cacheIntermediates: false
        ])
    }

    func parsedLUT(for lut: LocalLUT, fileURL: URL) -> ParsedLUT? {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date) ?? lut.createdAt
        cacheLock.lock()
        if let cached = parsedCache[lut.id], cached.mtime == mtime {
            cacheLock.unlock()
            return cached.lut
        }
        cacheLock.unlock()

        guard let data = try? Data(contentsOf: fileURL),
              let parsed = try? LUTParser.parse(data: data, fileExtension: lut.format.rawValue) else {
            return nil
        }

        cacheLock.lock()
        parsedCache[lut.id] = (mtime, parsed)
        cacheLock.unlock()
        return parsed
    }

    func invalidateCache(for id: UUID) {
        cacheLock.lock()
        parsedCache.removeValue(forKey: id)
        cacheLock.unlock()
    }

    func apply(
        to input: CIImage,
        settings: GradeSettings,
        baseLUT: ParsedLUT?,
        lookLUT: ParsedLUT?
    ) -> CIImage {
        let extent = input.extent
        var current = input

        // 1. Base LUT (e.g., V-Log -> Rec.709)
        if let base = baseLUT, settings.baseIntensity > 0.001 {
            current = applyLUT(base, intensity: settings.baseIntensity, to: current)
        }

        // 2. Look LUT (Creative style)
        if let look = lookLUT, settings.lookIntensity > 0.001 {
            current = applyLUT(look, intensity: settings.lookIntensity, to: current)
        }

        // 3. Basic Adjustments
        if abs(settings.exposure) > 0.001 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = current
            filter.ev = Float(settings.exposure)
            if let out = filter.outputImage { current = out }
        }

        if abs(settings.contrast) > 0.001 || abs(settings.saturation) > 0.001 {
            let filter = CIFilter.colorControls()
            filter.inputImage = current
            filter.contrast = Float(1.0 + settings.contrast)
            filter.saturation = Float(1.0 + settings.saturation)
            filter.brightness = 0.0
            if let out = filter.outputImage { current = out }
        }

        if abs(settings.highlights) > 0.001 || abs(settings.shadows) > 0.001 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = current
            // CIHighlightShadowAdjust: highlightAmount 1.0 = default (0..1 pulls highlights down)
            filter.highlightAmount = Float(max(0.0, min(1.0, 1.0 - settings.highlights * 0.5)))
            filter.shadowAmount = Float(settings.shadows * 0.8)
            if let out = filter.outputImage { current = out }
        }

        if abs(settings.temperature) > 0.001 || abs(settings.tint) > 0.001 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = current
            filter.neutral = CIVector(x: 6500, y: 0)
            // Positive temperature -> warmer (shift targetNeutral cooler so warm tones increase)
            let targetTemp = 6500.0 - settings.temperature * 2000.0
            let targetTint = settings.tint * 80.0
            filter.targetNeutral = CIVector(x: targetTemp, y: targetTint)
            if let out = filter.outputImage { current = out }
        }

        // 4. Film Grain
        if settings.grain > 0.001 {
            current = applyFilmGrain(amount: settings.grain, to: current, extent: extent)
        }

        return current.cropped(to: extent)
    }

    func renderUIImage(
        from ciImage: CIImage,
        context: CIContext? = nil
    ) -> UIImage? {
        let ctx = context ?? previewContext
        guard let cg = ctx.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    func makePreviewCIImage(from data: Data, maxDimension: CGFloat = 1600) -> CIImage? {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            return nil
        }
        let extent = source.extent
        let maxSide = max(extent.width, extent.height)
        guard maxSide > maxDimension, maxSide > 0 else {
            return source
        }
        let scale = maxDimension / maxSide
        return source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    func makeVideoComposition(
        for asset: AVAsset,
        settings: GradeSettings,
        baseLUT: ParsedLUT?,
        lookLUT: ParsedLUT?
    ) async throws -> AVVideoComposition {
        try await AVVideoComposition.videoComposition(with: asset) { request in
            let source = request.sourceImage.clampedToExtent()
            let graded = self.apply(
                to: source,
                settings: settings,
                baseLUT: baseLUT,
                lookLUT: lookLUT
            ).cropped(to: request.sourceImage.extent)
            request.finish(with: graded, context: self.previewContext)
        }
    }

    // MARK: - Private Helpers

    private func applyLUT(_ lut: ParsedLUT, intensity: Double, to image: CIImage) -> CIImage {
        let filter = CIFilter.colorCubeWithColorSpace()
        filter.inputImage = image
        filter.cubeDimension = Float(lut.dimension)
        filter.cubeData = lut.cubeData
        filter.colorSpace = sRGBColorSpace

        guard let lutOutput = filter.outputImage else { return image }

        let clamped = min(max(intensity, 0.0), 1.0)
        if clamped >= 0.999 {
            return lutOutput.cropped(to: image.extent)
        }
        let blend = CIFilter.dissolveTransition()
        blend.inputImage = image
        blend.targetImage = lutOutput.cropped(to: image.extent)
        blend.time = Float(clamped)
        return blend.outputImage?.cropped(to: image.extent) ?? lutOutput
    }

    private func applyFilmGrain(amount: Double, to image: CIImage, extent: CGRect) -> CIImage {
        guard let noise = CIFilter.randomGenerator().outputImage?.cropped(to: extent) else {
            return image
        }
        let mono = CIFilter.colorControls()
        mono.inputImage = noise
        mono.saturation = 0.0
        mono.contrast = 1.2
        guard let grayNoise = mono.outputImage else { return image }

        let alpha = Float(min(max(amount, 0.0), 1.0) * 0.22)
        let alphaAdjust = CIFilter.colorMatrix()
        alphaAdjust.inputImage = grayNoise
        alphaAdjust.rVector = CIVector(x: 1, y: 0, z: 0, w: 0)
        alphaAdjust.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
        alphaAdjust.bVector = CIVector(x: 0, y: 0, z: 1, w: 0)
        alphaAdjust.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(alpha))
        guard let scaledNoise = alphaAdjust.outputImage else { return image }

        let softLight = CIFilter.softLightBlendMode()
        softLight.inputImage = scaledNoise
        softLight.backgroundImage = image
        return softLight.outputImage?.cropped(to: extent) ?? image
    }
}
