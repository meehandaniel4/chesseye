import UIKit

/// Finds a chessboard in a screenshot and reads the pieces on it — fully on-device.
/// 1. Board: search for the square whose 8x8 corner samples look most like a checkerboard.
/// 2. Pieces: per square, separate the piece from the square colour and describe it by
///    outline shape, inner lines and brightness; a k-NN vote over ~5000 reference pieces
///    picks the type, the board's light/dark groups pick the colour, then chess rules
///    (one king each, no pawns on the back rank) clean up the guesses.
enum Recognizer {

    struct ScanResult {
        var board: Board
        var whiteAtBottom: Bool
        /// Features of each occupied square (by board index) so corrections can be learned.
        var features: [Int: Features]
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

        // 1. Shape + colour features for every occupied square.
        struct Cell { var r: Int; var c: Int; var f: Features; var types: [Character: Float] }
        var cells: [Cell] = []
        let learned = LearnedPieces.all
        for r in 0..<8 {
            for c in 0..<8 {
                if let f = features(img, x0: x0 + Float(c) * q, y0: y0 + Float(r) * q, q: q) {
                    cells.append(Cell(r: r, c: c, f: f, types: typeScores(f, learned: learned)))
                }
            }
        }

        // 2. White vs black: split this board's pieces into a light and a dark group.
        let colors = splitColors(cells.map { $0.f.lum })
        var labels: [(r: Int, c: Int, color: PieceColor, type: Character, scores: [Character: Float], f: Features)] =
            zip(cells, colors).map { cell, color in
                (cell.r, cell.c, color, best(cell.types, among: Piece.allTypes), cell.types, cell.f)
            }

        // 3. Sanity: exactly one king per side (the most king-like piece).
        for color in [PieceColor.white, .black] {
            let mine = labels.indices.filter { labels[$0].color == color }
            guard let king = mine.max(by: { (labels[$0].scores["K"] ?? 0) < (labels[$1].scores["K"] ?? 0) }) else { continue }
            for i in mine {
                if i == king { labels[i].type = "K" }
                else if labels[i].type == "K" { labels[i].type = best(labels[i].scores, among: ["Q", "R", "B", "N", "P"]) }
            }
        }

        // 4. Orientation: the white king's half is usually the player's side.
        var whiteAtBottom = true
        if let wk = labels.first(where: { $0.color == .white && $0.type == "K" }) {
            whiteAtBottom = wk.r >= 4
        }

        var board = Board()
        var feats: [Int: Features] = [:]
        for l in labels {
            var type = l.type
            // 5. Pawns can't stand on the first or last rank.
            if type == "P" && (l.r == 0 || l.r == 7) { type = best(l.scores, among: ["Q", "R", "B", "N"]) }
            let rank = whiteAtBottom ? 7 - l.r : l.r
            let file = whiteAtBottom ? l.c : 7 - l.c
            board[rank * 8 + file] = Piece(type: type, color: l.color)
            feats[rank * 8 + file] = l.f
        }
        return ScanResult(board: board, whiteAtBottom: whiteAtBottom, features: feats)
    }

    private static func best(_ scores: [Character: Float], among types: [Character]) -> Character {
        types.max(by: { (scores[$0] ?? 0) < (scores[$1] ?? 0) }) ?? types[0]
    }

