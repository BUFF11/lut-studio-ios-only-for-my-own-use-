import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

enum WatermarkRenderer {
    static func render(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let cropped = cropToAspectRatio(image, ratio: config.aspectRatio)
        if config.template == .none {
            return cropped
        }

        switch config.template {
        case .none:
            return cropped
        case .classicBorder:
            return renderClassicBorder(image: cropped, exif: exif, lutName: lutName, config: config)
        case .signatureBorder:
            return renderSignatureBorder(image: cropped, exif: exif, lutName: lutName, config: config)
        case .bigTitleOverlay:
            return renderBigTitleOverlay(image: cropped, exif: exif, lutName: lutName, config: config)
        case .galleryDoubleLine:
            return renderGalleryDoubleLine(image: cropped, exif: exif, lutName: lutName, config: config)
        case .blurFrame:
            return renderBlurFrame(image: cropped, exif: exif, lutName: lutName, config: config)
        }
    }

    // MARK: - Aspect Ratio Crop

    private static func cropToAspectRatio(_ image: UIImage, ratio: PublishAspectRatio) -> UIImage {
        guard let targetRatio = ratio.ratioValue,
              let cgImage = image.cgImage else {
            return image
        }
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        guard w > 0, h > 0 else { return image }

        let currentRatio = w / h
        if abs(currentRatio - targetRatio) < 0.005 {
            return image
        }

        let cropRect: CGRect
        if currentRatio > targetRatio {
            let newW = h * targetRatio
            cropRect = CGRect(x: (w - newW) * 0.5, y: 0, width: newW, height: h)
        } else {
            let newH = w / targetRatio
            cropRect = CGRect(x: 0, y: (h - newH) * 0.5, width: w, height: newH)
        }

        guard let croppedCG = cgImage.cropping(to: cropRect.integral) else {
            return image
        }
        return UIImage(cgImage: croppedCG, scale: image.scale, orientation: image.imageOrientation)
    }

    // MARK: - Text Resolution

    private static func resolvedCamera(exif: PhotoEXIF, config: WatermarkConfig) -> String {
        guard config.showCamera else { return "" }
        let custom = config.customCamera.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? exif.cameraDisplay : custom
    }

    private static func resolvedLens(exif: PhotoEXIF, config: WatermarkConfig) -> String {
        guard config.showLens else { return "" }
        let custom = config.customLens.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? exif.lens : custom
    }

    private static func resolvedEXIF(exif: PhotoEXIF, config: WatermarkConfig) -> String {
        guard config.showEXIF else { return "" }
        let custom = config.customEXIF.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? exif.exposureSummary(separator: config.separator) : custom
    }

