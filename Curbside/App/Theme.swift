import SwiftUI

enum Theme {
    static let ink = Color(red: 0.07, green: 0.06, blue: 0.11)
    static let panel = Color(red: 0.12, green: 0.11, blue: 0.18)
    static let line = Color.white.opacity(0.14)
    static let muted = Color(red: 0.74, green: 0.73, blue: 0.82)
    static let amber = Color(red: 1.0, green: 0.66, blue: 0.19)
    static let mint = Color(red: 0.47, green: 0.94, blue: 0.86)
    static let accent = LinearGradient(colors: [amber, Color(red: 1.0, green: 0.42, blue: 0.29)],
                                       startPoint: .leading, endPoint: .trailing)
    static let background = LinearGradient(colors: [Color(red: 0.10, green: 0.08, blue: 0.16), ink],
                                           startPoint: .top, endPoint: .bottom)
}

/// "CURBSIDE" wordmark used in headers and share cards.
struct Wordmark: View {
    var size: CGFloat = 22
    var body: some View {
        HStack(spacing: size * 0.25) {
            Image(systemName: "car.side.fill")
                .foregroundStyle(Theme.accent)
            Text("CURBSIDE")
                .font(.system(size: size, weight: .black, design: .rounded))
                .tracking(-0.5)
                .foregroundStyle(.white)
        }
        .font(.system(size: size * 0.9))
    }
}

struct GlassCircleButton: View {
    var systemName: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 42, height: 42)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Theme.line))
        }
        .foregroundStyle(.white)
    }
}

struct RarityBadge: View {
    var rarity: Rarity
    var body: some View {
        Text(rarity.name.uppercased())
            .font(.system(size: 11, weight: .heavy, design: .rounded))
            .tracking(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(rarity.color.opacity(0.18), in: Capsule())
            .overlay(Capsule().stroke(rarity.gradient, lineWidth: 1.2))
            .foregroundStyle(rarity.color)
    }
}

extension Int {
    /// $1.2M, $85k, $950
    var money: String {
        let v = Double(self)
        if abs(v) >= 1_000_000 {
            return "$" + String(format: v.truncatingRemainder(dividingBy: 1_000_000) == 0 ? "%.0fM" : "%.1fM", v / 1_000_000)
        }
        if abs(v) >= 10_000 { return "$" + String(format: "%.0fk", (v / 1000).rounded()) }
        if abs(v) >= 1000 { return "$" + String(format: "%.1fk", v / 1000).replacingOccurrences(of: ".0k", with: "k") }
        return "$\(self)"
    }

    /// $170,000
    var dollars: String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: self)) ?? "$\(self)"
    }
}
