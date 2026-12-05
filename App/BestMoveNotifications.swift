import Foundation
import UserNotifications

/// Delivers best-move alerts even when ChessEye is still in the foreground.
final class BestMoveNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BestMoveNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }
}

enum BestMoveNotifications {
    static func configure() {
        UNUserNotificationCenter.current().delegate = BestMoveNotificationDelegate.shared
    }

    static func sendBestMove(_ move: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }

            let content = UNMutableNotificationContent()
            content.title = "ChessEye"
            content.body = "Best move: \(move)"
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "chesseye-best-move-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
