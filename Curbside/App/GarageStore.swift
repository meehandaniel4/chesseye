import Foundation
import UIKit

/// Result of adding a scan to the garage.
struct ScanOutcome: Identifiable {
    var id = UUID()
    var car: SpottedCar
    var image: UIImage?
    var alreadyOwned: Bool
    /// Lines earned by this scan (value lines for a new car, plus bounty awards).
    var earned: [ValueLine]
    var newMilestone: Milestone?
    var total: Int { earned.reduce(0) { $0 + $1.amount } }
}

/// The garage, bounty progress and records, saved as JSON in Documents.
@MainActor
final class GarageStore: ObservableObject {
    static let shared = GarageStore()

    private struct SaveFile: Codable {
        var cars: [SpottedCar] = []
        var bountyDay: String = ""
        var bountiesDone: [String] = []
        var bountyEarnings: Int = 0
        var bestStreak: Int = 0
        var scanDates: [Date] = []
    }

    @Published private(set) var cars: [SpottedCar] = []
    @Published private(set) var bountyDay: String = ""
    @Published private(set) var bountiesDone: Set<String> = []
    /// Cash earned from bounties; counted in the garage value.
    @Published private(set) var bountyEarnings = 0
    @Published private(set) var bestStreak = 0
    /// Days a new car was added (also kept when cars are deleted).
    @Published private(set) var scanDates: [Date] = []

    private let folder: URL
    private var file: URL { folder.appendingPathComponent("garage.json") }
    private var photos: URL { folder.appendingPathComponent("photos", isDirectory: true) }

    init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        load()
    }

    var garageValue: Int { cars.reduce(0) { $0 + $1.total } + bountyEarnings }
    var streakDays: Int { Streak.days(from: scanDates) }
    var scannedToday: Bool { Streak.scannedToday(scanDates) }

    func todaysBounties() -> [Bounty] { Bounties.today() }

    func isBountyDone(_ b: Bounty) -> Bool {
        bountyDay == Bounties.dayKey() && bountiesDone.contains(b.id)
    }

    func photo(for car: SpottedCar) -> UIImage? {
        guard car.hasPhoto else { return nil }
        return UIImage(contentsOfFile: photoURL(car.id).path)
    }

    private func photoURL(_ id: UUID) -> URL { photos.appendingPathComponent(id.uuidString + ".jpg") }

    /// Adds a recognised car, awarding value for a new model and any bounties it meets.
    func add(_ ident: Identification, image: UIImage?) -> ScanOutcome {
        let body = BodyType(rawValue: ident.body_type.lowercased()) ?? .other
        let previousValue = garageValue
        let now = Date()
        let streakAfter = Streak.scannedToday(scanDates) ? streakDays : streakDays + 1
        var car = SpottedCar(make: ident.make, model: ident.model, years: ident.years, bodyType: body, color: ident.color,
                             valueLow: ident.value_low_usd, valueHigh: ident.value_high_usd,
                             screenIcon: ident.screen_icon, iconNote: ident.screen_icon_note, funFact: ident.fun_fact,
                             date: now, lines: [], hasPhoto: false)
        car.lines = ValueMath.lines(low: car.valueLow, high: car.valueHigh, screenIcon: car.screenIcon,
                                    streakPercent: Streak.percent(forDays: streakAfter))

        let existing = cars.first { $0.modelKey == car.modelKey }
        var earned: [ValueLine] = []

        if let existing {
            car = existing
        } else {
            if let image, let data = image.jpegData(compressionQuality: 0.82) {
                car.hasPhoto = (try? data.write(to: photoURL(car.id))) != nil
            }
            cars.insert(car, at: 0)
            scanDates.append(now)
            earned = car.lines
        }

        // Bounties count even for a model you already own.
        if bountyDay != Bounties.dayKey() {
            bountyDay = Bounties.dayKey()
            bountiesDone = []
        }
        let todays = Bounties.today()
        for b in todays where !bountiesDone.contains(b.id) && b.test(car) {
            bountiesDone.insert(b.id)
            earned.append(ValueLine(kind: .bounty, amount: b.reward, note: b.title.replacingOccurrences(of: "Spot ", with: "")))
            bountyEarnings += b.reward
        }
        if todays.allSatisfy({ bountiesDone.contains($0.id) }) && !bountiesDone.contains("sweep") && !todays.isEmpty {
            bountiesDone.insert("sweep")
            earned.append(ValueLine(kind: .sweep, amount: Bounties.sweepReward))
            bountyEarnings += Bounties.sweepReward
        }

        bestStreak = max(bestStreak, streakDays)
        save()

        let before = Milestone.highest(for: previousValue)?.threshold ?? 0
        let after = Milestone.highest(for: garageValue)
        let milestone = (after?.threshold ?? 0) > before ? after : nil
        GameCenter.shared.submit(garageValue: garageValue, carCount: cars.count)
        return ScanOutcome(car: car, image: image, alreadyOwned: existing != nil, earned: earned, newMilestone: milestone)
    }

    func delete(_ car: SpottedCar) {
        cars.removeAll { $0.id == car.id }
        try? FileManager.default.removeItem(at: photoURL(car.id))
        save()
    }

    func resetAll() {
        for c in cars { try? FileManager.default.removeItem(at: photoURL(c.id)) }
        cars = []; bountiesDone = []; bountyDay = ""; bountyEarnings = 0; bestStreak = 0; scanDates = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: file),
              let s = try? JSONDecoder().decode(SaveFile.self, from: data) else { return }
        cars = s.cars
        bountyDay = s.bountyDay
        bountiesDone = Set(s.bountiesDone)
        bountyEarnings = s.bountyEarnings
        bestStreak = s.bestStreak
        scanDates = s.scanDates
    }

    private func save() {
        let s = SaveFile(cars: cars, bountyDay: bountyDay, bountiesDone: Array(bountiesDone),
                         bountyEarnings: bountyEarnings, bestStreak: bestStreak, scanDates: scanDates)
        if let data = try? JSONEncoder().encode(s) {
            try? data.write(to: file, options: .atomic)
        }
    }
}
