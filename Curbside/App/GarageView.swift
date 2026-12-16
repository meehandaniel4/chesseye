import SwiftUI

struct GarageView: View {
    enum Sort: String, CaseIterable, Identifiable {
        case high = "Highest value", low = "Lowest value", newest = "Newest", type = "Vehicle type"
        var id: String { rawValue }
    }

    @EnvironmentObject private var store: GarageStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var sort: Sort = .high
    @State private var rarity: Rarity?

    private var shown: [SpottedCar] {
        var list = store.cars
        if let rarity { list = list.filter { $0.rarity == rarity } }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter { ($0.name + " " + $0.rarity.name + " " + $0.color + " " + $0.bodyType.label).lowercased().contains(q) }
        }
        switch sort {
        case .high: list.sort { $0.total > $1.total }
        case .low: list.sort { $0.total < $1.total }
        case .newest: list.sort { $0.date > $1.date }
        case .type: list.sort { ($0.bodyType.label, -$0.total) < ($1.bodyType.label, -$1.total) }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    GarageSummary()
                    filters
                    if store.cars.isEmpty {
                        ContentUnavailableView("Scan your first vehicle", systemImage: "car.side",
                                               description: Text("Hold the scan button with a car in frame. New models land here."))
                            .padding(.top, 40)
                    } else if shown.isEmpty {
                        ContentUnavailableView.search(text: search)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(shown) { car in
                                NavigationLink(value: car) { CarCard(car: car) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Garage")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Search make, model or rarity")
            .navigationDestination(for: SpottedCar.self) { CarDetailView(car: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort", selection: $sort) {
                            ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: { Image(systemName: "arrow.up.arrow.down") }
                }
            }
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", selected: rarity == nil, color: .white) { rarity = nil }
                ForEach(Rarity.allCases) { r in
                    let count = store.cars.filter { $0.rarity == r }.count
                    chip("\(r.name) \(count)", selected: rarity == r, color: r.color) { rarity = rarity == r ? nil : r }
                }
            }
        }
    }

    private func chip(_ text: String, selected: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(selected ? color.opacity(0.3) : Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(selected ? color : Theme.line))
                .foregroundStyle(selected ? color : .white)
        }
    }
}

/// Garage value, counts and progress to the next milestone.
struct GarageSummary: View {
    @EnvironmentObject private var store: GarageStore

    var body: some View {
        let value = store.garageValue
        VStack(alignment: .leading, spacing: 12) {
            Text("Garage value").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            Text(value.dollars)
                .font(.system(size: 38, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.accent)
                .monospacedDigit()
            HStack(spacing: 18) {
                Label("\(store.cars.count) cars", systemImage: "car.2.fill")
                Label("\(store.streakDays)-day streak", systemImage: "flame.fill")
                if store.bountyEarnings > 0 { Label(store.bountyEarnings.money, systemImage: "target") }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            if let next = Milestone.next(for: value) {
                let prev = Milestone.highest(for: value)?.threshold ?? 0
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(value - prev), total: Double(next.threshold - prev)).tint(next.color)
                    Text("\((next.threshold - value).money) to \(next.title) (\(next.threshold.money))")
                        .font(.caption2).foregroundStyle(Theme.muted)
                }
            }
            MilestoneStrip(value: value)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }
}

struct MilestoneStrip: View {
    var value: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Milestone.all) { m in
                let got = value >= m.threshold
                VStack(spacing: 3) {
                    Image(systemName: got ? "rosette" : "lock.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(got ? m.color : Theme.muted.opacity(0.5))
                    Text(m.threshold.money).font(.system(size: 9, weight: .bold)).foregroundStyle(got ? .white : Theme.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct CarCard: View {
    @EnvironmentObject private var store: GarageStore
    var car: SpottedCar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.ink
                if let img = store.photo(for: car) {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: car.bodyType.symbol).font(.largeTitle).foregroundStyle(Theme.muted)
                }
            }
            .frame(height: 110)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(car.name).font(.subheadline.weight(.bold)).lineLimit(1)
            HStack {
                Text(car.total.money).font(.caption.weight(.heavy)).foregroundStyle(Theme.amber)
                Spacer()
                Circle().fill(car.rarity.gradient).frame(width: 8, height: 8)
                Text(car.rarity.name).font(.caption2.weight(.semibold)).foregroundStyle(car.rarity.color)
            }
        }
        .padding(8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(car.rarity.color.opacity(car.rarity >= .epic ? 0.8 : 0.25)))
        .foregroundStyle(.white)
    }
}

struct CarDetailView: View {
    @EnvironmentObject private var store: GarageStore
    @Environment(\.dismiss) private var dismiss
    var car: SpottedCar
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Group {
                    if let img = store.photo(for: car) {
                        Image(uiImage: img).resizable().scaledToFill()
                    } else {
                        Image(systemName: car.bodyType.symbol).font(.system(size: 80)).foregroundStyle(Theme.muted)
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 260)
                .background(Theme.ink)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(car.rarity.gradient, lineWidth: 2))

                VStack(spacing: 6) {
                    RarityBadge(rarity: car.rarity)
                    Text(car.name).font(.system(size: 28, weight: .black, design: .rounded)).multilineTextAlignment(.center)
                    Text([car.years, car.color.capitalized, car.bodyType.label].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(Theme.muted)
                    Text(car.total.dollars).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
                    Text("Market range \(car.valueLow.money)–\(car.valueHigh.money)").font(.caption).foregroundStyle(Theme.muted)
                }
                BreakdownList(lines: car.lines)
                if car.screenIcon && !car.iconNote.isEmpty { InfoRow(symbol: "film", title: "Screen icon", text: car.iconNote) }
                if !car.funFact.isEmpty { InfoRow(symbol: "lightbulb", title: "Did you know?", text: car.funFact) }
                InfoRow(symbol: "calendar", title: "Spotted", text: car.date.formatted(date: .long, time: .shortened))
                ShareCardButton(car: car, image: store.photo(for: car))
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete vehicle", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(.white)
        .navigationTitle(car.make)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete \(car.name)? Its value leaves your garage.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete vehicle", role: .destructive) {
                store.delete(car)
                dismiss()
            }
        }
    }
}
