import AppKit
import PhotoCore

/// A drawn landscape to practise on, for anyone who takes the tour before opening a photo.
enum SamplePhoto {
    static let url = appSupportFolder.appendingPathComponent("Sample photo.jpg")

    /// Draws the picture the first time it is needed. Slow enough to belong off the main thread.
    static func make() throws -> URL {
        if FileManager.default.fileExists(atPath: url.path) { return url }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let image = draw(width: 2400, height: 1600),
              let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 1.0])
        else { throw CocoaError(.fileWriteUnknown) }
        try jpeg.write(to: url, options: .atomic)
        return url
    }

    /// Deletes the picture and any edits saved beside it.
    static func delete() {
        for file in [url, EditStore().sidecar(for: url)] { try? FileManager.default.removeItem(at: file) }
    }

    private typealias RGB = SIMD3<Double>

    static func draw(width w: Int, height h: Int) -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let data = ctx.data else { return nil }
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let W = Double(w), H = Double(h), sun = (x: 0.66, y: 0.40)
        func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { a + (b - a) * min(max(t, 0), 1) }

        // Ridges from far to near: height of the crest, size of its waves, and color.
        let far = RGB(0.80, 0.68, 0.64), near = RGB(0.10, 0.22, 0.17)
        let ridges = 6
        var crest = [[Double]](repeating: [Double](repeating: 0, count: w), count: ridges)
        for r in 0..<ridges {
            let d = Double(r), base = 0.47 + 0.085 * d, size = 0.050 - 0.004 * d
            for x in 0..<w {
                let u = Double(x) / W
                let slow = sin(u * (5 + d * 1.3) + d * 2.1), middle = sin(u * (13 + d * 2) + d * 4.7), quick = sin(u * (37 - d * 3) + d * 1.9)
                crest[r][x] = (base + size * (0.62 * slow + 0.28 * middle + 0.10 * quick)) * H
            }
        }

        var seed: UInt64 = 0x7EE
        for y in 0..<h {
            let v = Double(y) / H
            let sky = mix(RGB(0.36, 0.54, 0.70), RGB(0.97, 0.80, 0.62), pow(min(v / 0.52, 1), 1.25))
            for x in 0..<w {
                let dx = (Double(x) / W - sun.x) * W / H, dy = v - sun.y, away = (dx * dx + dy * dy).squareRoot()
                var c = mix(sky, RGB(1, 0.90, 0.70), 0.75 * exp(-away * 5.5))
                c = mix(c, RGB(1, 0.98, 0.92), (0.047 - away) * H / 3) // the sun, with a soft edge
                for r in 0..<ridges {
                    let below = Double(y) - crest[r][x]
                    guard below > -1 else { continue }
                    let t = Double(r) / Double(ridges - 1)
                    var hill = mix(far, near, pow(t, 0.75))
                    hill = mix(hill, mix(far, RGB(0.97, 0.84, 0.70), 0.5), (1 - t) * 0.55 * min(below / (0.16 * H), 1)) // mist in the valleys
                    hill += RGB(0.10, 0.07, 0.02) * exp(-abs(dx) * 2.2) * (1 - t * 0.6)
                    c = mix(c, hill, below + 0.5)
                }
                // A little grain also keeps the long gradients smooth in 8 bits.
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let grain = (Double(seed >> 40) / Double(1 << 24) - 0.5) * 0.018
                let i = (y * w + x) * 4
                for k in 0..<3 { bytes[i + k] = UInt8(min(max((c[k] + grain) * 255 + 0.5, 0), 255)) }
            }
        }

        // A lone tree on the nearest hill.
        let foot = CGPoint(x: 0.27 * W, y: H - crest[ridges - 1][Int(0.27 * W)] - 0.02 * H)
        ctx.setLineCap(.round)
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / Double(1 << 24)
        }
        func branch(_ from: CGPoint, _ angle: Double, _ length: Double, _ thick: Double, _ left: Int) {
            let to = CGPoint(x: from.x + cos(angle) * length, y: from.y + sin(angle) * length)
            ctx.setStrokeColor(CGColor(srgbRed: 0.10, green: 0.12, blue: 0.09, alpha: 1))
            ctx.setLineWidth(thick); ctx.move(to: from); ctx.addLine(to: to); ctx.strokePath()
            if left <= 3 {
                for _ in 0..<5 {
                    let s = H * (0.006 + 0.010 * random()), g = random()
                    ctx.setFillColor(CGColor(srgbRed: 0.10 + 0.13 * g, green: 0.21 + 0.15 * g, blue: 0.13 + 0.03 * g, alpha: 0.9))
                    ctx.fillEllipse(in: CGRect(x: to.x + (random() - 0.5) * H * 0.045 - s, y: to.y + (random() - 0.5) * H * 0.035 - s, width: 2 * s, height: 1.6 * s))
                }
            }
            guard left > 0 else { return }
            for turn in [-0.42, 0.40] { branch(to, angle + turn + (random() - 0.5) * 0.35, length * (0.74 + 0.1 * random()), thick * 0.68, left - 1) }
        }
        branch(foot, .pi / 2 + 0.04, 0.085 * H, 0.017 * H, 7)
        return ctx.makeImage()
    }
}
