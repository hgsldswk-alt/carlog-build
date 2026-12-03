import PhotosUI
import SwiftUI
import UIKit

private enum CaptureMode: String, Identifiable {
    case receipt, odometer
    var id: Self { self }
}

struct LogForm: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.dismiss) private var dismiss
    let request: LogRequest
    @State private var carID: UUID
    @State private var fuel: Bool
    @State private var picked: Set<String>
    @State private var more = false
    @State private var km = ""
    @State private var cost = ""
    @State private var volume = ""
    @State private var fullTank = true
    @State private var note = ""
    @State private var receiptLocation = ""
    @State private var repair = ""
    @State private var photos: [Data] = []
    @State private var library: PhotosPickerItem?
    @State private var dashPhoto: PhotosPickerItem?
    @State private var camera: CaptureMode?
    @State private var paywall = false
    @State private var scanning = false
    @State private var choices: [ScanValue] = []
    @State private var date = Date.now
    @State private var initialized = false
    @State private var message: String?

    init(car: Vehicle, request: LogRequest) {
        self.request = request
        _carID = State(initialValue: car.id)
        _fuel = State(initialValue: request.fuel)
        _picked = State(initialValue: request.preselect.map { Set([$0.uuidString]) } ?? [])
    }

    private var units: Preferences { self.model.settings }
    private var mileage: Double? { Units.parse(self.km).map(self.units.distance.asKM) }
    private var liters: Double? { Units.parse(self.volume).map { $0 * self.units.volume.liters } }
    private var services: [ServiceTask] {
        guard let car = self.model.car(self.carID) else { return [] }
        let all = Preset.available(for: car.region)
        let existing = Set(car.tasks.compactMap(\.preset))
        let available = all.filter { !existing.contains($0.id) }.map { $0.task(on: self.date, km: self.mileage ?? 0) }
        let allTasks = car.tasks + available
        return Array(all.prefix(7)).compactMap { preset in allTasks.first { $0.preset == preset.id } }
            + allTasks.filter { task in !all.prefix(7).contains { task.preset == $0.id } }
    }
    private func key(_ task: ServiceTask) -> String {
        (self.model.car(self.carID)?.tasks.contains(where: { $0.id == task.id }) == true)
            ? task.id.uuidString : (task.preset ?? task.id.uuidString)
    }
    private var canSave: Bool {
        (self.mileage.map(Backup.validMileage) ?? false)
            && (self.cost.isEmpty || (Units.parse(self.cost).map { $0 <= 1_000_000_000 } ?? false))
            && (self.fuel ? (self.liters.map { $0 > 0 && $0 <= 100_000 } ?? false) : (!self.picked.isEmpty || !self.repairName.isEmpty))
            && !self.scanning
    }

    private var repairName: String { self.repair.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if self.model.cars.count > 1 {
                        Picker(selection: self.$carID) {
                            ForEach(self.model.cars) { vehicle in Text(vehicle.displayName).tag(vehicle.id) }
                        } label: { Text(L.t("vehicle.single")) }.accessibilityIdentifier("log-vehicle")
                    }
                    self.modeButtons
                    if !self.fuel {
                        self.chips
                        if self.more {
                            TextField(L.t("log.customRepair"), text: self.$repair).textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("log-custom-repair")
                        }
                    }
                    self.numberField("vehicle.odometer", value: self.$km, trailing: self.units.distance.rawValue, id: "log-mileage", hint: L.t("log.estimated"))
                    if self.fuel {
                        self.numberField("log.volume", value: self.$volume, trailing: self.units.volume.label, id: "log-volume")
                        Toggle(isOn: self.$fullTank) { Text(L.t("log.fullTank")) }
                            .padding(.horizontal, 14).frame(minHeight: 44).accessibilityIdentifier("log-full-tank")
                    }
                    self.numberField("log.cost", value: self.$cost, trailing: self.units.currency, id: "log-cost")
                    self.receipt
                    self.scanSection
                    if let message = self.message { Text(message).font(.footnote).foregroundStyle(Theme.muted) }
                    Primary(title: L.t("action.save"), id: "log-save") { self.save() }
                        .disabled(!self.canSave).opacity(self.canSave ? 1 : 0.58)
                    if !self.fuel {
                        Text(L.t("log.resetHint")).font(.caption).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    }
                    DisclosureGroup(L.t("log.details")) {
                        DatePicker(selection: self.$date, in: ...self.model.now, displayedComponents: .date) {
                            Text(L.t("log.date"))
                        }.accessibilityIdentifier("log-date").padding(.vertical, 6)
                        TextField(L.t("log.note"), text: self.$note, axis: .vertical)
                            .lineLimit(2...5).padding(10).background(Theme.paper, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityIdentifier("log-note")
                    }.font(.subheadline).accessibilityIdentifier("log-more-details")
                }.padding(18)
            }.background(Theme.card).scrollDismissesKeyboard(.interactively)
                .navigationTitle(L.t("action.log")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("action.close")) { self.dismiss() }.accessibilityIdentifier("log-close")
                    }
                }
                .navigationDestination(isPresented: self.$paywall) { PurchaseContent() }
        }.screen("log-screen")
            .onAppear {
                guard !self.initialized else { return }
                self.date = self.model.now
                self.fillMileage()
                if let id = self.request.preselect, !self.services.prefix(7).contains(where: { $0.id == id }) { self.more = true }
                self.initialized = true
            }
            .onChange(of: self.carID) { _, _ in self.picked = []; self.choices = []; self.fillMileage() }
            .task(id: self.library) {
                guard let item = self.library, self.model.access.unlocked,
                      let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data), !Task.isCancelled else { return }
                if let photo = ImageInput.jpeg(image), self.photos.count < 4 { self.photos.append(photo) }
            }
            .task(id: self.dashPhoto) {
                guard let item = self.dashPhoto, let data = try? await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data), !Task.isCancelled else { return }
                await self.scan(image)
            }
            .fullScreenCover(item: self.$camera) { mode in
                CameraPicker { image in
                    self.camera = nil
                    guard let image else { return }
                    if mode == .receipt {
                        if let bytes = ImageInput.jpeg(image), self.photos.count < 4 { self.photos.append(bytes) }
                    } else { Task { await self.scan(image) } }
                }.ignoresSafeArea()
            }
    }

    private var modeButtons: some View {
        HStack(spacing: 8) {
            ForEach([false, true], id: \.self) { fuel in
                Button { self.fuel = fuel } label: {
                    Text(L.t(fuel ? "tab.fuel" : "log.service")).font(.subheadline.bold())
                        .padding(.horizontal, 13).frame(minHeight: 44)
                        .background(self.fuel == fuel ? Theme.paleBlue : Theme.paper, in: Capsule())
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier(fuel ? "log-mode-fuel" : "log-mode-service")
                    .accessibilityAddTraits(self.fuel == fuel ? .isSelected : [])
            }
        }
    }

    private var chips: some View {
        let tasks = self.services
        let visible = self.more ? tasks : Array(tasks.prefix(7))
        return FlowChips(spacing: 7) {
            ForEach(visible, id: \.chipKey) { task in
                let key = self.key(task)
                let selected = self.picked.contains(key)
                Button {
                    if selected { self.picked.remove(key) } else { self.picked.insert(key) }
                } label: {
                    HStack(spacing: 5) {
                        ArtImage(name: task.image.rawValue).frame(width: 24, height: 24)
                        Text(task.label).font(.footnote.bold())
                    }.padding(.horizontal, 9).frame(minHeight: 44)
                        .background(selected ? Theme.paleBlue : Theme.card, in: Capsule())
                        .overlay { Capsule().strokeBorder(selected ? Theme.blue : Theme.line, lineWidth: 1) }
                        .contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("log-task-" + (task.preset ?? key))
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if tasks.count > 7 {
                Button { self.more.toggle() } label: {
                    Text(self.more ? L.t("action.less") : L.f("log.more", String(tasks.count - 7)))
                        .font(.footnote.bold()).padding(.horizontal, 10).frame(minHeight: 44)
                        .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }.contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("log-show-more")
            }
        }.padding(.bottom, 4)
    }

    private func numberField(_ title: String, value: Binding<String>, trailing: String, id: String, hint: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(L.t(title)).font(.subheadline)
            Spacer(minLength: 2)
            TextField(L.t("log.optional"), text: value)
                .font(.system(size: 17, weight: .bold, design: .rounded)).multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad).accessibilityLabel(L.t(title)).accessibilityIdentifier(id)
            VStack(alignment: .trailing, spacing: 2) {
                Text(trailing).font(.caption)
                if let hint { Text(hint).font(.caption2) }
            }.foregroundStyle(Theme.muted)
        }.padding(.horizontal, 14).frame(minHeight: 49).background(Theme.paper, in: RoundedRectangle(cornerRadius: 14))
    }

    private var receipt: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(L.t("log.receipt")).font(.subheadline)
                Spacer()
                Button {
                    if self.model.access.unlocked { self.take(.receipt) } else { self.paywall = true }
                } label: {
                    Label(L.t("action.camera"), systemImage: "camera").font(.footnote.weight(.semibold))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("log-receipt-camera")
                if self.model.access.unlocked {
                    PhotosPicker(selection: self.$library, matching: .images) {
                        Image(systemName: "photo").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(L.t("action.photoLibrary")).accessibilityIdentifier("log-receipt-library")
                }
            }
            TextField(L.t("log.receiptLocation"), text: self.$receiptLocation)
                .font(.subheadline).accessibilityIdentifier("log-receipt-location").padding(.bottom, 9)
            if !self.photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(self.photos.indices, id: \.self) { index in
                            if let image = UIImage(data: self.photos[index]) {
                                Button { self.photos.remove(at: index) } label: {
                                    Image(uiImage: image).resizable().scaledToFill().frame(width: 60, height: 56)
                                        .clipped().contentShape(Rectangle()).overlay(alignment: .topTrailing) {
                                            Image(systemName: "xmark.circle.fill").foregroundStyle(.white)
                                        }
                                }.buttonStyle(.plain).accessibilityLabel(L.t("action.remove"))
                                    .accessibilityIdentifier("log-remove-photo-\(index)")
                            }
                        }
                    }
                }.padding(.bottom, 6)
            }
        }.padding(.horizontal, 14).background(Theme.paper, in: RoundedRectangle(cornerRadius: 14))
    }

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button {
                    if self.model.access.allows(.scan) { self.take(.odometer) } else { self.paywall = true }
                } label: {
                    Label(L.t("log.scan"), systemImage: "camera").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.accessibilityIdentifier("log-scan-camera")
                Spacer(minLength: 3)
                if self.model.access.allows(.scan) {
                    PhotosPicker(selection: self.$dashPhoto, matching: .images) {
                        Image(systemName: "photo").frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(L.t("action.photoLibrary")).accessibilityIdentifier("log-scan-library")
                }
                if self.scanning { ProgressView() }
            }
            if !self.model.access.unlocked && self.model.access.allows(.scan) && self.choices.isEmpty {
                Text(L.t("purchase.one")).font(.caption).foregroundStyle(Theme.muted).padding(.bottom, 7)
            }
            if !self.choices.isEmpty {
                Text(L.t("log.scanConfirm")).font(.footnote).foregroundStyle(Theme.muted)
                FlowChips(spacing: 7) {
                    ForEach(self.choices, id: \.self) { value in
                        Button { self.confirm(value) } label: {
                            let unit = value.unit ?? self.units.distance
                            Text(unit.text(unit.asKM(value.number)))
                                .font(.footnote.bold()).padding(.horizontal, 8).frame(minHeight: 44)
                                .background(Theme.paleBlue, in: Capsule()).contentShape(Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("log-confirm-scan-" + String(value.number))
                    }
                }.padding(.bottom, 8)
            }
        }.padding(.horizontal, 14).background(Theme.paper, in: RoundedRectangle(cornerRadius: 14))
    }

    private func take(_ mode: CaptureMode) {
        Task {
            if await ImageInput.authorizeCamera() { self.camera = mode }
            else { self.message = L.t("error.camera") }
        }
    }

    private func scan(_ image: UIImage) async {
        guard !self.scanning, let bytes = ImageInput.jpeg(image), self.model.access.allows(.scan) else { return }
        self.scanning = true
        defer { self.scanning = false }
        self.message = nil
        let car = self.carID
        let recognized = await ImageInput.recognize(bytes)
        guard !Task.isCancelled, car == self.carID else { return }
        self.choices = recognized
        if self.choices.isEmpty { self.message = L.t("log.scanFailed") }
    }

    private func confirm(_ value: ScanValue) {
        guard self.model.access.allows(.scan), self.model.change({ _ = $0.access.consume(.scan) }) else { return }
        let reading = (value.unit ?? self.units.distance).asKM(value.number)
        self.km = Units.input(self.units.distance.fromKM(reading))
        self.choices = []
        self.message = nil
    }

    private func fillMileage() {
        if let car = self.model.car(self.carID) {
            self.km = Units.input(self.units.distance.fromKM(Odometer(car, on: self.model.now).today))
        }
    }

    private func save() {
        guard self.canSave, let km = self.mileage else { return }
        var entry = LogEntry(date: self.date, km: km, amount: Units.parse(self.cost),
                             note: self.note, receiptLocation: self.receiptLocation, photos: self.photos)
        if self.fuel {
            entry.liters = self.liters
            entry.fullTank = self.fullTank
        } else {
            entry.items = self.services.filter { self.picked.contains(self.key($0)) }.map(ServiceEvent.init)
            if !self.repairName.isEmpty {
                let repair = ServiceTask(title: self.repairName, lastDate: self.date, lastKM: km)
                entry.items.append(ServiceEvent(repair))
            }
            guard !entry.items.isEmpty else { return }
        }
        if self.model.log(entry, for: self.carID) { self.dismiss() }
    }
}

private extension ServiceTask {
    var chipKey: String { preset ?? id.uuidString }
}

struct FlowChips: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        self.layout(width: proposal.width ?? 350, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = self.layout(width: bounds.width, subviews: subviews)
        for (index, view) in subviews.enumerated() {
            let point = result.points[index]
            view.place(at: CGPoint(x: bounds.minX + point.minX, y: bounds.minY + point.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(width: point.width, height: point.height))
        }
    }

    private func layout(width: CGFloat, subviews: Subviews) -> (size: CGSize, points: [CGRect]) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        var points = [CGRect]()
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            let size = ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width { x = 0; y += row + self.spacing; row = 0 }
            points.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + self.spacing
            row = max(row, size.height)
        }
        return (CGSize(width: width, height: y + row), points)
    }
}
