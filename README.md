# ChessEye

Pick a chess screenshot → ChessEye finds the board, reads the pieces and shows Stockfish's best moves with an arrow. Everything runs on-device.

- **Board reading:** on-device checkerboard detection + piece silhouette matching (templates from 21 lichess piece sets). Wrong piece? Tap ✏️ and fix it.
- **Engine:** Stockfish 17.1 (NNUE) compiled into the app, top 3 lines, eval bar.
- **Install:** grab `ChessEye.ipa` from Releases and sideload it (Sideloadly / AltStore / SideStore).

Every push to `main` builds a new unsigned IPA on GitHub Actions and publishes it as a release.

Credits: [Stockfish](https://github.com/official-stockfish/Stockfish) (GPLv3), piece art from [lichess](https://github.com/lichess-org/lila) (cburnett, GPLv2+). This app is GPLv3.
