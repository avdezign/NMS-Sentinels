import Foundation
import CoreGraphics
import AppKit

public struct PlanetBiome: Sendable {
    public let id: String
    public let planetName: String
    public let biomeTitle: String
    public let baseRGB: (Double, Double, Double)
    public let midRGB: (Double, Double, Double)
    public let highRGB: (Double, Double, Double)
    public let crackRGB: (Double, Double, Double)
    public let veinRGB: (Double, Double, Double)
    public let gridColor: (Double, Double, Double)
    public let sectorColor: (Double, Double, Double)
    public let crystalColor: (Double, Double, Double)
    public let floraColor: (Double, Double, Double)
    public let voidColor: (Double, Double, Double)
    public let seedOffset: Int
}

public enum BiomeCatalog {
    public static let allBiomes: [PlanetBiome] = [
        PlanetBiome(
            id: "basalt",
            planetName: "Aetheris IV",
            biomeTitle: "Atlas Volcanic Basalt",
            baseRGB: (26, 30, 44),
            midRGB: (40, 46, 65),
            highRGB: (64, 70, 96),
            crackRGB: (13, 16, 26),
            veinRGB: (48, 200, 240),
            gridColor: (0.35, 0.82, 1.0),
            sectorColor: (0.49, 0.88, 1.0),
            crystalColor: (0.75, 0.52, 0.99),
            floraColor: (0.22, 0.74, 0.97),
            voidColor: (0.03, 0.04, 0.08),
            seedOffset: 11
        ),
        PlanetBiome(
            id: "crimson",
            planetName: "Kestrel Prime",
            biomeTitle: "Crimson Canyon Regolith",
            baseRGB: (66, 36, 32),
            midRGB: (96, 52, 42),
            highRGB: (134, 76, 56),
            crackRGB: (34, 17, 16),
            veinRGB: (58, 192, 180),
            gridColor: (1.0, 0.84, 0.66),
            sectorColor: (1.0, 0.72, 0.42),
            crystalColor: (0.98, 0.57, 0.24),
            floraColor: (0.18, 0.83, 0.75),
            voidColor: (0.08, 0.04, 0.05),
            seedOffset: 29
        ),
        PlanetBiome(
            id: "obsidian",
            planetName: "Niflheim-9",
            biomeTitle: "Obsidian Frost Moon",
            baseRGB: (24, 34, 48),
            midRGB: (42, 58, 78),
            highRGB: (82, 110, 136),
            crackRGB: (12, 18, 28),
            veinRGB: (125, 235, 255),
            gridColor: (0.58, 0.91, 1.0),
            sectorColor: (0.73, 0.96, 1.0),
            crystalColor: (0.51, 0.55, 0.97),
            floraColor: (0.40, 0.91, 0.98),
            voidColor: (0.02, 0.05, 0.09),
            seedOffset: 47
        ),
        PlanetBiome(
            id: "emerald",
            planetName: "Vespera Bog",
            biomeTitle: "Toxic Emerald Mire",
            baseRGB: (24, 44, 36),
            midRGB: (38, 66, 52),
            highRGB: (64, 98, 74),
            crackRGB: (12, 22, 18),
            veinRGB: (185, 230, 62),
            gridColor: (0.45, 0.95, 0.68),
            sectorColor: (0.74, 0.98, 0.48),
            crystalColor: (0.96, 0.78, 0.24),
            floraColor: (0.29, 0.87, 0.50),
            voidColor: (0.03, 0.07, 0.05),
            seedOffset: 73
        ),
        PlanetBiome(
            id: "amethyst",
            planetName: "Atlas Rift VII",
            biomeTitle: "Amethyst Anomaly",
            baseRGB: (38, 24, 54),
            midRGB: (58, 36, 82),
            highRGB: (90, 56, 120),
            crackRGB: (18, 10, 28),
            veinRGB: (244, 63, 118),
            gridColor: (0.85, 0.62, 1.0),
            sectorColor: (0.96, 0.45, 0.71),
            crystalColor: (0.96, 0.35, 0.62),
            floraColor: (0.65, 0.55, 0.98),
            voidColor: (0.06, 0.03, 0.09),
            seedOffset: 97
        ),
        PlanetBiome(
            id: "magma",
            planetName: "Ignis Caldera",
            biomeTitle: "Scorched Magma Wastes",
            baseRGB: (34, 24, 26),
            midRGB: (52, 36, 36),
            highRGB: (80, 54, 48),
            crackRGB: (18, 10, 10),
            veinRGB: (255, 115, 28),
            gridColor: (1.0, 0.64, 0.38),
            sectorColor: (1.0, 0.46, 0.24),
            crystalColor: (0.99, 0.75, 0.28),
            floraColor: (0.98, 0.45, 0.09),
            voidColor: (0.07, 0.03, 0.03),
            seedOffset: 131
        )
    ]

