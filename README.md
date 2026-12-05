# ChessEye

Pick a chess screenshot → ChessEye finds the board, reads the pieces and shows Stockfish's best moves with an arrow. Everything runs on-device.

- **Board reading:** on-device. Finds the checkerboard, then identifies each piece by **outline shape + inner details + brightness** against ~10,500 reference pieces (38 chess.com sets incl. 3D/pixel styles, 34 lichess sets, 6 board themes). One king per side / no back-rank pawns rules clean up guesses.
- **Learns custom styles:** fix a wrong piece with ✏️ and the app remembers that style (great for chess.com bot sets). Clear it from the ⋯ menu.
- **One-tap Shortcut:** Shortcuts action "Find Best Move" — chain after "Take Screenshot", trigger with Back Tap or the Action Button.
- **Remembers your side:** the king at the bottom on the first scan of a game is yours; later scans keep that orientation until a new starting position is scanned.
- **Tap your king:** after each scan, tap your king — sets your side, fixes orientation, and turns a misread piece into the king.
- **Play moves:** tap a piece, then a square — legal moves only (castling, en passant, promotion), move list, undo, ▶ Play the engine's move. Stockfish re-analyses after every move.
- **Controls:** home, reset to scan, flip, edit, copy FEN, open in Lichess, compare with screenshot, think time.
- **Engine:** Stockfish 17.1 (NNUE) compiled into the app, top 3 lines, eval bar.
- **Install:** grab `ChessEye.ipa` from Releases and sideload it (Sideloadly / AltStore / SideStore).

Every push to `main` builds a new unsigned IPA on GitHub Actions and publishes it as a release.

Credits: [Stockfish](https://github.com/official-stockfish/Stockfish) (GPLv3), piece art from [lichess](https://github.com/lichess-org/lila) (cburnett, GPLv2+). Only numeric shape fingerprints of chess.com piece sets are included, no artwork. This app is GPLv3.
