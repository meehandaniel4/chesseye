import GameKit
import SwiftUI

/// Game Center leaderboards. Works when the app is signed with Game Center enabled and the
/// leaderboards below exist in App Store Connect; otherwise the app falls back to local records.
@MainActor
final class GameCenter: ObservableObject {
    static let shared = GameCenter()
    static let valueBoard = "curbside.garage_value"
    static let countBoard = "curbside.car_count"

    @Published var isAuthenticated = false
    @Published var playerName = ""
    @Published var statusText = "Connecting to Game Center…"

    func authenticate() {
        GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
            Task { @MainActor in
                guard let self else { return }
                if let vc {
                    UIApplication.shared.topController?.present(vc, animated: true)
                    return
                }
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                self.playerName = GKLocalPlayer.local.displayName
                self.statusText = self.isAuthenticated ? "Signed in as \(self.playerName)"
                    : (error?.localizedDescription ?? "Sign in to Game Center in Settings to join the leaderboard.")
                if self.isAuthenticated {
                    let store = GarageStore.shared
                    self.submit(garageValue: store.garageValue, carCount: store.cars.count)
                }
            }
        }
    }

    func submit(garageValue: Int, carCount: Int) {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        GKLeaderboard.submitScore(garageValue, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: [Self.valueBoard]) { _ in }
        GKLeaderboard.submitScore(carCount, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: [Self.countBoard]) { _ in }
    }

    func showLeaderboard() {
        guard isAuthenticated else { return }
        let vc = GKGameCenterViewController(leaderboardID: Self.valueBoard, playerScope: .global, timeScope: .allTime)
        vc.gameCenterDelegate = GameCenterDismisser.shared
        UIApplication.shared.topController?.present(vc, animated: true)
    }
}

final class GameCenterDismisser: NSObject, GKGameCenterControllerDelegate {
    static let shared = GameCenterDismisser()
    func gameCenterViewControllerDidFinish(_ vc: GKGameCenterViewController) {
        vc.dismiss(animated: true)
    }
}

extension UIApplication {
    var topController: UIViewController? {
        let scene = connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