    public static func biome(forLevel level: Int) -> PlanetBiome {
        let idx = max(0, level - 1) % allBiomes.count
        return allBiomes[idx]
    }
}

public final class BiomeTextureCache {
    public static let shared = BiomeTextureCache()
    private var cache: [String: CGImage] = [:]

    private init() {}

    public func terrainImage(for biome: PlanetBiome) -> CGImage {
        if let existing = cache[biome.id] { return existing }
        let img = generateSeamlessTerrain(biome: biome, size: 512)
        cache[biome.id] = img
        return img
    }

    @inline(__always)
    private func hash2(_ ix: Int, _ iy: Int, _ seed: Int) -> Double {
        var n = Int32(truncatingIfNeeded: ix &* 374761393 &+ iy &* 668265263 &+ seed &* 1442695041)
        n = (n ^ (n >> 13)) &* 1274126177
        let u = UInt32(bitPattern: n ^ (n >> 16))
        return Double(u) / 4294967295.0
    }

    @inline(__always)
    private func periodicNoise(_ x: Double, _ y: Double, period: Int, seed: Int) -> Double {
        let gx = Int(floor(x))
        let gy = Int(floor(y))
        let fx = x - Double(gx)
        let fy = y - Double(gy)
        let ux = fx * fx * (3.0 - 2.0 * fx)
        let uy = fy * fy * (3.0 - 2.0 * fy)
        let x0 = ((gx % period) + period) % period
        let y0 = ((gy % period) + period) % period
        let x1 = (x0 + 1) % period
        let y1 = (y0 + 1) % period
        let a = hash2(x0, y0, seed)
        let b = hash2(x1, y0, seed)
        let c = hash2(x0, y1, seed)
        let d = hash2(x1, y1, seed)
        return (a * (1.0 - ux) + b * ux) * (1.0 - uy) + (c * (1.0 - ux) + d * ux) * uy
    }

