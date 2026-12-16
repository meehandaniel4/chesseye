import SwiftUI

/// Shown after a scan: the car, its rarity and what it earned.
struct ResultView: View {
    var outcome: ScanOutcome
    var onDone: () -> Void
    @State private var appeared = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    photo
                    VStack(spacing: 8) {
                        RarityBadge(rarity: outcome.car.rarity)
                        Text(outcome.car.name)
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .multilineTextAlignment(.center)
                        Text([outcome.car.years, outcome.car.color.capitalized, outcome.car.bodyType.label]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(Theme.muted)
                    }

                    VStack(spacing: 4) {
                        Text(outcome.alreadyOwned ? "Already in your garage" : "Added to your garage")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(outcome.alreadyOwned ? Theme.muted : Theme.mint)
                        Text("+" + outcome.total.dollars)
                            .font(.system(size: 44, weight: .heavy, design: .rounded))
                            .foregroundStyle(outcome.total > 0 ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.muted))
                            .scaleEffect(appeared ? 1 : 0.6)
                            .opacity(appeared ? 1 : 0)
                    }

                    if !outcome.earned.isEmpty {
                        BreakdownList(lines: outcome.earned)
                    } else {
                        Text("Same model already spotted. Find a new one to grow your garage — bounties still count.")
                            .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    }

                    if let m = outcome.newMilestone {
                        HStack {
                            Image(systemName: "rosette").font(.title2)
                            VStack(alignment: .leading) {
                                Text("Milestone unlocked").font(.caption).foregroundStyle(Theme.muted)
                                Text("\(m.title) · \(m.threshold.money) garage").font(.headline)
                            }
                            Spacer()
                        }
                        .padding()
                        .background(m.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(m.color.opacity(0.6)))
                    }

                    if !outcome.car.iconNote.isEmpty && outcome.car.screenIcon {
                        InfoRow(symbol: "film", title: "Screen icon", text: outcome.car.iconNote)
                    }
                    if !outcome.car.funFact.isEmpty {
                        InfoRow(symbol: "lightbulb", title: "Did you know?", text: outcome.car.funFact)
                    }

                    HStack(spacing: 12) {
                        ShareCardButton(car: outcome.car, image: outcome.image)
                        Button(action: onDone) {
                            Text("Keep spotting")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.accent, in: Capsule())
                                .foregroundStyle(.black)
                        }
                    }
                }
                .padding(20)
            }
        }
        .foregroundStyle(.white)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.4).delay(0.15)) { appeared = true } }
    }

    private var photo: some View {
        Group {
            if let img = outcome.image {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: outcome.car.bodyType.symbol).font(.system(size: 80)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(outcome.car.rarity.gradient, lineWidth: 2))
    }
}

struct BreakdownList: View {
    var lines: [ValueLine]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(lines) { l in
                HStack {
                    Image(systemName: l.kind.symbol).frame(width: 24).foregroundStyle(Theme.mint)
                    Text(l.label)
                    Spacer()
                    Text("+" + l.amount.dollars).monospacedDigit().fontWeight(.semibold)
                }
                .font(.subheadline)
                .padding(.vertical, 10)
                if l.id != lines.last?.id { Divider().overlay(Theme.line) }
            }
        }
        .padding(.horizontal, 14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct InfoRow: View {
    var symbol: String
    var title: String
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.amber).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                Text(text).font(.subheadline)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}
