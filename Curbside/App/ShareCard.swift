import SwiftUI

/// A 4:5 image card for sharing a spot.
struct ShareCard: View {
    var car: SpottedCar
    var image: UIImage?
    var garageValue: Int
    var playerName: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.background
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 1080, height: 1350).clipped()
            } else {
                Image(systemName: car.bodyType.symbol).font(.system(size: 400)).foregroundStyle(Theme.muted.opacity(0.3))
                    .frame(width: 1080, height: 1350)
            }
            LinearGradient(colors: [.black.opacity(0.5), .clear, .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 18) {
                Wordmark(size: 56)
                Spacer()
                Text(car.rarity.name.uppercased())
                    .font(.system(size: 34, weight: .heavy, design: .rounded)).tracking(4)
                    .foregroundStyle(car.rarity.color)
                Text(car.name)
                    .font(.system(size: 92, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.5)
                Text("+" + car.total.dollars)
                    .font(.system(size: 110, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Text((playerName.isEmpty ? "My" : playerName + "'s") + " garage: " + garageValue.dollars)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.muted)
            }
            .padding(70)
        }
        .frame(width: 1080, height: 1350)
    }
}

struct ShareCardButton: View {
    @EnvironmentObject private var store: GarageStore
    @AppStorage("playerName") private var playerName = ""
    var car: SpottedCar
    var image: UIImage?
    @State private var rendered: Image?

    var body: some View {
        Group {
            if let rendered {
                ShareLink(item: rendered, preview: SharePreview(car.name, image: rendered)) { label }
            } else {
                ProgressView().frame(width: 56, height: 50)
            }
        }
        .task(id: car.id) { render() }
    }

    private var label: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.headline)
            .frame(width: 56, height: 50)
            .background(Theme.panel, in: Capsule())
            .overlay(Capsule().stroke(Theme.line))
            .foregroundStyle(.white)
    }

    @MainActor private func render() {
        let renderer = ImageRenderer(content: ShareCard(car: car, image: image, garageValue: store.garageValue, playerName: playerName))
        renderer.scale = 1
        if let ui = renderer.uiImage { rendered = Image(uiImage: ui) }
    }
}