    private func generateSeamlessTerrain(biome: PlanetBiome, size S: Int) -> CGImage {
        let sD = Double(S)
        let seed = biome.seedOffset
        var heights = [Double](repeating: 0, count: S * S)

        // Procedural impact craters placed deterministically per biome
        var craters: [(Double, Double, Double, Double)] = []
        for i in 0..<7 {
            let cx = hash2(i, 1, seed + 500) * sD
            let cy = hash2(i, 2, seed + 500) * sD
            let cr = 22.0 + hash2(i, 3, seed + 500) * 38.0
            let cd = 0.22 + hash2(i, 4, seed + 500) * 0.16
            craters.append((cx, cy, cr, cd))
        }

        for y in 0..<S {
            let v = Double(y) / sD
            for x in 0..<S {
                let u = Double(x) / sD
                let n = periodicNoise(u * 6, v * 6, period: 6, seed: seed + 11) * 0.48
                      + periodicNoise(u * 14, v * 14, period: 14, seed: seed + 29) * 0.27
                      + periodicNoise(u * 32, v * 32, period: 32, seed: seed + 53) * 0.16
                      + periodicNoise(u * 64, v * 64, period: 64, seed: seed + 97) * 0.09

                let ridge = abs(periodicNoise(u * 10, v * 10, period: 10, seed: seed + 71) - 0.5) * 2.0
                let crackVal = ridge < 0.08 ? (0.08 - ridge) * 4.5 : 0.0

                var cr = 0.0
                let fx = Double(x), fy = Double(y)
                for (cx, cy, rad, depth) in craters {
                    var dx = abs(fx - cx); if dx > sD * 0.5 { dx = sD - dx }
                    var dy = abs(fy - cy); if dy > sD * 0.5 { dy = sD - dy }
                    let dist = hypot(dx, dy) / rad
                    if dist < 1.35 {
                        if dist < 0.85 {
                            cr -= cos((dist / 0.85) * .pi * 0.5) * depth
                        } else {
                            cr += sin(((dist - 0.85) / 0.5) * .pi) * depth * 0.42
                        }
                    }
                }
                heights[y * S + x] = max(0.0, min(1.0, n + cr - crackVal * 0.28))
            }
        }

        var pixels = [UInt8](repeating: 255, count: S * S * 4)
        for y in 0..<S {
            let ym = (y - 1 + S) % S
            let yp = (y + 1) % S
            for x in 0..<S {
                let xm = (x - 1 + S) % S
                let xp = (x + 1) % S
                let hC = heights[y * S + x]
                let gx = (heights[y * S + xp] - heights[y * S + xm]) * 6.5
                let gy = (heights[yp * S + x] - heights[ym * S + x]) * 6.5
                let light = max(-0.38, min(0.42, (-gx * 0.7 - gy * 0.7) * 0.85))
                let grain = (hash2(x, y, seed + 131) - 0.5) * 14.0

                var r, g, bl: Double
                if hC < 0.48 {
                    let t = hC / 0.48
                    r = biome.baseRGB.0 + (biome.midRGB.0 - biome.baseRGB.0) * t
                    g = biome.baseRGB.1 + (biome.midRGB.1 - biome.baseRGB.1) * t
                    bl = biome.baseRGB.2 + (biome.midRGB.2 - biome.baseRGB.2) * t
                } else {
                    let t = (hC - 0.48) / 0.52
                    r = biome.midRGB.0 + (biome.highRGB.0 - biome.midRGB.0) * t
                    g = biome.midRGB.1 + (biome.highRGB.1 - biome.midRGB.1) * t
                    bl = biome.midRGB.2 + (biome.highRGB.2 - biome.midRGB.2) * t
                }

                if hC < 0.22 {
                    let f = (0.22 - hC) / 0.22
                    r = r * (1.0 - f * 0.55) + biome.crackRGB.0 * f * 0.55
                    g = g * (1.0 - f * 0.55) + biome.crackRGB.1 * f * 0.55
                    bl = bl * (1.0 - f * 0.55) + biome.crackRGB.2 * f * 0.55
                    if hC < 0.12 && periodicNoise((Double(x) / sD) * 12, (Double(y) / sD) * 12, period: 12, seed: seed + 199) > 0.60 {
                        let vf = ((0.12 - hC) / 0.12) * 0.48
                        r += biome.veinRGB.0 * vf
                        g += biome.veinRGB.1 * vf
                        bl += biome.veinRGB.2 * vf
                    }
                }

                let mul = 1.0 + light
                let idx = (y * S + x) * 4
                pixels[idx]     = UInt8(max(0, min(255, Int(r * mul + grain))))
                pixels[idx + 1] = UInt8(max(0, min(255, Int(g * mul + grain))))
                pixels[idx + 2] = UInt8(max(0, min(255, Int(bl * mul + grain))))
                pixels[idx + 3] = 255
            }
        }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels, width: S, height: S, bitsPerComponent: 8,
            bytesPerRow: S * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            fatalError("Failed to create terrain CGContext")
        }

        // Stamp subtle pebbles & micro-rocks onto the seamless surface
        for i in 0..<150 {
            let px = hash2(i, 1, seed + 301) * sD
            let py = hash2(i, 2, seed + 301) * sD
            let pr = 1.4 + hash2(i, 3, seed + 301) * 3.2
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.28))
            ctx.fillEllipse(in: CGRect(x: px + 1.0 - pr, y: py - 1.2 - pr * 0.65, width: pr * 2.1, height: pr * 1.35))
            ctx.setFillColor(CGColor(
                red: min(1.0, (biome.highRGB.0 + 20) / 255.0),
                green: min(1.0, (biome.highRGB.1 + 20) / 255.0),
                blue: min(1.0, (biome.highRGB.2 + 24) / 255.0),
                alpha: 0.52
            ))
            ctx.fillEllipse(in: CGRect(x: px - pr, y: py - pr * 0.65, width: pr * 2.0, height: pr * 1.3))
        }

        return ctx.makeImage()!
    }
}