    /// 2-means on mean piece brightness → white / black for each piece.
    private static func splitColors(_ lums: [Float]) -> [PieceColor] {
        guard var lo = lums.min(), var hi = lums.max() else { return [] }
        if hi - lo < 40 { return lums.map { $0 > 120 ? .white : .black } }
        for _ in 0..<10 {
            let a = lums.filter { abs($0 - lo) <= abs($0 - hi) }
            let b = lums.filter { abs($0 - lo) > abs($0 - hi) }
            if !a.isEmpty { lo = a.reduce(0, +) / Float(a.count) }
            if !b.isEmpty { hi = b.reduce(0, +) / Float(b.count) }
        }
        return lums.map { abs($0 - lo) <= abs($0 - hi) ? .black : .white }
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

    // MARK: - Piece reading (shape + colour)

    private static let S = 64
    private static let G = 16   // silhouette grid
    private static let E = 12   // inner-detail (edge) grid

    struct Features: Codable {
        var h: Float          // piece height / square
        var w: Float          // piece width / square
        var bright: Float     // share of bright pixels inside the piece
        var lum: Float        // mean brightness inside the piece (0-255)
        var sil: [Float]      // outline shape, G*G
        var edg: [Float]      // inner lines (bishop slit, crown points, king cross…), E*E
    }

    private static func features(_ img: Img, x0: Float, y0: Float, q: Float) -> Features? {
        let S = Self.S
        // Sample the square at 64x64 with 2x2 supersampling.
        var sq = [SIMD3<Float>](repeating: .zero, count: S * S)
        for j in 0..<S {
            for i in 0..<S {
                var acc = SIMD3<Float>(repeating: 0)
                for (dx, dy) in [(Float(0.25), Float(0.25)), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                    acc += img.px(Int(x0 + (Float(i) + dx) * q / Float(S)), Int(y0 + (Float(j) + dy) * q / Float(S)))
                }
                sq[j * S + i] = acc / 4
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
            for i in 2..<(S - 2) where dist(sq[j * S + i], bg) > 40 {
                mask[j * S + i] = true
                count += 1
            }
        }
        if Float(count) / Float(S * S) < 0.06 { return nil }
        let filled = fillHoles(mainBlobs(mask, S), S)

        var minX = S, maxX = -1, minY = S, maxY = -1
        var inside = 0, bright = 0
        var lumSum: Float = 0
        var lum = [Float](repeating: 0, count: S * S)
        for k in 0..<(S * S) {
            let p = sq[k]
            lum[k] = 0.299 * p.x + 0.587 * p.y + 0.114 * p.z
            guard filled[k] else { continue }
            let x = k % S, y = k / S
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            inside += 1
            lumSum += lum[k]
            if lum[k] > 150 { bright += 1 }
        }
        guard inside > 0 else { return nil }

        var grad = [Float](repeating: 0, count: S * S)
        for y in 1..<(S - 1) {
            for x in 1..<(S - 1) where filled[y * S + x] {
                let gx = lum[y * S + x + 1] - lum[y * S + x - 1]
                let gy = lum[(y + 1) * S + x] - lum[(y - 1) * S + x]
                grad[y * S + x] = abs(gx) + abs(gy)
            }
        }
        let silSrc = filled.map { $0 ? Float(1) : 0 }
        let sil = grid(silSrc, S, minY, maxY + 1, minX, maxX + 1, G)
        var edg = grid(grad, S, minY, maxY + 1, minX, maxX + 1, E)
        if let mx = edg.max(), mx > 0 { edg = edg.map { $0 / mx } }

        return Features(h: Float(maxY - minY + 1) / Float(S), w: Float(maxX - minX + 1) / Float(S),
                        bright: Float(bright) / Float(inside), lum: lumSum / Float(inside),
                        sil: sil, edg: edg)
    }

    private static func grid(_ a: [Float], _ n: Int, _ y0: Int, _ y1: Int, _ x0: Int, _ x1: Int, _ g: Int) -> [Float] {
        let ch = y1 - y0, cw = x1 - x0
        var out = [Float](repeating: 0, count: g * g)
        for gy in 0..<g {
            let a0 = gy * ch / g, a1 = max(a0 + 1, (gy + 1) * ch / g)
            for gx in 0..<g {
                let b0 = gx * cw / g, b1 = max(b0 + 1, (gx + 1) * cw / g)
                var sum: Float = 0
                for y in a0..<a1 {
                    for x in b0..<b1 { sum += a[(y0 + y) * n + x0 + x] }
                }
                out[gy * g + gx] = sum / Float((a1 - a0) * (b1 - b0))
            }
        }
        return out
    }

    /// Keeps the biggest connected blob plus any blob at least 20% of its size, so
    /// coordinate labels in square corners and move dots don't count as piece shape.
    private static func mainBlobs(_ m: [Bool], _ n: Int) -> [Bool] {
        var label = [Int](repeating: 0, count: n * n)
        var sizes: [Int] = [0]
        var stack: [Int] = []
        for start in 0..<(n * n) where m[start] && label[start] == 0 {
            let id = sizes.count
            var size = 0
            label[start] = id
            stack.append(start)
            while let i = stack.popLast() {
                size += 1
                let x = i % n, y = i / n
                var next: [Int] = []
                if y > 0 { next.append(i - n) }
                if y < n - 1 { next.append(i + n) }
                if x > 0 { next.append(i - 1) }
                if x < n - 1 { next.append(i + 1) }
                for j in next where m[j] && label[j] == 0 {
                    label[j] = id
                    stack.append(j)
                }
            }
            sizes.append(size)
        }
        guard sizes.count > 2, let biggest = sizes.max() else { return m }
        let keep = Set(sizes.indices.filter { $0 > 0 && Float(sizes[$0]) >= 0.2 * Float(biggest) })
        return label.map { keep.contains($0) }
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

    /// ~5000 reference pieces: 34 piece sets x 6 board themes x light/dark squares,
    /// run through the same feature extractor (generated by tools/feat.py).
    private static let templates: [(type: Character, f: Features)] = {
        guard let url = Bundle.main.url(forResource: "PieceTemplates", withExtension: "bin"),
              let data = try? Data(contentsOf: url), data.count > 8 else { return [] }
        let bytes = [UInt8](data)
        let codes: [Character] = ["P", "N", "B", "R", "Q", "K"]
        let n = Int(bytes[4]) | Int(bytes[5]) << 8 | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
        let rec = 4 + G * G + E * E
        var out: [(type: Character, f: Features)] = []
        out.reserveCapacity(n)
        var o = 8
        for _ in 0..<n where o + rec <= bytes.count {
            let type = codes[Int(bytes[o]) % 6]
            let f = Features(h: Float(bytes[o + 1]) / 255, w: Float(bytes[o + 2]) / 255,
                             bright: Float(bytes[o + 3]) / 255, lum: 0,
                             sil: bytes[(o + 4)..<(o + 4 + G * G)].map { Float($0) / 255 },
                             edg: bytes[(o + 4 + G * G)..<(o + rec)].map { Float($0) / 255 })
            out.append((type: type, f: f))
            o += rec
        }
        return out
    }()

    /// k-nearest-neighbour vote over templates → probability for each piece type.
    private static func typeScores(_ d: Features, learned: [(type: Character, f: Features)]) -> [Character: Float] {
        var top: [(Float, Character)] = []
        for t in learned + templates {
            var es: Float = 0
            for k in 0..<d.sil.count { let x = d.sil[k] - t.f.sil[k]; es += x * x }
            var ee: Float = 0
            for k in 0..<d.edg.count { let x = d.edg[k] - t.f.edg[k]; ee += x * x }
            let dh = d.h - t.f.h, dw = d.w - t.f.w, db = d.bright - t.f.bright
            let dist = es / Float(d.sil.count) + 2 * ee / Float(d.edg.count)
                + 2 * (dh * dh + dw * dw) + db * db
            if top.count < 7 {
                top.append((dist, t.type))
                top.sort { $0.0 < $1.0 }
            } else if dist < top[6].0 {
                top[6] = (dist, t.type)
                top.sort { $0.0 < $1.0 }
            }
        }
        var votes: [Character: Float] = [:]
        for (dist, type) in top { votes[type, default: 0] += 1 / (dist + 0.001) }
        let total = votes.values.reduce(0, +)
        return total > 0 ? votes.mapValues { $0 / total } : ["P": 1]
    }
}

/// Pieces the user has corrected. Their features become extra templates, so custom
/// styles (chess.com bots, themed sets…) are recognised after one fix.
enum LearnedPieces {
    private struct Entry: Codable {
        var type: String
        var f: Recognizer.Features
    }

    private static let lock = NSLock()
    private static var cache: [Entry]?
    private static let limit = 1000
    private static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("learned-pieces.json")
    }

    private static func load() -> [Entry] {
        if let cache { return cache }
        let entries = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))) ?? []
        cache = entries
        return entries
    }

    static var all: [(type: Character, f: Recognizer.Features)] {
        lock.lock(); defer { lock.unlock() }
        return load().compactMap { e in e.type.first.map { (type: $0, f: e.f) } }
    }

    static var count: Int {
        lock.lock(); defer { lock.unlock() }
        return load().count
    }

    static func add(_ items: [(Character, Recognizer.Features)]) {
        lock.lock(); defer { lock.unlock() }
        var entries = load()
        entries += items.map { Entry(type: String($0.0), f: $0.1) }
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
        cache = entries
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        cache = []
        try? FileManager.default.removeItem(at: url)
    }
}
