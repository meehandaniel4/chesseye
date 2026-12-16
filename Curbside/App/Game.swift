import Foundation
import SwiftUI

// MARK: - Rarity

enum Rarity: Int, Codable, CaseIterable, Comparable, Identifiable {
    case common, uncommon, rare, epic, legendary, mythic

    var id: Int { rawValue }
    static func < (a: Rarity, b: Rarity) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .common: "Common"
        case .uncommon: "Uncommon"
        case .rare: "Rare"
        case .epic: "Epic"
        case .legendary: "Legendary"
        case .mythic: "Mythic"
        }
    }

    /// Lowest base value (USD) that reaches this tier.
    var minimum: Int {
        switch self {
        case .common: 0
        case .uncommon: 20_000
        case .rare: 40_000
        case .epic: 80_000
        case .legendary: 250_000
        case .mythic: 1_000_000
        }
    }

    /// Flat bonus added on top of the base value.
    var bonus: Int {
        switch self {
        case .common: 250
        case .uncommon: 1_000
        case .rare: 2_500
        case .epic: 7_500
        case .legendary: 20_000
        case .mythic: 50_000
        }
    }

    var color: Color {
        switch self {
        case .common: Color(red: 0.82, green: 0.84, blue: 0.88)
        case .uncommon: Color(red: 0.40, green: 0.95, blue: 0.55)
        case .rare: Color(red: 0.30, green: 0.72, blue: 1.0)
        case .epic: Color(red: 0.74, green: 0.50, blue: 1.0)
        case .legendary: Color(red: 1.0, green: 0.76, blue: 0.25)
        case .mythic: Color(red: 1.0, green: 0.45, blue: 0.62)
        }
    }

    var gradient: LinearGradient {
        let colors: [Color] = self == .mythic
            ? [.red, .orange, .yellow, .mint, .cyan, .purple]
            : [color, color.opacity(0.6)]
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func forValue(_ value: Int) -> Rarity {
        allCases.last { value >= $0.minimum } ?? .common
    }
}

// MARK: - Value lines

enum LineKind: String, Codable {
    case base, rarity, screenIcon, beater, streak, bounty, sweep

    var label: String {
        switch self {
        case .base: "Base value"
        case .rarity: "Rarity bonus"
        case .screenIcon: "Screen icon"
        case .beater: "Beater bonus"
        case .streak: "Streak bonus"
        case .bounty: "Daily bounty"
        case .sweep: "All 3 bounties"
        }
    }

    var symbol: String {
        switch self {
        case .base: "dollarsign.circle"
        case .rarity: "sparkles"
        case .screenIcon: "film"
        case .beater: "wrench.and.screwdriver"
        case .streak: "flame"
        case .bounty: "target"
        case .sweep: "checkmark.seal"
        }
    }
}

struct ValueLine: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: LineKind
    var amount: Int
    var note: String?

    var label: String {
        if kind == .rarity, let note { return note + " rarity" }
        if kind == .bounty, let note { return "Bounty · " + note }
        return kind.label
    }
}

// MARK: - Vehicle

enum BodyType: String, Codable, CaseIterable {
    case sedan, coupe, convertible, hatchback, wagon, suv, pickup, van, sports, supercar, motorcycle, commercial, other

    var label: String {
        switch self {
        case .suv: "SUV"
        case .pickup: "Pickup"
        default: rawValue.capitalized
        }
    }

    var symbol: String {
        switch self {
        case .suv: "suv.side.fill"
        case .pickup: "truck.pickup.side.fill"
        case .van: "bus.fill"
        case .motorcycle: "motorcycle"
        case .commercial: "box.truck.fill"
        case .convertible: "car.side.rear.open.fill"
        default: "car.side.fill"
        }
    }
}

