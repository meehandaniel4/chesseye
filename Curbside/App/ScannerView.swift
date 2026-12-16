import SwiftUI
import UIKit

struct ScannerView: View {
    enum Phase: Equatable {
        case idle
        case holding(Double)
        case identifying
    }

    enum Sheet: String, Identifiable {
        case garage, leaderboard, bounties, settings, help
        var id: String { rawValue }
    }

    static let holdSeconds = 3.0

    @EnvironmentObject private var store: GarageStore
    @StateObject private var camera = Camera()
    @State private var phase: Phase = .idle
    @State private var holdTask: Task<Void, Never>?
    @State private var identifyTask: Task<Identification, Error>?
    @State private var capturedImage: UIImage?
    @State private var outcome: ScanOutcome?
    @State private var sheet: Sheet?
    @State private var toast: String?
    @State private var showStreak = false
    @State private var fingerDown = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: camera.session)
                .ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.8)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            cameraMessage

            VStack(spacing: 0) {
                header
                Spacer()
                ScanFrame(active: phase != .idle)
                    .padding(.horizontal, 28)
                    .frame(maxHeight: 300)
                Spacer()
                readout
                    .padding(.bottom, 18)
                controls
                    .padding(.bottom, 8)
            }

            if let toast {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 70)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear { camera.start() }
        .onChange(of: scenePhase) { _, p in
            if p == .active { camera.start() } else if p == .background { camera.stop() }
        }
        .sheet(item: $outcome) { o in
            ResultView(outcome: o) { outcome = nil }
                .presentationDetents([.large])
                .environmentObject(store)
        }
        .sheet(item: $sheet) { s in
            Group {
            switch s {
            case .garage: GarageView()
            case .leaderboard: LeaderboardView()
            case .bounties: BountiesView().presentationDetents([.medium, .large])
            case .settings: SettingsView()
            case .help: HelpView().presentationDetents([.medium, .large])
            }
            }
            .environmentObject(store)
            .environmentObject(GameCenter.shared)
        }
    }

    // MARK: header

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Wordmark()
                Spacer()
                GlassCircleButton(systemName: "questionmark") { sheet = .help }
                GlassCircleButton(systemName: "gearshape") { sheet = .settings }
            }
            HStack(spacing: 10) {
                Button { withAnimation { showStreak.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(store.scannedToday ? Theme.amber : Theme.muted)
                        Text(store.streakDays == 1 ? "1 day" : "\(store.streakDays) days")
                            .font(.subheadline.weight(.bold))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                Button { sheet = .bounties } label: {
                    let done = store.todaysBounties().filter(store.isBountyDone).count
                    HStack(spacing: 6) {
                        Image(systemName: "target").foregroundStyle(Theme.mint)
                        Text("Daily Bounties").font(.subheadline.weight(.bold))
                        Text("\(done)/3").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                Spacer()
            }
            .foregroundStyle(.white)
            if showStreak {
                StreakInfo(days: store.streakDays, scannedToday: store.scannedToday)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    // MARK: readout

    private var readout: some View {
        VStack(spacing: 10) {
            switch phase {
            case .idle:
                Text("Frame the whole vehicle")
                    .font(.headline)
            case .holding(let p):
                VStack(spacing: 8) {
                    HStack {
                        Text(p >= 1 ? "You can let go now" : "Scanning vehicle…")
                        Spacer()
                        Text("\(Int(p * 100))%").monospacedDigit().bold()
                    }
                    .font(.subheadline)
                    ProgressView(value: p).tint(Theme.amber)
                }
                .padding(.horizontal, 40)
            case .identifying:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Identifying…").font(.headline)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(height: 50)
    }

    // MARK: controls

    private var controls: some View {
        HStack(alignment: .center) {
            SideButton(symbol: "trophy.fill", label: "Leaderboard") { sheet = .leaderboard }
            Spacer()
            HoldButton(progress: progress, busy: phase == .identifying)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            // One scan per press, even if the finger stays down after it finishes.
                            guard !fingerDown else { return }
                            fingerDown = true
                            if phase == .idle && holdTask == nil { beginHold() }
                        }
                        .onEnded { _ in
                            fingerDown = false
                            endHold()
                        }
                )
                .accessibilityLabel("Hold to scan for three seconds")
                .accessibilityAddTraits(.isButton)
            Spacer()
            SideButton(symbol: "car.2.fill", label: "Garage") { sheet = .garage }
        }
        .padding(.horizontal, 28)
    }

    private var progress: Double {
        if case .holding(let p) = phase { return p }
        return phase == .identifying ? 1 : 0
    }

    @ViewBuilder private var cameraMessage: some View {
        switch camera.status {
        case .denied:
            CameraMessage(symbol: "camera.fill", title: "Camera access needed",
                    text: "Allow camera access for Curbside in Settings to spot cars.") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        case .unavailable:
            CameraMessage(symbol: "exclamationmark.triangle", title: "Camera unavailable",
                    text: "Check that no other app is using the camera, then try again.") { camera.start() }
        default:
            EmptyView()
        }
    }

    // MARK: scan flow

    private func beginHold() {
        guard Keychain.apiKey?.isEmpty == false else {
            show("Add your API key to start spotting")
            sheet = .settings
            return
        }
        guard camera.status == .running else { show("Camera still starting. Try again."); return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        phase = .holding(0)
        holdTask = Task { @MainActor in
            // Take the photo straight away and start recognising while the ring fills.
            guard let image = await camera.capture() else {
                show("Camera frame unavailable")
                reset()
                return
            }
            capturedImage = image
            identifyTask = Task { try await CarIdentifier.identify(image) }
            let start = Date()
            while !Task.isCancelled {
                let p = min(1, Date().timeIntervalSince(start) / Self.holdSeconds)
                phase = .holding(p)
                if p >= 1 { break }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            guard !Task.isCancelled else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await finish()
        }
    }

    private func endHold() {
        if case .holding(let p) = phase, p < 1 {
            holdTask?.cancel()
            identifyTask?.cancel()
            reset()
            show("Hold canceled. Hold for 3 seconds.")
        }
    }

    private func finish() async {
        phase = .identifying
        guard let task = identifyTask else { reset(); return }
        do {
            let id = try await task.value
            let result = store.add(id, image: capturedImage)
            reset()
            outcome = result
        } catch is CancellationError {
            reset()
        } catch {
            reset()
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            show(error.localizedDescription)
            if case CarIdentifier.Failure.badKey = error { sheet = .settings }
        }
    }

    private func reset() {
        phase = .idle
        holdTask = nil
        identifyTask = nil
        capturedImage = nil
    }

    private func show(_ text: String) {
        withAnimation { toast = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            withAnimation { if toast == text { toast = nil } }
        }
    }
}

// MARK: - Pieces

struct HoldButton: View {
    var progress: Double
    var busy: Bool

    var body: some View {
        ZStack {
            Circle().fill(Theme.panel.opacity(0.85))
            Circle().stroke(Color.white.opacity(0.3), lineWidth: 4)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if busy {
                ProgressView().controlSize(.large).tint(.white)
            } else {
                VStack(spacing: 2) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 30, weight: .semibold))
                    Text(progress > 0 ? "\(Int(progress * 100))%" : "HOLD")
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
            }
        }
        .frame(width: 96, height: 96)
        .scaleEffect(progress > 0 && progress < 1 ? 0.94 : 1)
        .animation(.spring(duration: 0.25), value: progress > 0)
        .contentShape(Circle())
    }
}

struct SideButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 50, height: 50)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(Theme.line))
                Text(label).font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
        }
    }
}

