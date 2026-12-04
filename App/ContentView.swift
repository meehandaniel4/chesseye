import SwiftUI
import PhotosUI

@main
struct ChessEyeApp: App {
    init() {
        Task { @MainActor in StockfishEngine.shared.startIfNeeded() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @StateObject private var engine = StockfishEngine.shared

    @State private var board: Board?
    @State private var whiteAtBottom = true
    @State private var whiteToMove = true
    @State private var pickerItem: PhotosPickerItem?
    @State private var isScanning = false
    @State private var errorText: String?
    @State private var editing = false
    @State private var brush: Piece? = Piece(type: "Q", color: .white)

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if let board {
                        analysis(board)
                    } else {
                        emptyState
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            if isScanning {
                Color.black.opacity(0.45).ignoresSafeArea()
                VStack(spacing: 12) {
                    ProgressView().controlSize(.large).tint(Theme.accent)
                    Text("Reading the board…").foregroundStyle(.white)
                }
                .padding(28)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("ChessEye").font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Screenshot in, best move out").font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            if board != nil {
                PhotosPicker(selection: $pickerItem, matching: .screenshots) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Theme.card, in: Circle())
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(.top, 8)
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Theme.accent.opacity(0.12))
                    .frame(width: 120, height: 120)
                Image("wN").resizable().frame(width: 84, height: 84)
            }
            .padding(.top, 40)

            VStack(spacing: 8) {
                Text("Find the best move").font(.title2.bold())
                Text("Pick a screenshot from chess.com, lichess or any chess app. Stockfish runs right on your phone — no internet needed.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
            }

            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Choose Screenshot", systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.black)
            }

            HStack(spacing: 12) {
                secondaryButton("Paste", icon: "doc.on.clipboard") { pasteImage() }
                secondaryButton("Set Up Board", icon: "square.grid.3x3") {
                    setBoard(Board.startingPosition, whiteAtBottom: true)
                }
            }

            if let errorText { errorBanner(errorText) }
        }
    }

    private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.cardStroke))
                .foregroundStyle(.white)
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Analysis screen

    @ViewBuilder
    private func analysis(_ board: Board) -> some View {
        let problem = board.problem(whiteToMove: whiteToMove)
        let best = problem == nil ? engine.bestLine : nil

        HStack(spacing: 10) {
            EvalBar(whiteShare: best?.whiteShare ?? 0.5, whiteAtBottom: whiteAtBottom)
            BoardView(board: board, whiteAtBottom: whiteAtBottom,
                      arrow: editing ? nil : best?.pv.first.flatMap(UCIMove.init),
                      onTap: editing ? { sq in paint(sq) } : nil)
        }

        controls

        if editing {
            palette
        } else if let problem {
            errorBanner(problem)
        } else {
            movesCard(board)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("To move", selection: $whiteToMove) {
                Text("White to move").tag(true)
                Text("Black to move").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: whiteToMove) { _, _ in runEngine() }

            iconButton("arrow.up.arrow.down") {
                whiteAtBottom.toggle()
            }
            iconButton(editing ? "checkmark" : "pencil", highlighted: editing) {
                editing.toggle()
                if !editing { runEngine() } else { engine.stop() }
            }
        }
    }

    private func iconButton(_ icon: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 40, height: 32)
                .background(highlighted ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .foregroundStyle(highlighted ? Color.black : Color.white)
        }
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tap a piece, then tap squares to place it").font(.footnote).foregroundStyle(Theme.muted)
            ForEach([PieceColor.white, .black], id: \.self) { color in
                HStack(spacing: 6) {
                    ForEach(Piece.allTypes, id: \.self) { t in
                        let p = Piece(type: t, color: color)
                        paletteCell(selected: brush == p) { Image(p.imageName).resizable().padding(4) }
                            .onTapGesture { brush = p }
                    }
                    if color == .white {
                        paletteCell(selected: brush == nil) {
                            Image(systemName: "eraser.fill").font(.system(size: 18)).foregroundStyle(.white)
                        }
                        .onTapGesture { brush = nil }
                    } else {
                        paletteCell(selected: false) {
                            Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(.red.opacity(0.85))
                        }
                        .onTapGesture { board = Board() }
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func paletteCell<C: View>(selected: Bool, @ViewBuilder content: () -> C) -> some View {
        content()
            .frame(width: 42, height: 42)
            .background(selected ? Theme.accent.opacity(0.3) : Color.white.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(selected ? Theme.accent : .clear, lineWidth: 2))
    }

    private func movesCard(_ board: Board) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Best moves").font(.headline)
                Spacer()
                if engine.isThinking {
                    ProgressView().controlSize(.small).tint(Theme.accent)
                }
                Text("depth \(engine.depth)").font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
            }
            if engine.lines.isEmpty {
                Text("Thinking…").foregroundStyle(Theme.muted).font(.subheadline)
            }
            ForEach(engine.lines) { line in
                let labels = board.labels(for: line.pv)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(labels.first ?? "—")
                        .font(.system(size: line.multipv == 1 ? 26 : 19, weight: .bold, design: .rounded))
                        .foregroundStyle(line.multipv == 1 ? Theme.accent : .white)
                        .frame(minWidth: 70, alignment: .leading)
                    Text(labels.dropFirst().joined(separator: "  "))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(line.evalText)
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background((line.whiteShare >= 0.5 ? Color.white : Color.black).opacity(0.85),
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .foregroundStyle(line.whiteShare >= 0.5 ? Color.black : Color.white)
                }
                if line.multipv == 1 && engine.lines.count > 1 { Divider().overlay(Theme.cardStroke) }
            }
            Button {
                runEngine(seconds: 10)
            } label: {
                Label("Think longer", systemImage: "brain.head.profile")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.cardStroke))
    }

    // MARK: Actions

    private func paint(_ sq: Int) {
        guard var b = board else { return }
        b[sq] = (b[sq] == brush) ? nil : brush
        board = b
    }

    private func setBoard(_ b: Board, whiteAtBottom bottom: Bool) {
        board = b
        whiteAtBottom = bottom
        whiteToMove = bottom
        editing = false
        errorText = nil
        runEngine()
    }

    private func runEngine(seconds: Double = 3) {
        guard let board, !editing else { return }
        guard board.problem(whiteToMove: whiteToMove) == nil else {
            engine.stop()
            return
        }
        engine.analyze(fen: board.fen(whiteToMove: whiteToMove), whiteToMove: whiteToMove, seconds: seconds)
    }

    private func pasteImage() {
        guard let img = UIPasteboard.general.image else {
            errorText = "No image on the clipboard."
            return
        }
        Task { await scan(img) }
    }

    private func load(_ item: PhotosPickerItem) async {
        defer { pickerItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let img = UIImage(data: data) else {
            errorText = "Couldn't open that image."
            return
        }
        await scan(img)
    }

    private func scan(_ img: UIImage) async {
        isScanning = true
        let result = await Task.detached(priority: .userInitiated) {
            Result { try Recognizer.scan(img) }
        }.value
        isScanning = false
        switch result {
        case .success(let r):
            setBoard(r.board, whiteAtBottom: r.whiteAtBottom)
            if r.board.problem(whiteToMove: whiteToMove) != nil { editing = true }
        case .failure(let e):
            errorText = e.localizedDescription
            if board != nil { board = nil }
        }
    }
}