struct SpottedCar: Codable, Identifiable, Hashable {
    var id = UUID()
    var make: String
    var model: String
    var years: String
    var bodyType: BodyType
    var color: String
    var valueLow: Int
    var valueHigh: Int
    var screenIcon: Bool
    var iconNote: String
    var funFact: String
    var date: Date
    /// Lines earned when this car was first added (base, rarity, bonuses).
    var lines: [ValueLine]
    var hasPhoto: Bool

    var name: String { "\(make) \(model)" }
    var base: Int { lines.first { $0.kind == .base }?.amount ?? (valueLow + valueHigh) / 2 }
    var rarity: Rarity { Rarity.forValue(base) }
    var total: Int { lines.reduce(0) { $0 + $1.amount } }

    /// Same make+model counts as a duplicate.
    var modelKey: String {
        (make + " " + model).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    var earliestYear: Int? {
        let digits = years.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.filter { $0 > 1880 && $0 < 2100 }
        return digits.min()
    }
}

/// What Claude reports about a photo.
struct Identification: Codable {
    var is_vehicle: Bool
    var rejection_reason: String
    var make: String
    var model: String
    var years: String
    var body_type: String
    var color: String
    var value_low_usd: Int
    var value_high_usd: Int
    var screen_icon: Bool
    var screen_icon_note: String
    var fun_fact: String
}

enum ValueMath {
    static let screenIconRate = 0.25
    static let beaterCeiling = 6_000
    static let beaterBonus = 1_500

    static func lines(low: Int, high: Int, screenIcon: Bool, streakPercent: Int) -> [ValueLine] {
        let base = max(0, (low + high) / 2)
        let rarity = Rarity.forValue(base)
        var out = [ValueLine(kind: .base, amount: base),
                   ValueLine(kind: .rarity, amount: rarity.bonus, note: rarity.name)]
        if screenIcon { out.append(ValueLine(kind: .screenIcon, amount: Int((Double(base) * screenIconRate).rounded()))) }
        if base > 0 && base < beaterCeiling { out.append(ValueLine(kind: .beater, amount: beaterBonus)) }
        if streakPercent > 0 {
            let subtotal = out.reduce(0) { $0 + $1.amount }
            out.append(ValueLine(kind: .streak, amount: subtotal * streakPercent / 100, note: "\(streakPercent)%"))
        }
        return out
    }
}

// MARK: - Streaks

enum Streak {
    static let tiers: [(days: Int, percent: Int)] = [(0, 0), (3, 2), (7, 5), (14, 10), (30, 15)]

    static func percent(forDays days: Int) -> Int {
        tiers.last { days >= $0.days }?.percent ?? 0
    }

    /// Consecutive days, ending today or yesterday, with at least one new car.
    static func days(from dates: [Date], now: Date = .now, calendar: Calendar = .current) -> Int {
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let y = calendar.date(byAdding: .day, value: -1, to: day), days.contains(y) else { return 0 }
            day = y
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return count
    }

    static func scannedToday(_ dates: [Date], now: Date = .now) -> Bool {
        dates.contains { Calendar.current.isDate($0, inSameDayAs: now) }
    }
}

// MARK: - Daily bounties

struct Bounty: Identifiable, Hashable {
    var id: String
    var title: String
    var detail: String
    var symbol: String
    var reward: Int
    var test: (SpottedCar) -> Bool

