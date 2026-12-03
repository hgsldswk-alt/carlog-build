import SwiftUI
import UIKit

enum BackupIntent {
    case create(UUID), receive
}

struct CodeView: View {
    @EnvironmentObject private var store: CarStore
    @Environment(\.dismiss) private var dismiss
    let intent: BackupIntent
    @State private var raw = ""
    @State private var pending: VehicleCode?
    @State private var failure: String?
    @State private var modelName = ""
    @State private var included = Set<UUID>()
    @State private var paywall = false
    @State private var currentMileage = ""
    @State private var importRegion: Region = .current

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch self.intent {
                    case .create(let id):
                        if let car = self.store.car(id) { self.generator(car) }
                    case .receive:
                        self.importer
                    }
                    if let failure = self.failure { Text(failure).font(.footnote).foregroundStyle(Theme.brick) }
                }.padding(18)
            }.background(Theme.paper)
                .navigationTitle(L.t(self.isReceiving ? "code.import" : "code.create")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("action.close")) { self.dismiss() }.accessibilityIdentifier("code-close")
                    }
                }.navigationDestination(isPresented: self.$paywall) { PurchaseContent() }
        }
        .screen("code-screen")
    }

    private var isReceiving: Bool {
        if case .receive = self.intent { return true }
        return false
    }

    private func generator(_ car: Vehicle) -> some View {
        let model = VehicleCode.clean(self.modelName)
        let items = car.tasks.filter { self.included.contains($0.id) }
        let code = Result { try VehicleCode(model: model, tasks: items).encode() }
        return VStack(alignment: .leading, spacing: 10) {
            Text(L.t("code.limits")).font(.subheadline).foregroundStyle(Theme.muted)
            TextField(L.t("code.model"), text: self.$modelName).textFieldStyle(.roundedBorder).accessibilityIdentifier("code-model")
            if case .success(let text) = code {
                Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).card()
                    .accessibilityIdentifier("code-output")
                HStack(spacing: 8) {
                    Primary(title: L.t("action.copy"), id: "code-copy", symbol: "doc.on.doc") { UIPasteboard.general.string = text }
                    ShareLink(item: text) {
                        Text(L.t("action.share")).font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 52).background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }.accessibilityIdentifier("code-share")
                }
            } else if !model.isEmpty {
                Text(L.t("code.reduce")).font(.footnote).foregroundStyle(Theme.brick)
            }
            ForEach(car.tasks) { task in
                Toggle(isOn: Binding(get: { self.included.contains(task.id) }, set: { selected in
                    if selected { self.included.insert(task.id) } else { self.included.remove(task.id) }
                })) {
                    Text(task.label)
                }.accessibilityIdentifier("code-item-" + task.id.uuidString)
            }
        }.onAppear {
            self.modelName = [car.make, car.model].filter { !$0.isEmpty }.joined(separator: " ")
            self.included = Set(car.tasks.filter { $0.periodKM != nil || $0.months != nil }.map(\.id))
        }
    }

    private var importer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("code.limits")).font(.subheadline).foregroundStyle(Theme.muted)
            TextField("CAR1:", text: Binding(get: { self.raw }, set: { self.raw = $0; self.pending = nil; self.failure = nil }), axis: .vertical)
                .autocorrectionDisabled().textInputAutocapitalization(.never).lineLimit(3)
                .padding(10).card().accessibilityIdentifier("code-text")
            HStack(spacing: 8) {
                Primary(title: L.t("action.paste"), id: "code-paste", secondary: true) {
                    if let value = UIPasteboard.general.string {
                        self.raw = value
                        self.preview(value)
                    }
                }
                Primary(title: L.t("action.preview"), id: "code-preview") { self.preview(self.raw) }
                    .disabled(self.raw.isEmpty)
            }
            if let code = self.pending {
                VStack(alignment: .leading, spacing: 8) {
                    Text(code.model).font(.headline)
                    Picker(selection: self.$importRegion) {
                        ForEach(Region.allCases) { region in Text(region.label).tag(region) }
                    } label: { Text(L.t("vehicle.region")) }.accessibilityIdentifier("code-region")
                    ForEach(code.tasks) { task in
                        let units = Preferences(region: self.importRegion).distance
                        let cycles = [task.periodKM.map(units.text), task.months.map { L.f("code.months", String($0)) }].compactMap { $0 }
                        Label(task.label + " · " + cycles.joined(separator: " / "), systemImage: "checkmark")
                            .font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).card().screen("code-summary")
                TextField(L.f("tasks.lastKM", Preferences(region: self.importRegion).distance.rawValue), text: self.$currentMileage)
                    .keyboardType(.decimalPad).textFieldStyle(.roundedBorder).accessibilityIdentifier("code-mileage")
                Primary(title: L.t("code.add"), id: "code-apply") { self.add(code) }
            }
        }
    }

    private func preview(_ value: String) {
        do {
            let code = try VehicleCode.decode(value, on: self.store.now)
            self.importRegion = code.suggestedRegion
            self.pending = code
            self.failure = nil
        }
        catch { self.pending = nil; self.failure = L.t("code.invalid") }
    }

    private func add(_ code: VehicleCode) {
        guard self.store.access.canAdd(vehicleCount: self.store.cars.count) else { self.paywall = true; return }
        let units = Preferences(region: self.importRegion).distance
        let km = self.currentMileage.isEmpty ? 0 : Units.parse(self.currentMileage).map(units.asKM)
        guard let km, Backup.validMileage(km) else { self.failure = L.t("code.invalidMileage"); return }
        var car = Vehicle(name: "", region: self.importRegion, model: code.model)
        car.tasks = code.tasks.map { task in
            var item = task
            item.lastKM = km
            return item
        }
        if self.store.updateCar(car, initialKM: km) {
            if !car.tasks.isEmpty { self.store.requestNotifications() }
            self.dismiss()
        }
    }
}

