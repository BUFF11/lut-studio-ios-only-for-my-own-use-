import Foundation

enum LUTParserError: LocalizedError {
    case invalidEncoding
    case missingSizeHeader
    case unsupportedDimension(Int)
    case incompleteTable(expected: Int, actual: Int)

    var errorDescription: String? {
        switch self {
        case .invalidEncoding:
            return "无法读取 LUT 文件文本编码。"
        case .missingSizeHeader:
            return "未找到 LUT_3D_SIZE 或 LUT_1D_SIZE 声明。"
        case .unsupportedDimension(let dim):
            return "不支持的 LUT 维度：\(dim)。"
        case .incompleteTable(let expected, let actual):
            return "LUT 数据行数不完整（期望 \(expected)，实际 \(actual)）。"
        }
    }
}

struct ParsedLUT {
    let title: String?
    let dimension: Int
    /// Float32 RGBA data ordered R fastest, G middle, B slowest (CoreImage CIColorCube convention)
    let cubeData: Data
}

enum LUTParser {
    static func parse(data: Data, fileExtension: String) throws -> ParsedLUT {
        guard let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .ascii)
                ?? String(data: data, encoding: .isoLatin1) else {
            throw LUTParserError.invalidEncoding
        }

        var title: String?
        var size3D: Int?
        var size1D: Int?
        var domainMin: (Float, Float, Float) = (0, 0, 0)
        var domainMax: (Float, Float, Float) = (1, 1, 1)
        var inputRangeMax: Float?
        var isVLT = fileExtension.lowercased() == "vlt"

        var values: [(Float, Float, Float)] = []
        values.reserveCapacity(35937) // 33^3

        text.enumerateLines { rawLine, _ in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") {
                return
            }