    static func == (a: Bounty, b: Bounty) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum Bounties {
    static let sweepReward = 10_000

    static let pool: [Bounty] = {
        var list: [Bounty] = []
        let bodies: [(BodyType, String, Int)] = [
            (.suv, "Spot an SUV", 2_000), (.pickup, "Spot a pickup", 2_500), (.convertible, "Spot a convertible", 5_000),
            (.van, "Spot a van", 3_000), (.coupe, "Spot a coupe", 3_000), (.wagon, "Spot a wagon", 6_000),
            (.hatchback, "Spot a hatchback", 2_500), (.sports, "Spot a sports car", 5_000), (.commercial, "Spot a work truck", 4_000),
        ]
        for (b, t, r) in bodies {
            list.append(Bounty(id: "body-\(b.rawValue)", title: t, detail: b.label, symbol: b.symbol, reward: r) { $0.bodyType == b })
        }
        let colors: [(String, Int)] = [("red", 2_500), ("blue", 2_000), ("white", 1_500), ("black", 1_500),
                                        ("yellow", 6_000), ("green", 5_000), ("orange", 6_000), ("silver", 1_500)]
        for (c, r) in colors {
            list.append(Bounty(id: "color-\(c)", title: "Spot a \(c) car", detail: c.capitalized + " paint",
                               symbol: "paintpalette.fill", reward: r) { $0.color.lowercased().contains(c) })
        }
        list.append(Bounty(id: "era-90", title: "Spot a pre-1990 car", detail: "Built before 1990", symbol: "clock.arrow.circlepath", reward: 7_500) {
            ($0.earliestYear ?? 3000) < 1990 })
        list.append(Bounty(id: "era-00", title: "Spot a pre-2000 car", detail: "Built before 2000", symbol: "clock", reward: 4_000) {
            ($0.earliestYear ?? 3000) < 2000 })
        list.append(Bounty(id: "rare", title: "Spot a Rare or better", detail: "Base value $40k+", symbol: "sparkles", reward: 5_000) {
            $0.rarity >= .rare })
        list.append(Bounty(id: "epic", title: "Spot an Epic or better", detail: "Base value $80k+", symbol: "sparkles.rectangle.stack", reward: 10_000) {
            $0.rarity >= .epic })
        list.append(Bounty(id: "beater", title: "Spot a beater", detail: "Worth under $6k", symbol: "wrench.and.screwdriver", reward: 3_000) {
            $0.base < ValueMath.beaterCeiling })
        list.append(Bounty(id: "icon", title: "Spot a screen icon", detail: "Famous from film, TV or games", symbol: "film", reward: 7_500) {
            $0.screenIcon })
        return list
    }()

    static func dayKey(_ date: Date = .now) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Three bounties for the day, the same for everyone on that date.
    static func today(_ date: Date = .now) -> [Bounty] {
        var seed = UInt64(abs(dayKey(date).hashValueStable))
        var picked: [Bounty] = []
        var usedKinds = Set<String>()
        var tries = 0
        while picked.count < 3 && tries < 200 {
            tries += 1
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let b = pool[Int((seed >> 33) % UInt64(pool.count))]
            let kind = String(b.id.split(separator: "-").first ?? "")
            if picked.contains(b) || usedKinds.contains(kind) { continue }
            usedKinds.insert(kind)
            picked.append(b)
        }
        return picked
    }

    static func timeUntilReset(_ now: Date = .now) -> TimeInterval {
        let next = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        return next.timeIntervalSince(now)
    }
}

private extension String {
    /// Swift's hashValue is randomised per launch; this one is stable.
    var hashValueStable: Int64 {
        var h: UInt64 = 1469598103934665603
        for b in utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int64(bitPattern: h & 0x7fff_ffff_ffff_ffff)
    }
}

// MARK: - Milestones

struct Milestone: Identifiable {
    var threshold: Int
    var title: String
    var color: Color
    var id: Int { threshold }

    static let all: [Milestone] = [
        Milestone(threshold: 100_000, title: "Driveway", color: Theme.muted),
        Milestone(threshold: 1_000_000, title: "Millionaire Row", color: Theme.mint),
        Milestone(threshold: 5_000_000, title: "Collector", color: .green),
        Milestone(threshold: 10_000_000, title: "Showroom", color: .purple),
        Milestone(threshold: 25_000_000, title: "Concours", color: .pink),
        Milestone(threshold: 50_000_000, title: "Museum", color: Theme.amber),
        Milestone(threshold: 100_000_000, title: "Curb Legend", color: .cyan),
    ]

    static func highest(for value: Int) -> Milestone? { all.last { value >= $0.threshold } }
    static func next(for value: Int) -> Milestone? { all.first { value < $0.threshold } }
}
