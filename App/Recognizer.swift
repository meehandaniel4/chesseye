import UIKit

/// Finds a chessboard in a screenshot and reads the pieces on it — fully on-device.
/// 1. Board: search for the square whose 8x8 corner samples look most like a checkerboard.
/// 2. Pieces: per square, separate the piece from the square colour, then match its
///    silhouette against templates made from 21 different piece sets.
enum Recognizer {

    struct ScanResult {
        var board: Board
        var whiteAtBottom: Bool
    }

    enum ScanError: LocalizedError {
        case badImage, noBoard
        var errorDescription: String? {
            switch self {
            case .badImage: return "Couldn't read that image."
            case .noBoard: return "Couldn't find a chessboard in that screenshot."
            }
        }
    }

    static func scan(_ image: UIImage) throws -> ScanResult {
        guard let cg = normalized(image).cgImage else { throw ScanError.badImage }
        guard let rect = detectBoard(cg) else { throw ScanError.noBoard }
        guard let img = Img(cg, width: 800) else { throw ScanError.badImage }

        let x0 = rect.x * 800, y0 = rect.y * 800, q = rect.size * 800 / 8
        var grid: [[Piece?]] = Array(repeating: Array(repeating: nil, count: 8), count: 8)
        for r in 0..<8 {
            for c in 0..<8 {
                grid[r][c] = readSquare(img, x0: x0 + Float(c) * q, y0: y0 + Float(r) * q, q: q)
            }
        }

        // Which side is at the bottom? Prefer the white king's half, else count pieces.
        var whiteAtBottom = true
        var wKingRow: Int? = nil
        var bottomWhite = 0, topWhite = 0
        for r in 0..<8 {
            for c in 0..<8 {
                guard let p = grid[r][c], p.color == .white else { continue }
                if p.type == "K" { wKingRow = r }
                if r >= 4 { bottomWhite += 1 } else { topWhite += 1 }
            }
        }
        if let kr = wKingRow { whiteAtBottom = kr >= 4 } else { whiteAtBottom = bottomWhite >= topWhite }

        var board = Board()
        for r in 0..<8 {
            for c in 0..<8 {
                let rank = whiteAtBottom ? 7 - r : r
                let file = whiteAtBottom ? c : 7 - c
                board[rank * 8 + file] = grid[r][c]
            }
        }
        return ScanResult(board: board, whiteAtBottom: whiteAtBottom)
    }

    // MARK: - Pixel access

    struct Img {
        let w: Int
        let h: Int
        let data: [UInt8]

