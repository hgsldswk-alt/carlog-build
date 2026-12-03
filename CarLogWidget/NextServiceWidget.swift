import SwiftUI
import WidgetKit

struct WidgetEntry: TimelineEntry {
    let date: Date
    let task: String
    let detail: String
    let car: String
    let image: String
    let color: UInt32
}

struct ServiceProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry {
        WidgetEntry(date: .now, task: L.t("preset.oil"), detail: L.t("hero.next"), car: "", image: "oil", color: 0x2B4C9B)
    }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        completion(context.isPreview ? self.placeholder(in: context) : self.entry(on: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        let now = Date.now
        let dates = [now] + (1...3).map { Civil.add($0, to: now) }
        let entries = dates.map { self.entry(on: $0) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(60 * 60))))
    }

    private func entry(on date: Date) -> WidgetEntry {
        guard let state = try? LocalStore().load() else {
            return WidgetEntry(date: date, task: L.t("widget.unavailable"), detail: "", car: "", image: "emptyManual", color: 0x2B4C9B)
        }
        guard state.access.unlocked else {
            return WidgetEntry(date: date, task: L.t("widget.locked"), detail: "", car: "", image: "tools", color: 0x2B4C9B)
        }
        let cars = state.garage.vehicles
        guard let next = DueEngine.items(cars, on: date).first else {
            let title = L.t(cars.isEmpty ? "vehicle.first" : "hero.noTasks")
            return WidgetEntry(date: date, task: title, detail: "", car: "",
                               image: cars.isEmpty ? "emptyGarage" : "emptyManual", color: 0x2B4C9B)
        }
        return WidgetEntry(date: date, task: next.task.label, detail: next.summary(state.garage.settings.distance),
                           car: next.vehicle.displayName, image: next.task.image.rawValue,
                           color: next.days < 0 ? 0xA8392A : next.days == 0 ? 0x9A6608 : 0x2B4C9B)
    }
}

struct WidgetCard: View {
    @Environment(\.widgetFamily) private var family
    let entry: WidgetEntry

    var body: some View {
        Group {
            if self.family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    self.image.frame(maxHeight: 54)
                    self.labels
                }
            } else {
                HStack {
                    self.labels
                    Spacer()
                    self.image.frame(width: 94, height: 94)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { self.tint }
    }

    private var tint: Color {
        let hex = self.entry.color
        return Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    private var image: some View {
        Image(self.entry.image).resizable().scaledToFit().accessibilityHidden(true)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !self.entry.car.isEmpty { Text(self.entry.car).font(.caption2).lineLimit(1) }
            Text(self.entry.task).font(.headline).lineLimit(2)
            if !self.entry.detail.isEmpty { Text(self.entry.detail).font(.caption2).lineLimit(2) }
        }.foregroundStyle(.white)
    }
}

@main
struct NextServiceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LocalStore.widget, provider: ServiceProvider()) { entry in WidgetCard(entry: entry) }
            .configurationDisplayName(L.t("widget.name"))
            .description(L.t("widget.description"))
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