/// Corner brackets with a sweeping beam while scanning.
struct ScanFrame: View {
    var active: Bool
    @State private var sweep = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, l: CGFloat = 34
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: l, y: 0))
                    p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
                    p.move(to: CGPoint(x: 0, y: h - l)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: l, y: h))
                    p.move(to: CGPoint(x: w - l, y: h)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w, y: h - l))
                }
                .stroke(active ? Theme.amber : Theme.mint, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))

                if active {
                    LinearGradient(colors: [.clear, Theme.amber.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 70, height: h - 16)
                        .offset(x: sweep ? w / 2 - 35 : -w / 2 + 35)
                        .blendMode(.screen)
                        .onAppear {
                            sweep = false
                            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { sweep = true }
                        }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct StreakInfo: View {
    var days: Int
    var scannedToday: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(scannedToday ? "Streak safe for today" : (days > 0 ? "Spot a new car today to keep your streak" : "Spot a new car to start a streak"))
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(Streak.tiers.dropFirst(), id: \.days) { t in
                    VStack(spacing: 2) {
                        Text("\(t.days)d").font(.caption.weight(.bold))
                        Text("+\(t.percent)%").font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(days >= t.days ? Theme.amber.opacity(0.3) : Color.white.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Text("Streak bonuses add a percentage to every new car's value.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
    }
}

struct CameraMessage: View {
    var symbol: String
    var title: String
    var text: String
    var action: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.largeTitle)
            Text(title).font(.headline)
            Text(text).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Theme.muted)
            Button("Try again", action: action).buttonStyle(.borderedProminent)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .padding(32)
        .foregroundStyle(.white)
    }
}