    private static func resolvedLUT(lutName: String?, config: WatermarkConfig) -> String {
        guard config.showLUTName else { return "" }
        let custom = config.customLUTName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return (lutName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func resolvedSignature(config: WatermarkConfig) -> String {
        guard config.showSignature else { return "" }
        return config.signatureText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Templates

    private static func renderClassicBorder(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let imgSize = image.size
        let base = min(imgSize.width, imgSize.height)
        let pad = max(0, base * CGFloat(config.paddingPercent) / 100.0 * 0.5)
        let barHeight = max(base * 0.115, 64)
        let totalSize = CGSize(
            width: imgSize.width + pad * 2,
            height: imgSize.height + pad + barHeight
        )

        let bgColor: UIColor = config.darkTheme ? UIColor(white: 0.08, alpha: 1) : .white
        let primaryText: UIColor = config.darkTheme ? .white : UIColor(white: 0.1, alpha: 1)
        let secondaryText: UIColor = config.darkTheme ? UIColor(white: 0.65, alpha: 1) : UIColor(white: 0.45, alpha: 1)
        let accentColor = UIColor(red: 0.898, green: 0.302, blue: 0.180, alpha: 1)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))

            let photoRect = CGRect(x: pad, y: pad, width: imgSize.width, height: imgSize.height)
            image.draw(in: photoRect)

            let sideMargin = max(pad, base * 0.04)
            let barY = pad + imgSize.height
            let titleFont = UIFont.systemFont(ofSize: barHeight * 0.25, weight: .bold)
            let subFont = UIFont.systemFont(ofSize: barHeight * 0.18, weight: .regular)
            let rightFont = UIFont.monospacedDigitSystemFont(ofSize: barHeight * 0.22, weight: .semibold)

            let camera = resolvedCamera(exif: exif, config: config)
            let lens = resolvedLens(exif: exif, config: config)
            let lut = resolvedLUT(lutName: lutName, config: config)
            let exifLine = resolvedEXIF(exif: exif, config: config)

            // Left block: Camera + Lens / LUT
            let leftTitle = camera.isEmpty ? (lut.isEmpty ? "LUT Studio" : lut) : camera
            let leftSubParts = [lens, camera.isEmpty ? "" : lut].filter { !$0.isEmpty }
            let leftSub = leftSubParts.joined(separator: config.separator.stringValue)

            let accentSize = barHeight * 0.16
            let hasRight = !exifLine.isEmpty || !config.customAuthor.isEmpty
            let leftX = sideMargin

            if leftSub.isEmpty {
                let y = barY + (barHeight - titleFont.lineHeight) * 0.5
                drawText(leftTitle, at: CGPoint(x: leftX, y: y), font: titleFont, color: primaryText)
            } else {
                let blockH = titleFont.lineHeight + subFont.lineHeight + barHeight * 0.04
                let topY = barY + (barHeight - blockH) * 0.5
                drawText(leftTitle, at: CGPoint(x: leftX, y: topY), font: titleFont, color: primaryText)
                drawText(leftSub, at: CGPoint(x: leftX, y: topY + titleFont.lineHeight + barHeight * 0.04), font: subFont, color: secondaryText)
            }

            // Right block: Accent badge + EXIF
            if hasRight {
                let rightPrimary = exifLine.isEmpty ? config.customAuthor : exifLine
                let rightSub = (!exifLine.isEmpty && !config.customAuthor.isEmpty) ? config.customAuthor : resolvedSignature(config: config)

                let rightAttr = NSAttributedString(string: rightPrimary, attributes: [.font: rightFont, .foregroundColor: primaryText])
                let rightSize = rightAttr.size()
                let rightX = totalSize.width - sideMargin - rightSize.width

                // Subtle vertical divider + accent dot
                let dotRect = CGRect(
                    x: rightX - accentSize * 1.8,
                    y: barY + (barHeight - accentSize) * 0.5,
                    width: accentSize,
                    height: accentSize
                )
                accentColor.setFill()
                UIBezierPath(ovalIn: dotRect).fill()

                if rightSub.isEmpty {
                    let y = barY + (barHeight - rightFont.lineHeight) * 0.5
                    rightAttr.draw(at: CGPoint(x: rightX, y: y))
                } else {
                    let blockH = rightFont.lineHeight + subFont.lineHeight + barHeight * 0.04
                    let topY = barY + (barHeight - blockH) * 0.5
                    rightAttr.draw(at: CGPoint(x: rightX, y: topY))
                    let subAttr = NSAttributedString(string: rightSub, attributes: [.font: subFont, .foregroundColor: secondaryText])
                    let subW = subAttr.size().width
                    subAttr.draw(at: CGPoint(x: totalSize.width - sideMargin - subW, y: topY + rightFont.lineHeight + barHeight * 0.04))
                }
            }
        }
    }

