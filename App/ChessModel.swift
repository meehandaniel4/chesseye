import Foundation

enum PieceColor: Equatable {
    case white, black
    var opposite: PieceColor { self == .white ? .black : .white }
}

struct Piece: Hashable {
    /// One of P N B R Q K
    var type: Character
    var color: PieceColor

    var fenChar: Character { color == .white ? type : Character(type.lowercased()) }
    var imageName: String { (color == .white ? "w" : "b") + String(type) }

    static let allTypes: [Character] = ["K", "Q", "R", "B", "N", "P"]
}

struct UCIMove {
    var from: Int
    var to: Int
    var promo: Character?

    init?(_ s: String) {
        let c = Array(s.lowercased())
        guard c.count >= 4,
              let f1 = Board.fileIndex(c[0]), let r1 = Board.rankIndex(c[1]),
              let f2 = Board.fileIndex(c[2]), let r2 = Board.rankIndex(c[3]) else { return nil }
        from = r1 * 8 + f1
        to = r2 * 8 + f2
        promo = c.count >= 5 ? Character(String(c[4]).uppercased()) : nil
    }
}

/// Squares are indexed rank * 8 + file, with rank 0 = rank 1 and file 0 = the a-file.
struct Board: Equatable {
    var squares: [Piece?] = Array(repeating: nil, count: 64)

    subscript(_ i: Int) -> Piece? {
        get { squares[i] }
        set { squares[i] = newValue }
    }

    static func fileIndex(_ c: Character) -> Int? {
        guard let a = c.asciiValue, a >= 97, a <= 104 else { return nil }
        return Int(a) - 97
    }

    static func rankIndex(_ c: Character) -> Int? {
        guard let d = c.wholeNumberValue, d >= 1, d <= 8 else { return nil }
        return d - 1
    }

    static func name(_ sq: Int) -> String {
        let files = Array("abcdefgh")
        return "\(files[sq % 8])\(sq / 8 + 1)"
    }

    static var startingPosition: Board {
        var b = Board()
        let back: [Character] = ["R", "N", "B", "Q", "K", "B", "N", "R"]
        for f in 0..<8 {
            b[f] = Piece(type: back[f], color: .white)
            b[8 + f] = Piece(type: "P", color: .white)
            b[48 + f] = Piece(type: "P", color: .black)
            b[56 + f] = Piece(type: back[f], color: .black)
        }
        return b
    }

    /// True when this is (almost) the starting position, either way up — a new game.
    var looksLikeNewGame: Bool {
        let start = Board.startingPosition
        let pieces = squares.compactMap { $0 }.count
        guard pieces >= 28 && pieces <= 32 else { return false }
        let same = (0..<64).filter { start[$0] != nil && squares[$0] == start[$0] }.count
        let flipped = (0..<64).filter { start[$0] != nil && squares[63 - $0] == start[$0] }.count
        return max(same, flipped) >= 28
    }

    /// Same position turned 180° (used when the scan guessed the wrong side at the bottom).
    var rotated: Board { Board(squares: squares.reversed()) }

    // MARK: FEN

    func fen(whiteToMove: Bool, castling: String? = nil, ep: Int? = nil) -> String {
        var rows: [String] = []
        for rank in stride(from: 7, through: 0, by: -1) {
            var row = ""
            var empty = 0
            for file in 0..<8 {
                if let p = squares[rank * 8 + file] {
                    if empty > 0 { row += String(empty); empty = 0 }
                    row.append(p.fenChar)
                } else {
                    empty += 1
                }
            }
            if empty > 0 { row += String(empty) }
            rows.append(row)
        }
        // Only keep rights whose king and rook are still in place, so Stockfish gets a valid FEN.
        let possible = inferredCastling
        let rights = (castling ?? possible).filter { possible.contains($0) }
        let castle = rights.isEmpty ? "-" : rights
        let epText = ep.map { Board.name($0) } ?? "-"
        return "\(rows.joined(separator: "/")) \(whiteToMove ? "w" : "b") \(castle) \(epText) 0 1"
    }

    /// Castling rights guessed from kings and rooks still on their home squares.
    var inferredCastling: String {
        var castling = ""
        let wk = Piece(type: "K", color: .white), wr = Piece(type: "R", color: .white)
        let bk = Piece(type: "K", color: .black), br = Piece(type: "R", color: .black)
        if squares[4] == wk {
            if squares[7] == wr { castling += "K" }
            if squares[0] == wr { castling += "Q" }
        }
        if squares[60] == bk {
            if squares[63] == br { castling += "k" }
            if squares[56] == br { castling += "q" }
        }
        return castling
    }

    // MARK: Validation

    func kingSquare(_ c: PieceColor) -> Int? {
        squares.firstIndex(where: { $0 == Piece(type: "K", color: c) })
    }

