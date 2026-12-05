import Foundation

enum BuiltInLUTGenerator {
    struct SeedDefinition {
        let fileName: String
        let name: String
        let author: String
        let baseProfile: String
        let description: String
        let tags: [String]
        let transform: (Double, Double, Double) -> (Double, Double, Double)
    }

    static func seedIfNeeded(into directory: URL, existing: [LocalLUT]) -> [LocalLUT] {
        let existingFiles = Set(existing.map(\.fileName))
        var added: [LocalLUT] = []

        for seed in definitions {
            let fileURL = directory.appendingPathComponent(seed.fileName)
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                let cubeText = generateCubeText(title: seed.name, dim: 33, transform: seed.transform)
                try? cubeText.data(using: .utf8)?.write(to: fileURL, options: .atomic)
            }
            if !existingFiles.contains(seed.fileName) {
                added.append(
                    LocalLUT(
                        name: seed.name,
                        fileName: seed.fileName,
                        format: .cube,
                        author: seed.author,
                        baseProfile: seed.baseProfile,
                        description: seed.description,
                        tags: seed.tags,
                        isFavorite: seed.fileName == "builtin_vlog_rec709.cube",
                        isBuiltIn: true,
                        dimension: 33
                    )
                )
            }
        }
        return added
    }

    private static func generateCubeText(
        title: String,
        dim: Int,
        transform: (Double, Double, Double) -> (Double, Double, Double)
    ) -> String {
        var lines: [String] = []
        lines.reserveCapacity(dim * dim * dim + 8)
        lines.append("TITLE \"\(title)\"")
        lines.append("LUT_3D_SIZE \(dim)")
        lines.append("DOMAIN_MIN 0.0 0.0 0.0")
        lines.append("DOMAIN_MAX 1.0 1.0 1.0")

        let denom = Double(dim - 1)
        for b in 0..<dim {
            let fb = Double(b) / denom
            for g in 0..<dim {
                let fg = Double(g) / denom
                for r in 0..<dim {
                    let fr = Double(r) / denom
                    let (or, og, ob) = transform(fr, fg, fb)
                    lines.append(String(format: "%.6f %.6f %.6f", clamp01(or), clamp01(og), clamp01(ob)))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func clamp01(_ v: Double) -> Double {
        min(max(v, 0.0), 1.0)
    }

    // Panasonic V-Log to Linear (Official V-Log/V-Gamut whitepaper constants)
    private static func vlogToLinear(_ x: Double) -> Double {
        let cut2 = 0.181
        let b = 0.00873
        let c = 0.241514
        let d = 0.598206
        if x < cut2 {
            return (x - 0.125) / 5.6
        }
        return pow(10.0, (x - d) / c) - b
    }

    // Smooth filmic tone mapping + Rec.709 OETF
    private static func linearToRec709(_ x: Double) -> Double {
        let safe = max(0.0, x)
        let shoulder = safe / (safe + 0.85) * 1.18
        if shoulder < 0.018 {
            return clamp01(4.5 * shoulder)
        }
        return clamp01(1.099 * pow(shoulder, 0.45) - 0.099)
    }

    private static let definitions: [SeedDefinition] = [
        SeedDefinition(
            fileName: "builtin_vlog_rec709.cube",
            name: "V-Log → Rec.709 标准还原",
            author: "LUT Studio",
            baseProfile: "V-Log",
            description: "基于松下官方 V-Log / V-Gamut 曲线公式生成的标准还原 LUT，适合作为双层调色的底层 LUT。",
            tags: ["还原", "V-Log"],
            transform: { r, g, b in
                let lr = vlogToLinear(r)
                let lg = vlogToLinear(g)
                let lb = vlogToLinear(b)
                // V-Gamut to Rec.709 matrix
                let rr = 1.806576 * lr - 0.695697 * lg - 0.110879 * lb
                let rg = -0.170090 * lr + 1.305955 * lg - 0.135865 * lb
                let rb = -0.025206 * lr - 0.154468 * lg + 1.179674 * lb
                return (linearToRec709(rr * 1.15), linearToRec709(rg * 1.15), linearToRec709(rb * 1.15))
            }
        ),
        SeedDefinition(
            fileName: "builtin_classic_film_warm.cube",
            name: "经典暖调胶片",
            author: "LUT Studio",
            baseProfile: "STD",
            description: "柔和 S 曲线对比，高光带暖金质感、暗部微青绿，适合街拍与日常人像。",
            tags: ["胶片", "人像", "暖调"],
            transform: { r, g, b in
                func scurve(_ x: Double) -> Double {
                    let t = clamp01(x)
                    return t * t * (3.0 - 2.0 * t) * 0.65 + t * 0.35
                }
                let rr = scurve(r) * 1.03 + 0.015 * (1.0 - r) * r
                let gg = scurve(g) * 0.995 + 0.008 * (1.0 - g)
                let bb = scurve(b) * 0.93 + 0.022 * (1.0 - b)
                return (rr, gg, bb)
            }
        ),
        SeedDefinition(
            fileName: "builtin_urban_cool_cyan.cube",
            name: "城市冷青电影",
            author: "LUT Studio",
            baseProfile: "STD",
            description: "干净冷冽的青蓝倾向，收敛过饱和红黄，适合阴天、夜景与城市建筑。",
            tags: ["扫街", "冷调", "电影"],
            transform: { r, g, b in
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                let mr = lum + (r - lum) * 0.88
                let mg = lum + (g - lum) * 0.96
                let mb = lum + (b - lum) * 1.06
                let cr = pow(clamp01(mr), 1.05) * 0.96
                let cg = pow(clamp01(mg), 1.02) * 1.01
                let cb = pow(clamp01(mb), 0.95) * 1.05 + 0.015 * (1.0 - lum)
                return (cr, cg, cb)
            }
        ),
        SeedDefinition(
            fileName: "builtin_teal_orange.cube",
            name: "青橙电影感",
            author: "LUT Studio",
            baseProfile: "STD",
            description: "高光偏向暖橙肤色，阴影注入电影青调，适合旅拍与逆光氛围。",
            tags: ["电影", "旅拍"],
            transform: { r, g, b in
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                let shadowW = pow(1.0 - lum, 1.5)
                let highW = pow(lum, 1.3)
                let rr = r + highW * 0.06 - shadowW * 0.045
                let gg = g + highW * 0.015 + shadowW * 0.015
                let bb = b - highW * 0.055 + shadowW * 0.055
                return (rr, gg, bb)
            }
        ),
        SeedDefinition(
            fileName: "builtin_ccd_millennium.cube",
            name: "千禧 CCD 复古",
            author: "LUT Studio",
            baseProfile: "STD",
            description: "轻提暗部并保留 CCD 特有的清透高光溢出感，适合晴天人像与复古随拍。",
            tags: ["CCD", "复古", "人像"],
            transform: { r, g, b in
                let lift = 0.028
                let cr = lift + r * 0.96 + 0.025 * r * r
                let cg = lift + g * 0.97 + 0.015 * g * g
                let cb = lift + 0.012 + b * 0.95
                return (cr, cg, cb)
            }
        ),
        SeedDefinition(
            fileName: "builtin_soft_mono.cube",
            name: "柔和黑白胶片",
            author: "LUT Studio",
            baseProfile: "STD",
            description: "细腻过渡的胶片黑白影调，压实暗部并保留高光层次。",
            tags: ["黑白", "扫街"],
            transform: { r, g, b in
                let lum = 0.27 * r + 0.62 * g + 0.11 * b
                let tone = lum * lum * (3.0 - 2.0 * lum) * 0.55 + lum * 0.45
                return (tone, tone * 0.995, tone * 0.985)
            }
        )
    ]
}