    private static func renderSignatureBorder(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let imgSize = image.size
        let base = min(imgSize.width, imgSize.height)
        let pad = max(base * 0.03, base * CGFloat(config.paddingPercent) / 100.0 * 0.65)
        let bottomH = max(base * 0.14, 80)
        let totalSize = CGSize(width: imgSize.width + pad * 2, height: imgSize.height + pad + bottomH)

        let bgColor: UIColor = config.darkTheme ? UIColor(white: 0.08, alpha: 1) : .white
        let primaryText: UIColor = config.darkTheme ? .white : UIColor(white: 0.12, alpha: 1)
        let secondaryText: UIColor = config.darkTheme ? UIColor(white: 0.65, alpha: 1) : UIColor(white: 0.45, alpha: 1)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))
            image.draw(in: CGRect(x: pad, y: pad, width: imgSize.width, height: imgSize.height))

            let sigText = resolvedSignature(config: config)
            let displaySig = sigText.isEmpty ? "LUT Studio" : sigText
            let serifDesc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .title1).withDesign(.serif)
                ?? UIFont.systemFont(ofSize: bottomH * 0.30).fontDescriptor
            let sigFont = UIFont(descriptor: serifDesc, size: bottomH * 0.30)
            let metaFont = UIFont.monospacedDigitSystemFont(ofSize: bottomH * 0.16, weight: .regular)

            let cam = resolvedCamera(exif: exif, config: config)
            let exifLine = resolvedEXIF(exif: exif, config: config)
            let lut = resolvedLUT(lutName: lutName, config: config)
            let metaParts = [cam, exifLine, lut].filter { !$0.isEmpty }
            let metaLine = metaParts.joined(separator: config.separator.stringValue)

            let barY = pad + imgSize.height
            let sigAttr = NSAttributedString(string: displaySig, attributes: [
                .font: sigFont,
                .foregroundColor: primaryText
            ])
            let sigSize = sigAttr.size()

            if metaLine.isEmpty {
                sigAttr.draw(at: CGPoint(x: (totalSize.width - sigSize.width) * 0.5, y: barY + (bottomH - sigSize.height) * 0.5))
            } else {
                let metaAttr = NSAttributedString(string: metaLine, attributes: [
                    .font: metaFont,
                    .foregroundColor: secondaryText
                ])
                let metaSize = metaAttr.size()
                let totalH = sigSize.height + metaSize.height + bottomH * 0.06
                let startY = barY + (bottomH - totalH) * 0.5
                sigAttr.draw(at: CGPoint(x: (totalSize.width - sigSize.width) * 0.5, y: startY))
                metaAttr.draw(at: CGPoint(x: (totalSize.width - metaSize.width) * 0.5, y: startY + sigSize.height + bottomH * 0.06))
            }
        }
    }

    private static func renderBigTitleOverlay(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let size = image.size
        let base = min(size.width, size.height)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            image.draw(in: CGRect(origin: .zero, size: size))

            // Subtle bottom readability gradient
            let cgCtx = ctx.cgContext
            let gradColors = [
                UIColor.black.withAlphaComponent(0.0).cgColor,
                UIColor.black.withAlphaComponent(0.55).cgColor
            ]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors as CFArray, locations: [0.0, 1.0]) {
                cgCtx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: size.height * 0.65),
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }

            let margin = base * 0.055
            let titleFont = UIFont.systemFont(ofSize: base * 0.075, weight: .heavy)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: base * 0.025, weight: .medium)

            let customTitle = config.titleText.trimmingCharacters(in: .whitespacesAndNewlines)
            let lut = resolvedLUT(lutName: lutName, config: config)
            let cam = resolvedCamera(exif: exif, config: config)
            let mainTitle = !customTitle.isEmpty ? customTitle : (!lut.isEmpty ? lut : (cam.isEmpty ? "LUMIX" : cam))

            let exifLine = resolvedEXIF(exif: exif, config: config)
            let subParts = [cam == mainTitle ? "" : cam, exifLine, config.customAuthor].filter { !$0.isEmpty }
            let subLine = subParts.joined(separator: config.separator.stringValue)

            let titleAttr = NSAttributedString(string: mainTitle, attributes: [
                .font: titleFont,
                .foregroundColor: UIColor.white
            ])
            let titleSize = titleAttr.size()

            let subAttr = NSAttributedString(string: subLine, attributes: [
                .font: subFont,
                .foregroundColor: UIColor.white.withAlphaComponent(0.86)
            ])
            let subSize = subAttr.size()

            let subY = size.height - margin - subSize.height
            let titleY = subLine.isEmpty ? (size.height - margin - titleSize.height) : (subY - titleSize.height - base * 0.01)

            titleAttr.draw(at: CGPoint(x: margin, y: titleY))
            if !subLine.isEmpty {
                subAttr.draw(at: CGPoint(x: margin, y: subY))
            }
        }
    }

    private static func renderGalleryDoubleLine(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let imgSize = image.size
        let base = min(imgSize.width, imgSize.height)
        let pad = max(base * 0.045, base * CGFloat(config.paddingPercent) / 100.0 * 0.75)
        let bottomExtra = max(base * 0.13, 76)
        let totalSize = CGSize(width: imgSize.width + pad * 2, height: imgSize.height + pad + bottomExtra)

        let bgColor: UIColor = config.darkTheme ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.985, alpha: 1)
        let primaryText: UIColor = config.darkTheme ? .white : UIColor(white: 0.12, alpha: 1)
        let secondaryText: UIColor = config.darkTheme ? UIColor(white: 0.62, alpha: 1) : UIColor(white: 0.45, alpha: 1)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            bgColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))
            image.draw(in: CGRect(x: pad, y: pad, width: imgSize.width, height: imgSize.height))

            let cam = resolvedCamera(exif: exif, config: config)
            let lut = resolvedLUT(lutName: lutName, config: config)
            let customTitle = config.titleText.trimmingCharacters(in: .whitespacesAndNewlines)
            let line1 = !customTitle.isEmpty ? customTitle : ([cam, lut].filter { !$0.isEmpty }.joined(separator: "  /  "))
            let finalLine1 = line1.isEmpty ? "LUT STUDIO GALLERY" : line1

            let lens = resolvedLens(exif: exif, config: config)
            let exifLine = resolvedEXIF(exif: exif, config: config)
            let line2 = [lens, exifLine, resolvedSignature(config: config)].filter { !$0.isEmpty }.joined(separator: config.separator.stringValue)

            let f1 = UIFont.systemFont(ofSize: bottomExtra * 0.24, weight: .semibold)
            let f2 = UIFont.monospacedDigitSystemFont(ofSize: bottomExtra * 0.16, weight: .regular)

            let a1 = NSAttributedString(string: finalLine1, attributes: [.font: f1, .foregroundColor: primaryText, .kern: 1.5])
            let s1 = a1.size()
            let barY = pad + imgSize.height

            if line2.isEmpty {
                a1.draw(at: CGPoint(x: (totalSize.width - s1.width) * 0.5, y: barY + (bottomExtra - s1.height) * 0.5))
            } else {
                let a2 = NSAttributedString(string: line2, attributes: [.font: f2, .foregroundColor: secondaryText])
                let s2 = a2.size()
                let totalH = s1.height + s2.height + bottomExtra * 0.08
                let y1 = barY + (bottomExtra - totalH) * 0.5
                a1.draw(at: CGPoint(x: (totalSize.width - s1.width) * 0.5, y: y1))
                a2.draw(at: CGPoint(x: (totalSize.width - s2.width) * 0.5, y: y1 + s1.height + bottomExtra * 0.08))
            }
        }
    }

    private static func renderBlurFrame(
        image: UIImage,
        exif: PhotoEXIF,
        lutName: String?,
        config: WatermarkConfig
    ) -> UIImage {
        let imgSize = image.size
        let base = min(imgSize.width, imgSize.height)
        let sidePad = max(base * 0.07, base * CGFloat(config.paddingPercent) / 100.0 * 0.85)
        let bottomH = max(base * 0.14, 78)
        let totalSize = CGSize(width: imgSize.width + sidePad * 2, height: imgSize.height + sidePad + bottomH)

        let blurredBackdrop = makeBlurredBackdrop(from: image, targetSize: totalSize)
        let cornerRadius = base * 0.02

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: totalSize, format: format).image { ctx in
            if let bg = blurredBackdrop {
                bg.draw(in: CGRect(origin: .zero, size: totalSize))
            } else {
                UIColor.black.setFill()
                ctx.fill(CGRect(origin: .zero, size: totalSize))
            }

            // Darken slightly for contrast
            UIColor.black.withAlphaComponent(0.28).setFill()
            ctx.fill(CGRect(origin: .zero, size: totalSize))

            let photoRect = CGRect(x: sidePad, y: sidePad, width: imgSize.width, height: imgSize.height)
            let cgCtx = ctx.cgContext
            cgCtx.saveGState()
            cgCtx.setShadow(offset: CGSize(width: 0, height: base * 0.012), blur: base * 0.035, color: UIColor.black.withAlphaComponent(0.55).cgColor)
            let path = UIBezierPath(roundedRect: photoRect, cornerRadius: cornerRadius)
            UIColor.black.setFill()
            path.fill()
            cgCtx.restoreGState()

            cgCtx.saveGState()
            path.addClip()
            image.draw(in: photoRect)
            cgCtx.restoreGState()

            // Bottom metadata
            let cam = resolvedCamera(exif: exif, config: config)
            let lut = resolvedLUT(lutName: lutName, config: config)
            let exifLine = resolvedEXIF(exif: exif, config: config)
            let topLine = [cam, lut].filter { !$0.isEmpty }.joined(separator: config.separator.stringValue)
            let displayTop = topLine.isEmpty ? "LUT Studio" : topLine

            let f1 = UIFont.systemFont(ofSize: bottomH * 0.24, weight: .semibold)
            let f2 = UIFont.monospacedDigitSystemFont(ofSize: bottomH * 0.17, weight: .regular)
            let a1 = NSAttributedString(string: displayTop, attributes: [.font: f1, .foregroundColor: UIColor.white])
            let s1 = a1.size()
            let barY = sidePad + imgSize.height

            if exifLine.isEmpty {
                a1.draw(at: CGPoint(x: (totalSize.width - s1.width) * 0.5, y: barY + (bottomH - s1.height) * 0.5))
            } else {
                let a2 = NSAttributedString(string: exifLine, attributes: [.font: f2, .foregroundColor: UIColor.white.withAlphaComponent(0.8)])
                let s2 = a2.size()
                let totalH = s1.height + s2.height + bottomH * 0.06
                let y1 = barY + (bottomH - totalH) * 0.5
                a1.draw(at: CGPoint(x: (totalSize.width - s1.width) * 0.5, y: y1))
                a2.draw(at: CGPoint(x: (totalSize.width - s2.width) * 0.5, y: y1 + s1.height + bottomH * 0.06))
            }
        }
    }

    private static func makeBlurredBackdrop(from image: UIImage, targetSize: CGSize) -> UIImage? {
        guard let ci = CIImage(image: image) else { return nil }
        let scale = max(480.0 / max(ci.extent.width, 1), 480.0 / max(ci.extent.height, 1))
        let down = ci.transformed(by: CGAffineTransform(scaleX: min(scale, 1.0), y: min(scale, 1.0)))
        let clamped = down.clampedToExtent()
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = clamped
        blur.radius = 28
        guard let out = blur.outputImage?.cropped(to: down.extent) else { return nil }
        return ColorGradeEngine.shared.renderUIImage(from: out)
    }

    private static func drawText(_ text: String, at point: CGPoint, font: UIFont, color: UIColor) {
        let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        attr.draw(at: point)
    }
}