            let upper = line.uppercased()
            if upper.hasPrefix("TITLE") {
                let rest = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                title = rest.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                return
            }
            if upper.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 2, let n = Int(parts[1]) {
                    size3D = n
                }
                return
            }
            if upper.hasPrefix("LUT_1D_SIZE") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 2, let n = Int(parts[1]) {
                    size1D = n
                }
                return
            }
            if upper.hasPrefix("DOMAIN_MIN") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMin = (r, g, b)
                }
                return
            }
            if upper.hasPrefix("DOMAIN_MAX") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMax = (r, g, b)
                }
                return
            }
            if upper.hasPrefix("LUT_3D_INPUT_RANGE") || upper.hasPrefix("LUT_1D_INPUT_RANGE") {
                isVLT = true
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 3, let maxV = Float(parts[2]) {
                    inputRangeMax = maxV
                }
                return
            }
            if upper.hasPrefix("LUT_") || upper.hasPrefix("GAMUT") {
                return
            }

            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 3,
               let r = Float(parts[0]),
               let g = Float(parts[1]),
               let b = Float(parts[2]) {
                values.append((r, g, b))
            }
        }

        if let n3 = size3D {
            guard n3 >= 2, n3 <= 128 else {
                throw LUTParserError.unsupportedDimension(n3)
            }
            let expected = n3 * n3 * n3
            guard values.count >= expected else {
                throw LUTParserError.incompleteTable(expected: expected, actual: values.count)
            }

            // Detect 12-bit integer VLT output scale (0..4095) when values exceed 1.5
            let sampleMax = values.prefix(min(values.count, 512)).reduce(Float(0)) { acc, v in
                max(acc, max(v.0, max(v.1, v.2)))
            }
            let normScale: Float
            if (isVLT && sampleMax > 2.0) || sampleMax > 10.0 {
                normScale = 1.0 / (inputRangeMax ?? 4095.0)
            } else {
                normScale = 1.0
            }

            // Normalize values into 0...1
            let spanR = max(domainMax.0 - domainMin.0, 0.0001)
            let spanG = max(domainMax.1 - domainMin.1, 0.0001)
            let spanB = max(domainMax.2 - domainMin.2, 0.0001)

            var normalized: [(Float, Float, Float)] = []
            normalized.reserveCapacity(expected)
            for i in 0..<expected {
                let v = values[i]
                let nr = clamp01((v.0 * normScale - domainMin.0) / spanR)
                let ng = clamp01((v.1 * normScale - domainMin.1) / spanG)
                let nb = clamp01((v.2 * normScale - domainMin.2) / spanB)
                normalized.append((nr, ng, nb))
            }

            // CoreImage CIColorCubeWithColorSpace max dimension is 64
            if n3 > 64 {
                let resampled = trilinearResample(normalized, from: n3, to: 33)
                return ParsedLUT(title: title, dimension: 33, cubeData: packFloatRGBA(resampled))
            }
            return ParsedLUT(title: title, dimension: n3, cubeData: packFloatRGBA(normalized))
        }

        if let n1 = size1D {
            guard n1 >= 2, values.count >= n1 else {
                throw LUTParserError.incompleteTable(expected: n1, actual: values.count)
            }
            let promoted = promote1DTo3D(Array(values.prefix(n1)), targetDim: 33)
            return ParsedLUT(title: title, dimension: 33, cubeData: packFloatRGBA(promoted))
        }

        throw LUTParserError.missingSizeHeader
    }

    private static func promote1DTo3D(_ table: [(Float, Float, Float)], targetDim: Int) -> [(Float, Float, Float)] {
        let count = table.count
        var out: [(Float, Float, Float)] = []
        out.reserveCapacity(targetDim * targetDim * targetDim)

        func sample(_ t: Float, channel: Int) -> Float {
            let f = clamp01(t) * Float(count - 1)
            let lo = Int(floor(f))
            let hi = min(lo + 1, count - 1)
            let frac = f - Float(lo)
            let v0 = channel == 0 ? table[lo].0 : (channel == 1 ? table[lo].1 : table[lo].2)
            let v1 = channel == 0 ? table[hi].0 : (channel == 1 ? table[hi].1 : table[hi].2)
            return clamp01(v0 + (v1 - v0) * frac)
        }

        for b in 0..<targetDim {
            let fb = Float(b) / Float(targetDim - 1)
            let ob = sample(fb, channel: 2)
            for g in 0..<targetDim {
                let fg = Float(g) / Float(targetDim - 1)
                let og = sample(fg, channel: 1)
                for r in 0..<targetDim {
                    let fr = Float(r) / Float(targetDim - 1)
                    let or = sample(fr, channel: 0)
                    out.append((or, og, ob))
                }
            }
        }
        return out
    }

    private static func trilinearResample(
        _ src: [(Float, Float, Float)],
        from n: Int,
        to m: Int
    ) -> [(Float, Float, Float)] {
        var dst: [(Float, Float, Float)] = []
        dst.reserveCapacity(m * m * m)

        func at(_ r: Int, _ g: Int, _ b: Int) -> (Float, Float, Float) {
            src[(b * n + g) * n + r]
        }

        for b in 0..<m {
            let fb = Float(b) / Float(m - 1) * Float(n - 1)
            let b0 = Int(floor(fb)), b1 = min(b0 + 1, n - 1), db = fb - Float(b0)
            for g in 0..<m {
                let fg = Float(g) / Float(m - 1) * Float(n - 1)
                let g0 = Int(floor(fg)), g1 = min(g0 + 1, n - 1), dg = fg - Float(g0)
                for r in 0..<m {
                    let fr = Float(r) / Float(m - 1) * Float(n - 1)
                    let r0 = Int(floor(fr)), r1 = min(r0 + 1, n - 1), dr = fr - Float(r0)

                    let c000 = at(r0, g0, b0), c100 = at(r1, g0, b0)
                    let c010 = at(r0, g1, b0), c110 = at(r1, g1, b0)
                    let c001 = at(r0, g0, b1), c101 = at(r1, g0, b1)
                    let c011 = at(r0, g1, b1), c111 = at(r1, g1, b1)

                    func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

                    let cr = lerp(
                        lerp(lerp(c000.0, c100.0, dr), lerp(c010.0, c110.0, dr), dg),
                        lerp(lerp(c001.0, c101.0, dr), lerp(c011.0, c111.0, dr), dg),
                        db
                    )
                    let cg = lerp(
                        lerp(lerp(c000.1, c100.1, dr), lerp(c010.1, c110.1, dr), dg),
                        lerp(lerp(c001.1, c101.1, dr), lerp(c011.1, c111.1, dr), dg),
                        db
                    )
                    let cb = lerp(
                        lerp(lerp(c000.2, c100.2, dr), lerp(c010.2, c110.2, dr), dg),
                        lerp(lerp(c001.2, c101.2, dr), lerp(c011.2, c111.2, dr), dg),
                        db
                    )
                    dst.append((clamp01(cr), clamp01(cg), clamp01(cb)))
                }
            }
        }
        return dst
    }

    private static func packFloatRGBA(_ entries: [(Float, Float, Float)]) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(entries.count * 4)
        for e in entries {
            floats.append(e.0)
            floats.append(e.1)
            floats.append(e.2)
            floats.append(1.0)
        }
        return floats.withUnsafeBytes { Data($0) }
    }

    private static func clamp01(_ x: Float) -> Float {
        min(max(x, 0.0), 1.0)
    }
}
