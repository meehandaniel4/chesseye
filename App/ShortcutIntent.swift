import AppIntents
import UIKit

/// Hands images from Shortcuts to the UI.
@MainActor
final class IncomingImage: ObservableObject {
    static let shared = IncomingImage()
    @Published var image: UIImage?
}

/// Shortcuts action: "Find Best Move" — pair it with "Take Screenshot".
struct FindBestMoveIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Best Move"
    static var description = IntentDescription(
        "Opens ChessEye with an image (e.g. from Take Screenshot), reads the board and shows Stockfish's best moves.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Screenshot", supportedTypeIdentifiers: ["public.image"])
    var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Find best move in \(\.$screenshot)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let image = UIImage(data: screenshot.data) else {
            throw $screenshot.needsValueError("That file isn't an image.")
        }
        IncomingImage.shared.image = image
        return .result()
    }
}

struct ChessEyeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindBestMoveIntent(),
            phrases: ["Find the best move with \(.applicationName)"],
            shortTitle: "Find Best Move",
            systemImageName: "viewfinder")
    }
}
