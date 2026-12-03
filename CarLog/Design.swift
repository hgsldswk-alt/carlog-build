import SwiftUI
import UIKit

enum Theme {
    static let blue = Color(rgb: 0x2B4C9B)
    static let accent = Color.adaptive(0x2B4C9B, 0xAEC2F5)
    static let blueLight = Color(rgb: 0x3A62BD)
    static let yellow = Color(rgb: 0xF6D365)
    static let brick = Color(rgb: 0xC2553F)
    static let teal = Color(rgb: 0x2A9D8F)
    static let amber = Color(rgb: 0xE8A92B)
    static let ink = Color.adaptive(0x1E2430, 0xF4F2EA)
    static let muted = Color.adaptive(0x606774, 0xC2C7D0)
    static let paper = Color.adaptive(0xF5F3EE, 0x151821)
    static let card = Color.adaptive(0xFFFFFF, 0x222734)
    static let line = Color.adaptive(0xE6E1D6, 0x3B4150)
    static let paleBlue = Color.adaptive(0xEEF2FB, 0x313E5B)
    static let spec = Color(rgb: 0x1E2430)

    static let carGradient = LinearGradient(colors: [Color(rgb: 0xDCE6F7), Color(rgb: 0xF3EEDF)],
                                            startPoint: .top, endPoint: .bottom)
}

extension Color {
    init(rgb: UInt32) { self.init(uiColor: UIColor(rgb: rgb)) }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

extension View {
    func card(_ radius: CGFloat = 16) -> some View {
        self.background(Theme.card, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: .black.opacity(0.07), radius: 10, x: 0, y: 4)
    }

    func screen(_ id: String) -> some View {
        self.accessibilityElement(children: .contain).accessibilityIdentifier(id)
    }
}

struct PageTitle: View {
    let title: String
    var symbol: String?
    var actionLabel = ""
    var actionID = ""
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .center) {
            Text(title).font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            if let action, let symbol {
                Button(action: action) {
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(Theme.line, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).accessibilityLabel(actionLabel).accessibilityIdentifier(actionID)
            }
        }
        .foregroundStyle(Theme.ink)
    }
}

struct Primary: View {
    let title: String
    let id: String
    var symbol: String?
    var secondary = false
    var action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol) }
                Text(self.title).multilineTextAlignment(.center)
            }
            .font(.system(size: 16, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, 6)
            .foregroundStyle(self.secondary ? Theme.accent : .white)
            .background(self.secondary ? Theme.card : Theme.blue, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct ArtImage: View {
    let name: String
    var body: some View {
        Image(name).resizable().scaledToFit().accessibilityHidden(true)
    }
}

struct EmptyCard: View {
    let title: String
    let art: String
    var body: some View {
        VStack(spacing: 10) {
            ArtImage(name: art).frame(width: 84, height: 84)
            Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity).padding().card()
    }
}

struct Receipt<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(0..<max(0, Int(proxy.size.width / 12)), id: \.self) { _ in
                        Circle().fill(Theme.paper).frame(width: 10, height: 10)
                    }
                }.offset(y: -5)
            }.frame(height: 5).clipped()
            self.content.padding(.horizontal, 12).padding(.bottom, 6)
        }.card(12)
    }
}

struct DashedRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { line in
            line.move(to: CGPoint(x: rect.minX, y: rect.midY))
            line.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

struct ReceiptRow: View {
    let entry: LogEntry
    let prefs: Preferences
    var carName: String?
    var economy: String?

    private var details: String {
        var fields = [Civil.text(entry.date), prefs.distance.text(entry.km)]
        if let carName { fields.append(carName) }
        if let economy { fields.append(economy) }
        if !entry.receiptLocation.isEmpty { fields.append(L.f("record.receiptAt", entry.receiptLocation)) }
        return fields.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 9) {
            ArtImage(name: entry.image).frame(width: 26, height: 26).padding(4)
                .background(self.entry.isFuel ? Theme.teal.opacity(0.17) : Theme.yellow.opacity(0.25),
                            in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title(prefs.volume)).font(.subheadline.weight(.semibold))
                Text(details).font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            if let amount = entry.amount { Text(prefs.money(amount)).font(.subheadline.bold()).fixedSize() }
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