    func isAttacked(_ sq: Int, by c: PieceColor) -> Bool {
        let f = sq % 8, r = sq / 8
        func at(_ ff: Int, _ rr: Int) -> Piece? {
            guard (0..<8).contains(ff), (0..<8).contains(rr) else { return nil }
            return squares[rr * 8 + ff]
        }
        let pawnRank = c == .white ? r - 1 : r + 1
        for df in [-1, 1] {
            if let p = at(f + df, pawnRank), p.color == c, p.type == "P" { return true }
        }
        let knight = [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)]
        for (df, dr) in knight {
            if let p = at(f + df, r + dr), p.color == c, p.type == "N" { return true }
        }
        for df in -1...1 {
            for dr in -1...1 where df != 0 || dr != 0 {
                if let p = at(f + df, r + dr), p.color == c, p.type == "K" { return true }
            }
        }
        let rays: [(Int, Int, Set<Character>)] = [
            (1, 0, ["R", "Q"]), (-1, 0, ["R", "Q"]), (0, 1, ["R", "Q"]), (0, -1, ["R", "Q"]),
            (1, 1, ["B", "Q"]), (1, -1, ["B", "Q"]), (-1, 1, ["B", "Q"]), (-1, -1, ["B", "Q"]),
        ]
        for (df, dr, types) in rays {
            var ff = f + df, rr = r + dr
            while (0..<8).contains(ff) && (0..<8).contains(rr) {
                if let p = squares[rr * 8 + ff] {
                    if p.color == c && types.contains(p.type) { return true }
                    break
                }
                ff += df
                rr += dr
            }
        }
        return false
    }

    /// Returns a human readable problem, or nil if Stockfish can safely analyse this position.
    func problem(whiteToMove: Bool) -> String? {
        for c in [PieceColor.white, .black] {
            let name = c == .white ? "White" : "Black"
            let kings = squares.filter { $0 == Piece(type: "K", color: c) }.count
            if kings == 0 { return "\(name) has no king — tap Edit to add it." }
            if kings > 1 { return "\(name) has \(kings) kings — tap Edit to fix the board." }
            let count = squares.filter { $0?.color == c }.count
            if count > 16 { return "\(name) has more than 16 pieces." }
            let pawns = squares.filter { $0 == Piece(type: "P", color: c) }.count
            if pawns > 8 { return "\(name) has more than 8 pawns." }
        }
        for f in 0..<8 where squares[f]?.type == "P" || squares[56 + f]?.type == "P" {
            return "There's a pawn on the first or last rank — tap Edit to fix it."
        }
        let waiting: PieceColor = whiteToMove ? .black : .white
        if let k = kingSquare(waiting), isAttacked(k, by: waiting.opposite) {
            return "The side that isn't moving is in check. Switch who's to move?"
        }
        return nil
    }

    // MARK: Moves

    func moveLabel(_ uci: String) -> String {
        guard let m = UCIMove(uci), let p = squares[m.from] else { return uci }
        let dest = Board.name(m.to)
        let fromFile = Array("abcdefgh")[m.from % 8]
        if p.type == "K" && abs(m.from % 8 - m.to % 8) == 2 {
            return m.to % 8 == 6 ? "O-O" : "O-O-O"
        }
        let capture = squares[m.to] != nil
        if p.type == "P" {
            var s = (capture || m.from % 8 != m.to % 8) ? "\(fromFile)x\(dest)" : dest
            if let promo = m.promo { s += "=\(promo)" }
            return s
        }
        return "\(p.type)\(capture ? "x" : "")\(dest)"
    }

    func applying(_ uci: String) -> Board {
        guard let m = UCIMove(uci), let p = squares[m.from] else { return self }
        var b = self
        // en passant: pawn moves diagonally onto an empty square
        if p.type == "P" && m.from % 8 != m.to % 8 && b[m.to] == nil {
            b[(m.from / 8) * 8 + m.to % 8] = nil
        }
        // castling: move the rook too
        if p.type == "K" && abs(m.from % 8 - m.to % 8) == 2 {
            let rank = m.from / 8
            if m.to % 8 == 6 { b[rank * 8 + 5] = b[rank * 8 + 7]; b[rank * 8 + 7] = nil }
            else { b[rank * 8 + 3] = b[rank * 8]; b[rank * 8] = nil }
        }
        b[m.to] = m.promo.map { Piece(type: $0, color: p.color) } ?? p
        b[m.from] = nil
        return b
    }

    /// Labels for a principal variation, e.g. ["Nf3", "Nc6", "Bb5"].
    func labels(for pv: [String], limit: Int = 6) -> [String] {
        var b = self
        var out: [String] = []
        for mv in pv.prefix(limit) {
            out.append(b.moveLabel(mv))
            b = b.applying(mv)
        }
        return out
    }
}

/// A board plus the state needed to play moves on it.
struct GameState: Equatable {
    var board: Board
    var whiteToMove: Bool
    var castling: String
    var ep: Int?