        init?(_ cg: CGImage, width: Int) {
            let w = width
            let h = max(1, Int((Double(cg.height) * Double(width) / Double(cg.width)).rounded()))
            var buf = [UInt8](repeating: 0, count: w * h * 4)
            let ok: Bool = buf.withUnsafeMutableBytes { ptr in
                guard let ctx = CGContext(data: ptr.baseAddress, width: w, height: h,
                                          bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            self.w = w
            self.h = h
            self.data = buf
        }

        @inline(__always) func px(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let xx = min(max(x, 0), w - 1), yy = min(max(y, 0), h - 1)
            let i = (yy * w + xx) * 4
            return SIMD3(Float(data[i]), Float(data[i + 1]), Float(data[i + 2]))
        }
    }

    private static func normalized(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    @inline(__always) private static func dist(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return (d * d).sum().squareRoot()
    }

    private static func median(_ v: [SIMD3<Float>]) -> SIMD3<Float> {
        guard !v.isEmpty else { return .zero }
        let mid = v.count / 2
        let r = v.map { $0.x }.sorted()[mid]
        let g = v.map { $0.y }.sorted()[mid]
        let b = v.map { $0.z }.sorted()[mid]
        return SIMD3(r, g, b)
    }

    // MARK: - Board detection

    /// How checkerboard-like the 8x8 grid at (x0, y0) with square size q looks.
    private static func score(_ img: Img, _ x0: Float, _ y0: Float, _ q: Float, _ f: Float) -> Float {
        var light: [SIMD3<Float>] = []
        var dark: [SIMD3<Float>] = []
        light.reserveCapacity(128)
        dark.reserveCapacity(128)
        let offs: [(Float, Float)] = [(f, f), (1 - f, f), (f, 1 - f), (1 - f, 1 - f)]
        for r in 0..<8 {
            for c in 0..<8 {
                for (fx, fy) in offs {
                    let p = img.px(Int(x0 + (Float(c) + fx) * q), Int(y0 + (Float(r) + fy) * q))
                    if (r + c) % 2 == 0 { light.append(p) } else { dark.append(p) }
                }
            }
        }
        let ml = median(light), md = median(dark)
        let sep = dist(ml, md)
        var sl: Float = 0, sd: Float = 0
        for p in light { sl += dist(p, ml) }
        for p in dark { sd += dist(p, md) }
        let spread = sl / Float(light.count) + sd / Float(dark.count)
        return sep - 1.5 * spread
    }

    /// Returns the board's top-left corner and size as fractions of the image width.
    static func detectBoard(_ cg: CGImage) -> (x: Float, y: Float, size: Float)? {
        guard let small = Img(cg, width: 300) else { return nil }
        var best: (Float, Int, Int, Int) = (-.infinity, 0, 0, 0)
        var s = small.w / 2
        while s <= small.w {
            var y0 = 0
            while y0 + s <= small.h {
                var x0 = 0
                while x0 + s <= small.w {
                    let sc = score(small, Float(x0), Float(y0), Float(s) / 8, 0.12)
                    if sc > best.0 { best = (sc, x0, y0, s) }
                    x0 += 3
                }
                y0 += 3
            }
            s += 4
        }
        guard best.0 > 10 else { return nil }

        // Refine on a sharper image, sampling close to the square edges.
        guard let big = Img(cg, width: 600) else { return nil }
        let bx = best.1 * 2, by = best.2 * 2, bs = best.3 * 2
        var cands: [(Float, Int, Int, Int)] = []
        for s in (bs - 12)...(bs + 12) {
            for y0 in (by - 12)...(by + 12) {
                for x0 in (bx - 12)...(bx + 12) {
                    if x0 < 0 || y0 < 0 || x0 + s > big.w || y0 + s > big.h { continue }
                    cands.append((score(big, Float(x0), Float(y0), Float(s) / 8, 0.04), x0, y0, s))
                }
            }
        }
        guard let top = cands.map({ $0.0 }).max() else { return nil }
        // Many alignments score the same; the largest consistent board is the real one.
        let good = cands.filter { $0.0 >= top - 0.03 * abs(top) - 1 }
        guard let size = good.map({ $0.3 }).max() else { return nil }
        let sel = good.filter { $0.3 == size }
        let x = Float(sel.map { $0.1 }.reduce(0, +)) / Float(sel.count)
        let y = Float(sel.map { $0.2 }.reduce(0, +)) / Float(sel.count)
        return (x / 600, y / 600, Float(size) / 600)
    }

    // MARK: - Piece reading

    private static let S = 64

    private static func readSquare(_ img: Img, x0: Float, y0: Float, q: Float) -> Piece? {
        let S = Self.S
        var sq = [SIMD3<Float>](repeating: .zero, count: S * S)
        for j in 0..<S {
            for i in 0..<S {
                let x = x0 + (Float(i) + 0.5) * q / Float(S)
                let y = y0 + (Float(j) + 0.5) * q / Float(S)
                sq[j * S + i] = img.px(Int(x), Int(y))
            }
        }
        // Square colour from the four corners (also works on highlighted squares).
        var corners: [SIMD3<Float>] = []
        for j in 1...4 {
            for i in 1...4 {
                corners.append(sq[j * S + i])
                corners.append(sq[j * S + (S - 1 - i)])
                corners.append(sq[(S - 1 - j) * S + i])
                corners.append(sq[(S - 1 - j) * S + (S - 1 - i)])
            }
        }
        let bg = median(corners)

        var mask = [Bool](repeating: false, count: S * S)
        var count = 0
        for j in 2..<(S - 2) {
            for i in 2..<(S - 2) where dist(sq[j * S + i], bg) > 45 {
                mask[j * S + i] = true
                count += 1
            }
        }
        if Float(count) / Float(S * S) < 0.06 { return nil }

        let filled = fillHoles(mask, S)
        var inside = 0, bright = 0
        for k in 0..<(S * S) where filled[k] {
            inside += 1
            let p = sq[k]
            if 0.299 * p.x + 0.587 * p.y + 0.114 * p.z > 150 { bright += 1 }
        }
        let color: PieceColor = Float(bright) / Float(max(inside, 1)) > 0.4 ? .white : .black
        guard let d = descriptor(filled, S) else { return nil }
        return Piece(type: classify(d), color: color)
    }

    private static func fillHoles(_ m: [Bool], _ n: Int) -> [Bool] {
        var outside = [Bool](repeating: false, count: n * n)
        var stack: [Int] = []
        for k in 0..<n {
            stack.append(k); stack.append((n - 1) * n + k)
            stack.append(k * n); stack.append(k * n + n - 1)
        }
        while let i = stack.popLast() {
            if outside[i] || m[i] { continue }
            outside[i] = true
            let x = i % n, y = i / n
            if y > 0 { stack.append(i - n) }
            if y < n - 1 { stack.append(i + n) }
            if x > 0 { stack.append(i - 1) }
            if x < n - 1 { stack.append(i + 1) }
        }
        return outside.map { !$0 }
    }

    struct Descriptor {
        var h: Float
        var w: Float
        var grid: [Float]
    }

    private static let G = 16

    private static func descriptor(_ m: [Bool], _ n: Int) -> Descriptor? {
        var minX = n, maxX = -1, minY = n, maxY = -1
        for y in 0..<n {
            for x in 0..<n where m[y * n + x] {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        let ch = maxY - minY + 1, cw = maxX - minX + 1
        var grid = [Float](repeating: 0, count: G * G)
        for gy in 0..<G {
            let a0 = gy * ch / G, a1 = max(a0 + 1, (gy + 1) * ch / G)
            for gx in 0..<G {
                let b0 = gx * cw / G, b1 = max(b0 + 1, (gx + 1) * cw / G)
                var on = 0
                for y in a0..<a1 {
                    for x in b0..<b1 where m[(minY + y) * n + minX + x] { on += 1 }
                }
                grid[gy * G + gx] = Float(on) / Float((a1 - a0) * (b1 - b0))
            }
        }
        return Descriptor(h: Float(ch) / Float(n), w: Float(cw) / Float(n), grid: grid)
    }

    private static let templates: [(Character, Descriptor)] = PieceTemplates.raw.map { t in
        var grid: [Float] = []
        grid.reserveCapacity(256)
        let bytes = Array(t.3.utf8)
        var i = 0
        while i + 1 < bytes.count {
            let hex = String(decoding: bytes[i...(i + 1)], as: UTF8.self)
            grid.append(Float(UInt8(hex, radix: 16) ?? 0) / 255)
            i += 2
        }
        return (t.0, Descriptor(h: t.1, w: t.2, grid: grid))
    }

    private static func classify(_ d: Descriptor) -> Character {
        var scored: [(Float, Character)] = templates.map { t in
            var e: Float = 0
            for k in 0..<d.grid.count {
                let diff = d.grid[k] - t.1.grid[k]
                e += diff * diff
            }
            e /= Float(d.grid.count)
            let dh = d.h - t.1.h, dw = d.w - t.1.w
            return (e + 2 * (dh * dh + dw * dw), t.0)
        }
        scored.sort { $0.0 < $1.0 }
        var votes: [Character: Float] = [:]
        for (dist, type) in scored.prefix(5) {
            votes[type, default: 0] += 1 / (dist + 0.001)
        }
        return votes.max(by: { $0.value < $1.value })?.key ?? "P"
    }
}
