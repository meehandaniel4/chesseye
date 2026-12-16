import SwiftUI

// MARK: - Bounties

struct BountiesView: View {
    @EnvironmentObject private var store: GarageStore

    var body: some View {
        let bounties = store.todaysBounties()
        let done = bounties.filter(store.isBountyDone).count
        NavigationStack {
            List {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        HStack {
                            Image(systemName: "clock")
                            Text("Resets in \(Self.format(Bounties.timeUntilReset(ctx.date)))").monospacedDigit()
                            Spacer()
                            Text("\(done) of 3 complete").foregroundStyle(Theme.muted)
                        }
                        .font(.subheadline)
                    }
                }
                Section("Today's targets") {
                    ForEach(bounties) { b in
                        let complete = store.isBountyDone(b)
                        HStack(spacing: 14) {
                            Image(systemName: complete ? "checkmark.circle.fill" : b.symbol)
                                .font(.title2)
                                .foregroundStyle(complete ? Theme.mint : Theme.amber)
                                .frame(width: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.title).font(.headline).strikethrough(complete)
                                Text(b.detail).font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Text("+" + b.reward.money).font(.subheadline.weight(.heavy)).foregroundStyle(complete ? Theme.muted : Theme.amber)
                        }
                        .padding(.vertical, 4)
                    }
                    HStack(spacing: 14) {
                        Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(done == 3 ? Theme.mint : Theme.muted).frame(width: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Complete all three").font(.headline)
                            Text("Bonus for sweeping the board").font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text("+" + Bounties.sweepReward.money).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.amber)
                    }
                }
                Section {
                    Text("Bounties count even if you already own the model. Rewards go straight into your garage value.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .navigationTitle("Daily Bounties")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }
}

// MARK: - Leaderboard

struct LeaderboardView: View {
    @EnvironmentObject private var store: GarageStore
    @EnvironmentObject private var gameCenter: GameCenter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "gamecontroller.fill").font(.title2).foregroundStyle(Theme.mint)
                        VStack(alignment: .leading) {
                            Text("Global leaderboard").font(.headline)
                            Text(gameCenter.statusText).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    Button {
                        gameCenter.showLeaderboard()
                    } label: {
                        Label("Open Game Center leaderboard", systemImage: "trophy.fill")
                    }
                    .disabled(!gameCenter.isAuthenticated)
                    if !gameCenter.isAuthenticated {
                        Button("Try signing in again") { gameCenter.authenticate() }
                    }
                }
                Section("Your records") {
                    record("Garage value", store.garageValue.dollars, "dollarsign.circle.fill")
                    record("Cars collected", "\(store.cars.count)", "car.2.fill")
                    record("Best spot", store.cars.max { $0.total < $1.total }.map { "\($0.name) · \($0.total.money)" } ?? "—", "star.fill")
                    record("Current streak", "\(store.streakDays) days", "flame.fill")
                    record("Longest streak", "\(max(store.bestStreak, store.streakDays)) days", "flame")
                    record("Bounty earnings", store.bountyEarnings.dollars, "target")
                    record("Mythic / Legendary", "\(store.cars.filter { $0.rarity == .mythic }.count) / \(store.cars.filter { $0.rarity == .legendary }.count)", "sparkles")
                }
            }
            .navigationTitle("Leaderboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    private func record(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Text(value).fontWeight(.semibold).foregroundStyle(Theme.amber).lineLimit(1)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var store: GarageStore
    @Environment(\.dismiss) private var dismiss
    @State private var key = Keychain.apiKey ?? ""
    @AppStorage("model") private var model = CarIdentifier.defaultModel
    @AppStorage("playerName") private var playerName = ""
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-…", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Model", selection: $model) {
                        ForEach(CarIdentifier.models, id: \.id) { Text($0.label).tag($0.id) }
                    }
                } header: {
                    Text("Car recognition")
                } footer: {
                    Text("Curbside sends each scan photo to Anthropic's Claude to identify the car. Create an API key at console.anthropic.com → API Keys. The key is stored in your iPhone's Keychain. Each scan is billed to your Anthropic account.")
                }
                Section("Share cards") {
                    TextField("Your name (optional)", text: $playerName)
                }
                Section {
                    Button("Reset garage", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Deletes every car, photo, streak and bounty on this device.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        Keychain.apiKey = key
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
            .confirmationDialog("Reset your whole garage?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset garage", role: .destructive) { store.resetAll() }
            }
        }
    }
}

// MARK: - Help

struct HelpView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("How to spot") {
                    HowToRow(symbol: "camera.viewfinder", text: "Fit the whole vehicle inside the corners.")
                    HowToRow(symbol: "hand.tap", text: "Hold the button for 3 seconds. Let go at 100%.")
                    HowToRow(symbol: "car.2.fill", text: "New models are added to your garage. The same model twice earns nothing new.")
                }
                Section("Value") {
                    HowToRow(symbol: "dollarsign.circle", text: "Base value is the middle of the car's market price range.")
                    HowToRow(symbol: "sparkles", text: "Rarity bonus by base value:")
                    ForEach(Rarity.allCases) { r in
                        HStack {
                            RarityBadge(rarity: r)
                            Spacer()
                            Text("\(r.minimum.money)+").foregroundStyle(Theme.muted)
                            Text("+" + r.bonus.money).fontWeight(.bold).frame(width: 70, alignment: .trailing)
                        }
                    }
                    HowToRow(symbol: "film", text: "Screen icons (famous from film, TV or games) earn +25%.")
                    HowToRow(symbol: "wrench.and.screwdriver", text: "Beaters under $6k earn a flat +$1.5k.")
                    HowToRow(symbol: "flame", text: "Streaks add 2% at 3 days, 5% at 7, 10% at 14 and 15% at 30.")
                    HowToRow(symbol: "target", text: "Daily bounties pay out once per day each, plus a bonus for all three.")
                }
                Section {
                    Text("Be respectful: don't photograph people or trespass. Scan photos stay on your phone; only the scan itself is sent to Claude for recognition.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .navigationTitle("How to spot")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
