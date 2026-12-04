import SwiftUI

enum Theme {
    static let bg = Color(red: 0.043, green: 0.055, blue: 0.078)
    static let card = Color(red: 0.086, green: 0.106, blue: 0.145)
    static let cardStroke = Color.white.opacity(0.06)
    static let accent = Color(red: 0.24, green: 0.86, blue: 0.59)
    static let light = Color(red: 0.91, green: 0.93, blue: 0.88)
    static let dark = Color(red: 0.42, green: 0.58, blue: 0.47)
    static let muted = Color.white.opacity(0.55)
}

struct BoardView: View {
    let board: Board
    let whiteAtBottom: Bool
    var arrow: UCIMove?
    var selected: Int? = nil
    var targets: Set<Int> = []
    var lastMove: UCIMove? = nil
    var onTap: ((Int) -> Void)?

    /// Board index shown at display row/col (row 0 = top).
    private func index(row: Int, col: Int) -> Int {
        whiteAtBottom ? (7 - row) * 8 + col : row * 8 + (7 - col)
    }

    private func center(of sq: Int, cell: CGFloat) -> CGPoint {
        let file = sq % 8, rank = sq / 8
        let col = whiteAtBottom ? file : 7 - file
        let row = whiteAtBottom ? 7 - rank : rank
        return CGPoint(x: (CGFloat(col) + 0.5) * cell, y: (CGFloat(row) + 0.5) * cell)
    }

    var body: some View {
        GeometryReader { geo in
            let cell = geo.size.width / 8
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<8, id: \.self) { col in
                                square(row: row, col: col, cell: cell)
                            }
                        }
                    }
                }
                if let m = arrow {
                    ArrowShape(from: center(of: m.from, cell: cell), to: center(of: m.to, cell: cell), width: cell * 0.18)
                        .fill(Theme.accent.opacity(0.85))
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .allowsHitTesting(false)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func square(row: Int, col: Int, cell: CGFloat) -> some View {
        let sq = index(row: row, col: col)
        let isLight = (row + col) % 2 == 0
        let highlighted = arrow.map { $0.from == sq || $0.to == sq } ?? false
        let wasMoved = lastMove.map { $0.from == sq || $0.to == sq } ?? false
        ZStack {
            Rectangle().fill(isLight ? Theme.light : Theme.dark)
            if wasMoved {
                Rectangle().fill(Color(red: 0.98, green: 0.84, blue: 0.3).opacity(0.45))
            }
            if highlighted {
                Rectangle().fill(Theme.accent.opacity(0.28))
            }
            if selected == sq {
                Rectangle().fill(Theme.accent.opacity(0.5))
            }
            if let p = board[sq] {
                Image(p.imageName)
                    .resizable()
                    .interpolation(.high)
                    .padding(cell * 0.04)
            }
            if targets.contains(sq) {
                if board[sq] == nil {
                    Circle().fill(Color.black.opacity(0.22)).frame(width: cell * 0.3, height: cell * 0.3)
                } else {
                    Circle().stroke(Color.black.opacity(0.25), lineWidth: cell * 0.08).padding(cell * 0.04)
                }
            }
            // coordinates
            if col == 0 {
                Text("\(sq / 8 + 1)")
                    .font(.system(size: cell * 0.2, weight: .semibold))
                    .foregroundStyle(isLight ? Theme.dark : Theme.light)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(2)
            }
            if row == 7 {
                Text(String(Array("abcdefgh")[sq % 8]))
                    .font(.system(size: cell * 0.2, weight: .semibold))
                    .foregroundStyle(isLight ? Theme.dark : Theme.light)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(2)
            }
        }
        .frame(width: cell, height: cell)
        .contentShape(Rectangle())
        .onTapGesture { onTap?(sq) }
    }
}

struct ArrowShape: Shape {
    var from: CGPoint
    var to: CGPoint
    var width: CGFloat

    func path(in rect: CGRect) -> Path {
        let dx = to.x - from.x, dy = to.y - from.y
        let len = max(sqrt(dx * dx + dy * dy), 1)
        let ux = dx / len, uy = dy / len
        let px = -uy, py = ux
        let head = width * 2.4
        let headW = width * 1.4
        let shaftEnd = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
        let start = CGPoint(x: from.x + ux * width, y: from.y + uy * width)
        var p = Path()
        p.move(to: CGPoint(x: start.x + px * width / 2, y: start.y + py * width / 2))
        p.addLine(to: CGPoint(x: shaftEnd.x + px * width / 2, y: shaftEnd.y + py * width / 2))
        p.addLine(to: CGPoint(x: shaftEnd.x + px * headW, y: shaftEnd.y + py * headW))
        p.addLine(to: to)
        p.addLine(to: CGPoint(x: shaftEnd.x - px * headW, y: shaftEnd.y - py * headW))
        p.addLine(to: CGPoint(x: shaftEnd.x - px * width / 2, y: shaftEnd.y - py * width / 2))
        p.addLine(to: CGPoint(x: start.x - px * width / 2, y: start.y - py * width / 2))
        p.closeSubpath()
        return p
    }
}

struct EvalBar: View {
    var whiteShare: Double
    var whiteAtBottom: Bool

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: whiteAtBottom ? .bottom : .top) {
                Rectangle().fill(Color(white: 0.18))
                Rectangle().fill(Color(white: 0.95))
                    .frame(height: h * whiteShare)
            }
        }
        .frame(width: 10)
        .clipShape(Capsule())
        .animation(.easeInOut(duration: 0.4), value: whiteShare)
    }
}