    var side: PieceColor { whiteToMove ? .white : .black }
    var fen: String { board.fen(whiteToMove: whiteToMove, castling: castling, ep: ep) }

    /// Legal destination squares for the piece on `from`.
    func legalTargets(from: Int) -> [Int] {
        guard let p = board[from], p.color == side else { return [] }
        return pseudoTargets(from: from, piece: p).filter { to in
            let next = board.applying(uci(from, to, promo: needsPromotion(from: from, to: to) ? "q" : nil))
            guard let k = next.kingSquare(side) else { return true }
            return !next.isAttacked(k, by: side.opposite)
        }
    }

    func needsPromotion(from: Int, to: Int) -> Bool {
        board[from]?.type == "P" && (to / 8 == 7 || to / 8 == 0)
    }

    func uci(_ from: Int, _ to: Int, promo: Character?) -> String {
        Board.name(from) + Board.name(to) + (promo.map { String($0).lowercased() } ?? "")
    }

    /// Plays a move and returns the new state plus its label (e.g. "Nf3").
    func playing(_ uciMove: String) -> (state: GameState, label: String)? {
        guard let m = UCIMove(uciMove), let p = board[m.from] else { return nil }
        var label = board.moveLabel(uciMove)
        var next = self
        next.board = board.applying(uciMove)
        next.whiteToMove.toggle()
        // castling rights
        var rights = castling
        func drop(_ chars: String) { rights.removeAll { chars.contains($0) } }
        if p.type == "K" { drop(p.color == .white ? "KQ" : "kq") }
        for sq in [m.from, m.to] {
            switch sq {
            case 0: drop("Q")
            case 7: drop("K")
            case 56: drop("q")
            case 63: drop("k")
            default: break
            }
        }
        next.castling = rights
        // en passant square after a double pawn push
        next.ep = (p.type == "P" && abs(m.to - m.from) == 16) ? (m.from + m.to) / 2 : nil
        // check / mate suffix
        if let k = next.board.kingSquare(next.side), next.board.isAttacked(k, by: next.side.opposite) {
            let hasMove = (0..<64).contains { next.board[$0]?.color == next.side && !next.legalTargets(from: $0).isEmpty }
            label += hasMove ? "+" : "#"
        }
        return (next, label)
    }

    private func pseudoTargets(from: Int, piece p: Piece) -> [Int] {
        let f = from % 8, r = from / 8
        var out: [Int] = []
        func at(_ ff: Int, _ rr: Int) -> Int? {
            (0..<8).contains(ff) && (0..<8).contains(rr) ? rr * 8 + ff : nil
        }
        func addIfNotOwn(_ sq: Int?) {
            guard let sq else { return }
            if board[sq]?.color != p.color { out.append(sq) }
        }
        switch p.type {
        case "P":
            let dir = p.color == .white ? 1 : -1
            let startRank = p.color == .white ? 1 : 6
            if let one = at(f, r + dir), board[one] == nil {
                out.append(one)
                if r == startRank, let two = at(f, r + 2 * dir), board[two] == nil { out.append(two) }
            }
            for df in [-1, 1] {
                guard let cap = at(f + df, r + dir) else { continue }
                if let q = board[cap], q.color != p.color { out.append(cap) }
                else if cap == ep { out.append(cap) }
            }
        case "N":
            for (df, dr) in [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)] {
                addIfNotOwn(at(f + df, r + dr))
            }
        case "K":
            for df in -1...1 {
                for dr in -1...1 where df != 0 || dr != 0 { addIfNotOwn(at(f + df, r + dr)) }
            }
            // castling
            let home = p.color == .white ? 4 : 60
            let enemy = p.color.opposite
            if from == home && !board.isAttacked(home, by: enemy) {
                let (k, q): (Character, Character) = p.color == .white ? ("K", "Q") : ("k", "q")
                let rook = Piece(type: "R", color: p.color)
                if castling.contains(k), board[home + 3] == rook, board[home + 1] == nil, board[home + 2] == nil,
                   !board.isAttacked(home + 1, by: enemy) {
                    out.append(home + 2)
                }
                if castling.contains(q), board[home - 4] == rook, board[home - 1] == nil, board[home - 2] == nil,
                   board[home - 3] == nil, !board.isAttacked(home - 1, by: enemy) {
                    out.append(home - 2)
                }
            }
        default:
            var dirs: [(Int, Int)] = []
            if p.type == "R" || p.type == "Q" { dirs += [(1, 0), (-1, 0), (0, 1), (0, -1)] }
            if p.type == "B" || p.type == "Q" { dirs += [(1, 1), (1, -1), (-1, 1), (-1, -1)] }
            for (df, dr) in dirs {
                var ff = f + df, rr = r + dr
                while let sq = at(ff, rr) {
                    if let q = board[sq] {
                        if q.color != p.color { out.append(sq) }
                        break
                    }
                    out.append(sq)
                    ff += df
                    rr += dr
                }
            }
        }
        return out
    }
}
