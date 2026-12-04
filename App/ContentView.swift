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
    @State private var scannedBoard: Board?
    @State private var scanFeatures: [Int: Recognizer.Features] = [:]
    @State private var learnedCount = LearnedPieces.count
    @State private var screenshot: UIImage?
    @State private var showScreenshot = false
    @State private var toast: String?
    @AppStorage("thinkTime") private var thinkTime: Double = 3
    @Environment(\.openURL) private var openURL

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
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.card, in: Capsule())
                    .overlay(Capsule().stroke(Theme.cardStroke))
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showScreenshot) {
            ZStack(alignment: .topTrailing) {
                Theme.bg.ignoresSafeArea()
                if let screenshot {
                    Image(uiImage: screenshot).resizable().scaledToFit().padding()
                }
                Button { showScreenshot = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.7))
                }
                .padding()
            }
            .presentationDragIndicator(.visible)
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            if board != nil {
                circleButton("chevron.left") { goHome() }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("ChessEye").font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Screenshot in, best move out").font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            if board != nil {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    circleIcon("photo.badge.plus", tint: Theme.accent)
                }
                moreMenu
            }
        }
        .padding(.top, 8)
    }

    private func circleIcon(_ icon: String, tint: Color = .white) -> some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .frame(width: 42, height: 42)
            .background(Theme.card, in: Circle())
            .foregroundStyle(tint)
    }

    private func circleButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { circleIcon(icon) }
    }

    private var moreMenu: some View {
        Menu {
            if screenshot != nil {
                Button { showScreenshot = true } label: { Label("Compare with Screenshot", systemImage: "photo") }
            }
            Button { copyFEN() } label: { Label("Copy FEN", systemImage: "doc.on.doc") }
            Button { openInLichess() } label: { Label("Open in Lichess", systemImage: "safari") }
            Divider()
            if screenshot != nil {
                Button { fixUpsideDown() } label: {
                    Label("Wrong Side at Bottom? Fix", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            Button { scanFeatures = [:]; replaceBoard(Board.startingPosition, bottom: true) } label: {
                Label("Starting Position", systemImage: "square.grid.3x3.fill")
            }
            Button(role: .destructive) { scanFeatures = [:]; board = Board(); editing = true; engine.stop() } label: {
                Label("Clear Board", systemImage: "trash")
            }
            Divider()
            if learnedCount > 0 {
                Button(role: .destructive) {
                    LearnedPieces.reset(); learnedCount = 0; showToast("Learned pieces cleared")
                } label: {
                    Label("Forget Learned Pieces (\(learnedCount))", systemImage: "brain")
                }
            }
            Picker(selection: $thinkTime) {
                Text("Fast · 1s").tag(1.0)
                Text("Normal · 3s").tag(3.0)
                Text("Deep · 8s").tag(8.0)
            } label: {
                Label("Think Time", systemImage: "timer")
            }
            .pickerStyle(.menu)
        } label: {
            circleIcon("ellipsis")
        }
        .onChange(of: thinkTime) { _, _ in runEngine() }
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
                Text("Pick a screenshot from chess.com, lichess or any chess app — every chess.com piece set is built in, and it learns custom styles when you fix a piece. Stockfish runs on your phone, no internet needed.")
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
                    screenshot = nil
                    scanFeatures = [:]
                    scannedBoard = Board.startingPosition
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
            iconButton("arrow.counterclockwise") {
                if let scannedBoard { board = scannedBoard; editing = false; runEngine() }
            }
            .disabled(scannedBoard == nil || board == scannedBoard)
            .opacity(scannedBoard == nil || board == scannedBoard ? 0.4 : 1)
            iconButton(editing ? "checkmark" : "pencil", highlighted: editing) {
                editing.toggle()
                if !editing { learnCorrections(); runEngine() } else { engine.stop() }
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
                runEngine(seconds: max(thinkTime * 4, 12))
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

    private func goHome() {
        engine.stop()
        scanFeatures = [:]
        withAnimation(.easeInOut(duration: 0.25)) {
            board = nil
            scannedBoard = nil
            screenshot = nil
            editing = false
            errorText = nil
        }
    }

    /// Replace the position but keep the scan around for Reset.
    private func replaceBoard(_ b: Board, bottom: Bool) {
        board = b
        whiteAtBottom = bottom
        editing = false
        if whiteToMove != bottom { whiteToMove = bottom } else { runEngine() }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }

    /// After the user fixes a scanned board, remember what every piece on it looks like.
    private func learnCorrections() {
        guard let board, let scannedBoard, board != scannedBoard, !scanFeatures.isEmpty else { return }
        let fixed = scanFeatures.keys.filter { board[$0] != scannedBoard[$0] }.count
        let items = scanFeatures.compactMap { sq, f in board[sq].map { ($0.type, f) } }
        guard fixed > 0, !items.isEmpty else { return }
        LearnedPieces.add(items)
        learnedCount = LearnedPieces.count
        scanFeatures = [:]
        showToast("Learned this piece style — next scan will be sharper")
    }

    /// The scan guessed the wrong player at the bottom: rotate the position 180°
    /// while the pieces stay where they are on screen.
    private func fixUpsideDown() {
        guard let b = board else { return }
        board = b.rotated
        scannedBoard = scannedBoard?.rotated
        scanFeatures = Dictionary(uniqueKeysWithValues: scanFeatures.map { (63 - $0.key, $0.value) })
        whiteAtBottom.toggle()
        let bottomIsWhite = whiteAtBottom
        if whiteToMove != bottomIsWhite { whiteToMove = bottomIsWhite } else { runEngine() }
        showToast("Flipped — you're now playing \(bottomIsWhite ? "White" : "Black")")
    }

    private func copyFEN() {
        guard let board else { return }
        UIPasteboard.general.string = board.fen(whiteToMove: whiteToMove)
        showToast("FEN copied")
    }

    private func openInLichess() {
        guard let board else { return }
        let fen = board.fen(whiteToMove: whiteToMove).replacingOccurrences(of: " ", with: "_")
        if let url = URL(string: "https://lichess.org/analysis/standard/\(fen)") { openURL(url) }
    }

    private func setBoard(_ b: Board, whiteAtBottom bottom: Bool) {
        board = b
        whiteAtBottom = bottom
        whiteToMove = bottom
        editing = false
        errorText = nil
        runEngine()
    }

    private func runEngine(seconds: Double? = nil) {
        guard let board, !editing else { return }
        guard board.problem(whiteToMove: whiteToMove) == nil else {
            engine.stop()
            return
        }
        engine.analyze(fen: board.fen(whiteToMove: whiteToMove), whiteToMove: whiteToMove, seconds: seconds ?? thinkTime)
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
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            screenshot = img
            scannedBoard = r.board
            scanFeatures = r.features
            setBoard(r.board, whiteAtBottom: r.whiteAtBottom)
            if r.board.problem(whiteToMove: whiteToMove) != nil { editing = true }
        case .failure(let e):
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorText = e.localizedDescription
            if board != nil { goHome(); errorText = e.localizedDescription }
        }
    }
}
