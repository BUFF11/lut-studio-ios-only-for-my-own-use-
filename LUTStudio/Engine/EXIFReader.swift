import Foundation
import ImageIO

enum EXIFReader {
    static func read(from imageData: Data) -> PhotoEXIF {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return .empty
        }

        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]

        let make = (tiff[kCGImagePropertyTIFFMake] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawModel = (tiff[kCGImagePropertyTIFFModel] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let model = normalizeModelName(rawModel, make: make)

        let lens = (exif[kCGImagePropertyExifLensModel] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let focalText: String
        if let focal = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double, focal > 0 {
            focalText = "\(Int(focal.rounded()))mm"
        } else if let focal = exif[kCGImagePropertyExifFocalLength] as? Double, focal > 0 {
            focalText = focal.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(focal))mm"
                : String(format: "%.1fmm", focal)
        } else {
            focalText = ""
        }

        let apertureText: String
        if let fNumber = exif[kCGImagePropertyExifFNumber] as? Double, fNumber > 0 {
            apertureText = fNumber.truncatingRemainder(dividingBy: 1) == 0
                ? "f/\(Int(fNumber))"
                : String(format: "f/%.1f", fNumber)
        } else {
            apertureText = ""
        }

        let shutterText: String
        if let exposureTime = exif[kCGImagePropertyExifExposureTime] as? Double, exposureTime > 0 {
            shutterText = formatShutter(exposureTime)
        } else {
            shutterText = ""
        }

        let isoText: String
        if let isoArray = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let firstISO = isoArray.first {
            isoText = "ISO \(firstISO)"
        } else if let isoNum = exif[kCGImagePropertyExifISOSpeedRatings] as? Int {
            isoText = "ISO \(isoNum)"
        } else {
            isoText = ""
        }

        let rawDate = (exif[kCGImagePropertyExifDateTimeOriginal] as? String
                       ?? tiff[kCGImagePropertyTIFFDateTime] as? String
                       ?? "")
        let dateTaken = formatExifDate(rawDate)

        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0

        return PhotoEXIF(
            make: make,
            model: model,
            lens: lens,
            focalLength: focalText,
            aperture: apertureText,
            shutterSpeed: shutterText,
            iso: isoText,
            dateTaken: dateTaken,
            pixelWidth: width,
            pixelHeight: height
        )
    }

    private static func normalizeModelName(_ raw: String, make: String) -> String {
        if make.uppercased().contains("PANASONIC") && raw.uppercased().hasPrefix("DC-") {
            return "LUMIX " + String(raw.dropFirst(3))
        }
        if make.uppercased().contains("PANASONIC") && raw.uppercased().hasPrefix("DMC-") {
            return "LUMIX " + String(raw.dropFirst(4))
        }
        return raw
    }

    private static func formatShutter(_ seconds: Double) -> String {
        if seconds >= 1.0 {
            return seconds.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(seconds))s"
                : String(format: "%.1fs", seconds)
        }
        let denom = Int((1.0 / seconds).rounded())
        return "1/\(max(1, denom))s"
    }

    private static func formatExifDate(_ raw: String) -> String {
        // Input: "2026:03:25 14:30:10" -> "2026.03.25"
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return trimmed }
        let datePart = String(trimmed.prefix(10))
        return datePart.replacingOccurrences(of: ":", with: ".")
    }
}