enum ShareKind {
    case annual, report, milestone(Milestone)

    var title: String {
        switch self {
        case .annual: return L.t("share.annual")
        case .report: return L.t("share.report")
        case .milestone(let milestone): return L.t("milestone." + milestone.rawValue)
        }
    }

    var art: String {
        switch self {
        case .annual: return "tools"
        case .report: return "emptyManual"
        case .milestone: return "allgood"
        }
    }
}

struct SharePreview: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.dismiss) private var dismiss
    let car: Vehicle
    let kind: ShareKind
    let prefs: Preferences
    @State private var export: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                PageTitle(title: self.kind.title, symbol: "xmark", actionLabel: L.t("action.close"),
                          actionID: "share-close") { self.finish() }
                self.visual
                if let export = self.export {
                    ShareLink(item: export, message: Text("#CarMaintenanceLog")) {
                        Label(L.t("action.share"), systemImage: "square.and.arrow.up")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52).background(Theme.blue, in: RoundedRectangle(cornerRadius: 16))
                            .contentShape(Rectangle())
                    }.accessibilityIdentifier("share-send")
                } else {
                    Primary(title: L.t("action.retry"), id: "share-render", symbol: "arrow.clockwise") { self.makeImage() }
                }
            }.padding(18)
        }.background(Theme.paper.ignoresSafeArea()).task { self.makeImage() }
    }

    private var visual: some View {
        let costs = Spending.thisYear(self.car, now: self.model.now)
        return VStack(alignment: .leading, spacing: 11) {
            ArtImage(name: self.kind.art).frame(width: 124, height: 124)
                .frame(maxWidth: .infinity)
            Text(self.kind.title).font(.title2.bold())
            switch self.kind {
            case .annual:
                Text(self.prefs.money(costs.maintenance)).font(.system(size: 34, weight: .bold, design: .rounded))
                Text(String(Calendar.current.component(.year, from: self.model.now))).font(.footnote)
            case .report:
                Text(self.car.displayName).font(.headline)
                Text(L.f("report.count", String(self.car.records.filter { !$0.isFuel }.count))).font(.subheadline)
            case .milestone:
                Text(L.t("share.milestone")).font(.subheadline)
            }
            HStack {
                Text("#CarMaintenanceLog").font(.footnote.bold())
                Spacer()
                if let image = ReportFiles.qr(Launch.storeURL) {
                    Image(uiImage: image).interpolation(.none).resizable().frame(width: 50, height: 50)
                        .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 4))
                        .accessibilityLabel(L.t("share.qr"))
                }
            }
        }.foregroundStyle(.white).padding(20)
            .background(LinearGradient(colors: [Theme.blue, Theme.blueLight], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.yellow.opacity(0.6), lineWidth: 2) }
    }

    private func makeImage() {
        guard self.export == nil else { return }
        let renderer = ImageRenderer(content: self.visual.frame(width: 400).padding(16)
            .background(Color(rgb: 0xF5F3EE)))
        renderer.scale = 3
        if let data = renderer.uiImage?.pngData() {
            self.export = try? ReportFiles.temp(data, name: "CarMaintenanceLog.png")
        }
    }

    private func finish() {
        if case .milestone(let milestone) = self.kind {
            self.model.change { $0.access.queuedMilestones.removeAll { $0 == milestone } }
        }
        self.dismiss()
    }
}
