import Foundation

struct EngineLine: Identifiable, Equatable {
    var id: Int { multipv }
    var multipv: Int
    var depth: Int
    /// Centipawns from White's point of view
    var cp: Int?
    /// Mate in N from White's point of view (negative = Black mates)
    var mate: Int?
    var pv: [String]

    var evalText: String {
        if let m = mate { return m > 0 ? "M\(m)" : "-M\(-m)" }
        let v = Double(cp ?? 0) / 100
        return v > 0 ? String(format: "+%.1f", v) : String(format: "%.1f", v)
    }

    /// 0...1, share of the eval bar that belongs to White.
    var whiteShare: Double {
        if let m = mate { return m > 0 ? 1 : 0 }
        return 1 / (1 + exp(-Double(cp ?? 0) / 250))
    }
}

/// Stockfish 17.1 running inside the app, spoken to over UCI.
@MainActor
final class StockfishEngine: ObservableObject {
    static let shared = StockfishEngine()

    @Published private(set) var lines: [EngineLine] = []
    @Published private(set) var isThinking = false
    @Published private(set) var depth = 0

    private var started = false
    private var buffer = Data()
    private var staleSearches = 0
    private var whiteToMove = true
    private var outputHandle: FileHandle?

    var bestLine: EngineLine? { lines.first }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        let bundle = Bundle.main.bundlePath
        FileManager.default.changeCurrentDirectoryPath(bundle)
        sf_start(Bundle.main.executablePath ?? "\(bundle)/ChessEye")

        let fh = FileHandle(fileDescriptor: sf_output_fd(), closeOnDealloc: false)
        fh.readabilityHandler = { h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in StockfishEngine.shared.consume(data) }
        }
        outputHandle = fh

        send("uci")
        // Point Stockfish at the bundled networks (the bigger file is the main net).
        let nets = ((try? FileManager.default.contentsOfDirectory(atPath: bundle)) ?? [])
            .filter { $0.hasSuffix(".nnue") }
            .map { "\(bundle)/\($0)" }
            .sorted { fileSize($0) > fileSize($1) }
        if nets.count >= 2 {
            send("setoption name EvalFile value \(nets[0])")
            send("setoption name EvalFileSmall value \(nets[1])")
        }
        let cores = ProcessInfo.processInfo.activeProcessorCount
        send("setoption name Threads value \(max(1, min(4, cores - 2)))")
        send("setoption name Hash value 64")
        send("setoption name MultiPV value 3")
        send("isready")
    }

    private func fileSize(_ path: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int) ?? 0
    }

    func analyze(fen: String, whiteToMove: Bool, seconds: Double = 3) {
        startIfNeeded()
        if isThinking {
            staleSearches += 1
            send("stop")
        }
        self.whiteToMove = whiteToMove
        lines = []
        depth = 0
        isThinking = true
        send("position fen \(fen)")
        send("go movetime \(Int(seconds * 1000))")
    }

    func stop() {
        if isThinking {
            staleSearches += 1
            send("stop")
            isThinking = false
        }
    }

    private func send(_ cmd: String) {
        sf_send(cmd)
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 10) {
            let lineData = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            handle(line: String(decoding: lineData, as: UTF8.self))
        }
    }

    private func handle(line: String) {
        if line.hasPrefix("bestmove") {
            if staleSearches > 0 { staleSearches -= 1 } else { isThinking = false }
            return
        }
        guard staleSearches == 0, line.hasPrefix("info"), !line.contains(" currmove "),
              !line.contains("bound "), let pvRange = line.range(of: " pv ") else { return }

        let tokens = line[..<pvRange.lowerBound].split(separator: " ").map(String.init)
        let pv = line[pvRange.upperBound...].split(separator: " ").map(String.init)
        var info = EngineLine(multipv: 1, depth: 0, cp: nil, mate: nil, pv: pv)
        var i = 0
        while i < tokens.count {
            switch tokens[i] {
            case "multipv": if i + 1 < tokens.count { info.multipv = Int(tokens[i + 1]) ?? 1 }
            case "depth": if i + 1 < tokens.count { info.depth = Int(tokens[i + 1]) ?? 0 }
            case "cp": if i + 1 < tokens.count { info.cp = Int(tokens[i + 1]) }
            case "mate": if i + 1 < tokens.count { info.mate = Int(tokens[i + 1]) }
            default: break
            }
            i += 1
        }
        // Stockfish scores from the side to move; flip to White's view.
        if !whiteToMove {
            info.cp = info.cp.map { -$0 }
            info.mate = info.mate.map { -$0 }
        }
        depth = max(depth, info.depth)
        var updated = lines.filter { $0.multipv != info.multipv }
        updated.append(info)
        updated.sort { $0.multipv < $1.multipv }
        lines = updated
    }
}
