import SwiftUI

@main
struct CurbsideApp: App {
    @StateObject private var store = GarageStore.shared
    @StateObject private var gameCenter = GameCenter.shared
    @AppStorage("onboarded") private var onboarded = false

    var body: some Scene {
        WindowGroup {
            Group {
                if onboarded {
                    ScannerView()
                } else {
                    WelcomeView { onboarded = true }
                }
            }
            .environmentObject(store)
            .environmentObject(gameCenter)
            .preferredColorScheme(.dark)
            .tint(Theme.amber)
            .onAppear { gameCenter.authenticate() }
        }
    }
}

struct WelcomeView: View {
    var onStart: () -> Void

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image(systemName: "viewfinder")
                    .font(.system(size: 120, weight: .ultraLight))
                    .foregroundStyle(Theme.mint)
                    .overlay(Image(systemName: "car.side.fill").font(.system(size: 52)).foregroundStyle(Theme.accent))
                Wordmark(size: 40)
                VStack(spacing: 6) {
                    Text("Spot cars.")
                    Text("Build your garage.")
                    Text("Climb the leaderboard.")
                }
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.muted)
                Spacer()
                VStack(alignment: .leading, spacing: 14) {
                    HowToRow(symbol: "camera.viewfinder", text: "Frame the whole vehicle inside the corners.")
                    HowToRow(symbol: "hand.tap", text: "Hold the button for 3 seconds to identify it.")
                    HowToRow(symbol: "dollarsign.circle", text: "Each new model adds its value to your garage.")
                    HowToRow(symbol: "target", text: "Finish daily bounties and keep your streak alive.")
                }
                .padding(.horizontal, 32)
                Button(action: onStart) {
                    Text("Start spotting")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.accent, in: Capsule())
                        .foregroundStyle(.black)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
            }
        }
    }
}

struct HowToRow: View {
    var symbol: String
    var text: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.mint)
                .frame(width: 30)
            Text(text).foregroundStyle(.white)
        }
    }
}
