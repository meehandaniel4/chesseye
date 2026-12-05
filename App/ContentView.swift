import SwiftUI
import PhotosUI

@main
struct ChessEyeApp: App {
    init() {
        BestMoveNotifications.configure()
        Task { @MainActor in StockfishEngine.shared.startIfNeeded() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}

/// One played move, with the state from before it so it can be undone.
struct PlayedMove {
    var board: Board
    var whiteToMove: Bool
    var castling: String?
    var ep: Int?
    var lastMove: UCIMove?
    var label: String
}

struct PromotionRequest: Identifiable {
    var id: Int { from * 64 + to }
    var from: Int
    var to: Int
}

struct ContentView: View {
    @StateObject private var engine = StockfishEngine.shared
    @StateObject private var incoming = IncomingImage.shared
    @State private var showShortcutHelp = false
    @State private var notifyAfterAnalysis = false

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
    // playing moves on the board
    @State private var castling: String?        // nil = work it out from the board
    @State private var ep: Int?
    @State private var selected: Int?
    @State private var history: [PlayedMove] = []
    @State private var lastMove: UCIMove?
    @State private var promotion: PromotionRequest?
    @State private var pickingKing = false
    /// Your side for the current game: "w", "b" or "" (unknown). Kept until a fresh
    /// starting position is scanned, so every scan mid-game is oriented the same way.
    @AppStorage("mySide") private var mySide: String = ""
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
        .onReceive(incoming.$image) { img in
            guard let img else { return }
            incoming.image = nil
            notifyAfterAnalysis = true
            showScreenshot = false
            showShortcutHelp = false
            Task { await scan(img) }
        }
        .sheet(isPresented: $showShortcutHelp) { shortcutHelp }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .onChange(of: engine.isThinking) { wasThinking, isThinking in
            guard wasThinking && !isThinking, notifyAfterAnalysis else { return }
            notifyAfterAnalysis = false
            guard let board, let move = engine.bestLine?.pv.first else { return }
            BestMoveNotifications.sendBestMove(board.moveLabel(move))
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
            Button { scanFeatures = [:]; mySide = "w"; replaceBoard(Board.startingPosition, bottom: true) } label: {
                Label("Starting Position", systemImage: "square.grid.3x3.fill")
            }
            Button(role: .destructive) { scanFeatures = [:]; clearMoves(); board = Board(); editing = true; engine.stop() } label: {
                Label("Clear Board", systemImage: "trash")
            }
            Divider()
            Button { showShortcutHelp = true } label: {
                Label("One-Tap Screenshot Shortcut", systemImage: "bolt.fill")
            }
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

            Button { showShortcutHelp = true } label: {
                Label("Set up one-tap screenshot (Shortcuts)", systemImage: "bolt.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }

            if let errorText { errorBanner(errorText) }
        }
    }

    private var shortcutHelp: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Screenshot your chess app and jump straight to the best move with one press.")
                        .foregroundStyle(Theme.muted)
                    helpStep(1, "Open the **Shortcuts** app and tap **+** to make a new shortcut.")
                    helpStep(2, "Add the **Take Screenshot** action.")
                    helpStep(3, "Add **Find Best Move** (search \"ChessEye\"). It uses the screenshot automatically.")
                    helpStep(4, "Name it, then trigger it from **Settings → Accessibility → Touch → Back Tap**, the **Action Button**, or Control Center.")
                    Button {
                        if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(Color.black)
                    }
                    .padding(.top, 6)
                }
                .padding(20)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("One-Tap Shortcut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showShortcutHelp = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func helpStep(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.weight(.bold))
                .frame(width: 28, height: 28)
                .background(Theme.accent.opacity(0.2), in: Circle())
                .foregroundStyle(Theme.accent)
            Text(text).font(.subheadline)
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

        let state = gameState(board)
        let targets = selected.map { Set(state.legalTargets(from: $0)) } ?? []

        HStack(spacing: 10) {
            EvalBar(whiteShare: best?.whiteShare ?? 0.5, whiteAtBottom: whiteAtBottom)
            BoardView(board: board, whiteAtBottom: whiteAtBottom,
                      arrow: editing || selected != nil ? nil : best?.pv.first.flatMap(UCIMove.init),
                      selected: editing || pickingKing ? nil : selected,
                      targets: editing ? [] : targets,
                      lastMove: editing ? nil : lastMove,
                      onTap: { sq in
                          if editing { paint(sq) }
                          else if pickingKing { chooseKing(sq) }
                          else { tap(sq, state: state, targets: targets) }
                      })
        }
        .confirmationDialog("Promote to", isPresented: Binding(get: { promotion != nil }, set: { if !$0 { promotion = nil } }),
                            titleVisibility: .visible) {
            ForEach(["Queen", "Rook", "Bishop", "Knight"], id: \.self) { name in
                Button(name) {
                    if let p = promotion {
                        let letter: Character = name == "Knight" ? "n" : Character(name.prefix(1).lowercased())
                        play(state.uci(p.from, p.to, promo: letter))
                    }
                    promotion = nil
                }
            }
        }

        controls

        if pickingKing {
            kingPrompt
        } else if !editing {
            moveStrip
        }

        if editing {
            palette
        } else if pickingKing {
            EmptyView()
        } else if let problem {
            errorBanner(problem)
        } else {
            movesCard(board)
        }
    }

    private var kingPrompt: some View {
        HStack(spacing: 12) {
            Image(systemName: "crown.fill")
                .font(.system(size: 20))
                .foregroundStyle(Color.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("Tap your king").font(.subheadline.weight(.bold))
                Text("So I know which side you're playing")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("Skip") { pickingKing = false }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
        }
        .padding(14)
        .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.yellow.opacity(0.35)))
    }

    /// The user tapped their king: set their side, fix the orientation, and if the
    /// piece wasn't read as a king, make it one.
    private func chooseKing(_ sq: Int) {
        guard var b = board, let p = b[sq] else {
            showToast("Tap a piece — your king")
            return
        }
        let mine = p.color
        let row = whiteAtBottom ? 7 - sq / 8 : sq / 8
        let tappedInBottomHalf = row >= 4

        // Piece wasn't read as a king → make it the king, swap the old "king" to its type.
        if p.type != "K" {
            let oldKing = b.kingSquare(mine)
            b[sq] = Piece(type: "K", color: mine)
            if let k = oldKing { b[k] = Piece(type: p.type, color: mine) }
            board = b
            learnCorrections()
        }
        clearMoves()
        if tappedInBottomHalf {
            // Your king is at the bottom of the screenshot, so your colour must be at the bottom.
            if whiteAtBottom != (mine == .white) { rotatePosition() }
        } else {
            whiteAtBottom = mine == .white
        }
        pickingKing = false
        mySide = mine == .white ? "w" : "b"
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast("You're playing \(mine == .white ? "White" : "Black") — remembered for this game")
        if whiteToMove != (mine == .white) { whiteToMove = mine == .white } else { runEngine() }
    }

    /// Turn the position 180° while pieces stay where they are on screen.
    private func rotatePosition() {
        board = board?.rotated
        scannedBoard = scannedBoard?.rotated
        scanFeatures = Dictionary(uniqueKeysWithValues: scanFeatures.map { (63 - $0.key, $0.value) })
        whiteAtBottom.toggle()
    }

    private var moveStrip: some View {
        HStack(spacing: 10) {
            iconButton("arrow.uturn.backward") { undo() }
                .disabled(history.isEmpty)
                .opacity(history.isEmpty ? 0.4 : 1)
            if history.isEmpty {
                Text(mySide.isEmpty ? "Tap a piece to play your move or theirs"
                     : "Playing \(mySide == "w" ? "White" : "Black") · 👑 to change")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(moveTokens.enumerated()), id: \.offset) { i, token in
                                Text(token)
                                    .font(.system(.footnote, design: .rounded).weight(token.hasSuffix(".") ? .regular : .semibold))
                                    .foregroundStyle(token.hasSuffix(".") ? Theme.muted : Color.white)
                                    .id(i)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .onChange(of: history.count) { _, _ in
                        withAnimation { proxy.scrollTo(moveTokens.count - 1, anchor: .trailing) }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// "1." "e4" "e5" "2." "Nf3" … (starts with "1..." when Black moved first)
    private var moveTokens: [String] {
        var out: [String] = []
        var number = 1
        for (i, m) in history.enumerated() {
            if m.whiteToMove {
                out.append("\(number).")
            } else if i == 0 {
                out.append("\(number)...")
            }
            out.append(m.label)
            if !m.whiteToMove { number += 1 }
        }
        return out
    }

    private func gameState(_ b: Board) -> GameState {
        GameState(board: b, whiteToMove: whiteToMove, castling: castling ?? b.inferredCastling, ep: ep)
    }

    private func tap(_ sq: Int, state: GameState, targets: Set<Int>) {
        if let from = selected, targets.contains(sq) {
            selected = nil
            if state.needsPromotion(from: from, to: sq) {
                promotion = PromotionRequest(from: from, to: sq)
            } else {
                play(state.uci(from, sq, promo: nil))
            }
        } else if selected != sq, state.board[sq]?.color == state.side {
            selected = sq
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            selected = nil
        }
    }

    /// Plays a UCI move on the board (yours, theirs, or the engine's).
    private func play(_ uci: String) {
        guard let b = board, let result = gameState(b).playing(uci) else { return }
        history.append(PlayedMove(board: b, whiteToMove: whiteToMove, castling: castling, ep: ep,
                                  lastMove: lastMove, label: result.label))
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.15)) {
            board = result.state.board
            lastMove = UCIMove(uci)
        }
        castling = result.state.castling
        ep = result.state.ep
        selected = nil
        whiteToMove = result.state.whiteToMove   // onChange re-runs Stockfish
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        board = last.board
        castling = last.castling
        ep = last.ep
        lastMove = last.lastMove
        selected = nil
        whiteToMove = last.whiteToMove   // onChange re-runs Stockfish
    }

    private func clearMoves() {
        history = []
        lastMove = nil
        castling = nil
        ep = nil
        selected = nil
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("To move", selection: $whiteToMove) {
                Text("White ▸").tag(true)
                Text("Black ▸").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: whiteToMove) { _, _ in runEngine() }

            iconButton("arrow.up.arrow.down") {
                whiteAtBottom.toggle()
            }
            iconButton("arrow.counterclockwise") {
                if let scannedBoard { clearMoves(); board = scannedBoard; editing = false; runEngine() }
            }
            .disabled(scannedBoard == nil || (board == scannedBoard && history.isEmpty))
            .opacity(scannedBoard == nil || (board == scannedBoard && history.isEmpty) ? 0.4 : 1)
            iconButton("crown", highlighted: pickingKing) {
                editing = false
                selected = nil
                pickingKing.toggle()
            }
            iconButton(editing ? "checkmark" : "pencil", highlighted: editing) {
                pickingKing = false
                editing.toggle()
                clearMoves()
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
                if let move = engine.bestLine?.pv.first {
                    Button { play(move) } label: {
                        Label("Play", systemImage: "play.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Theme.accent, in: Capsule())
                            .foregroundStyle(Color.black)
                    }
                }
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
        clearMoves()
        pickingKing = false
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
        clearMoves()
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
        guard board != nil else { return }
        clearMoves()
        rotatePosition()
        let bottomIsWhite = whiteAtBottom
        mySide = bottomIsWhite ? "w" : "b"
        if whiteToMove != bottomIsWhite { whiteToMove = bottomIsWhite } else { runEngine() }
        showToast("Flipped — you're now playing \(bottomIsWhite ? "White" : "Black")")
    }

    private func copyFEN() {
        guard let board else { return }
        UIPasteboard.general.string = gameState(board).fen
        showToast("FEN copied")
    }

    private func openInLichess() {
        guard let board else { return }
        let fen = gameState(board).fen.replacingOccurrences(of: " ", with: "_")
        if let url = URL(string: "https://lichess.org/analysis/standard/\(fen)") { openURL(url) }
    }

    private func setBoard(_ b: Board, whiteAtBottom bottom: Bool) {
        clearMoves()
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
        engine.analyze(fen: gameState(board).fen, whiteToMove: whiteToMove, seconds: seconds ?? thinkTime)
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
        case .success(var r):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if r.board.looksLikeNewGame || mySide.isEmpty {
                // First position of a game: the king at the bottom is yours.
                mySide = r.whiteAtBottom ? "w" : "b"
            } else if r.whiteAtBottom != (mySide == "w") {
                // Mid-game: keep your side at the bottom, as on the first scan.
                r.board = r.board.rotated
                r.features = Dictionary(uniqueKeysWithValues: r.features.map { (63 - $0.key, $0.value) })
                r.whiteAtBottom.toggle()
            }
            screenshot = img
            scannedBoard = r.board
            scanFeatures = r.features
            setBoard(r.board, whiteAtBottom: r.whiteAtBottom)
            if whiteToMove != (mySide == "w") { whiteToMove = mySide == "w" }
            pickingKing = false
        case .failure(let e):
            notifyAfterAnalysis = false
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorText = e.localizedDescription
            if board != nil { goHome(); errorText = e.localizedDescription }
        }
    }
}
