import PhotosUI
import SwiftUI
import UIKit

struct CarEditor: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.dismiss) private var dismiss
    @State var car: Vehicle
    @State private var km = ""
    @State private var usePresets = true
    @State private var photo: PhotosPickerItem?
    @State private var delete = false
    let editing: Bool

    private var units: Distance { self.editing ? self.model.settings.distance : Preferences(region: self.car.region).distance }
    private var parsedKM: Double? { Units.parse(self.km).map(self.units.asKM) }
    private var valid: Bool {
        let name = self.car.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...80).contains(name.count) && (self.km.isEmpty || (self.parsedKM.map(Backup.validMileage) ?? false))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L.t("vehicle.profile")) {
                    self.field("vehicle.name", self.$car.name)
                    self.field("vehicle.make", self.$car.make)
                    self.field("vehicle.model", self.$car.model)
                    self.field("vehicle.year", self.$car.year).keyboardType(.numberPad)
                    self.field("vehicle.plate", self.$car.plate)
                    self.field("vehicle.vin", self.$car.vin).textInputAutocapitalization(.characters)
                    Picker(selection: self.$car.region) {
                        ForEach(Region.allCases) { region in Text(region.label).tag(region) }
                    } label: { Text(L.t("vehicle.region")) }
                    .accessibilityIdentifier("vehicle-region")
                    self.field("vehicle.odometer", self.$km).keyboardType(.decimalPad)
                    Text(self.editing ? L.f("vehicle.estimated", self.units.text(Odometer(self.car, on: self.model.now).today)) : self.units.rawValue)
                        .font(.caption).foregroundStyle(Theme.muted)
                    PhotosPicker(selection: self.$photo, matching: .images) {
                        Label(L.t("vehicle.photo"), systemImage: "photo")
                    }.accessibilityIdentifier("vehicle-photo")
                    if self.car.photo != nil {
                        Button(L.t("action.remove")) { self.car.photo = nil; self.photo = nil }
                            .accessibilityIdentifier("vehicle-remove-photo")
                    }
                }
                Section(L.t("shop.title")) {
                    self.field("vehicle.oil", self.$car.oil)
                    self.field("vehicle.capacity", self.$car.capacity)
                    self.field("vehicle.filter", self.$car.filter)
                    self.field("vehicle.tires", self.$car.tires)
                    self.field("vehicle.pressure", self.$car.pressure)
                    Toggle(isOn: Binding(get: { self.car.insurance != nil }, set: { self.car.insurance = $0 ? self.model.now : nil })) {
                        Text(L.t("vehicle.insurance"))
                    }.accessibilityIdentifier("vehicle-insurance-toggle")
                    if self.car.insurance != nil {
                        DatePicker(selection: Binding(get: { self.car.insurance ?? self.model.now }, set: { self.car.insurance = $0 }), displayedComponents: .date) {
                            Text(L.t("vehicle.insurance"))
                        }.accessibilityIdentifier("vehicle-insurance-date")
                    }
                }
                if !self.editing {
                    Toggle(isOn: self.$usePresets) { Text(L.t("hero.apply")) }.accessibilityIdentifier("vehicle-use-presets")
                    if self.car.region == .japan { Text(L.t("vehicle.japan")).font(.footnote) }
                } else {
                    Button(L.t("vehicle.delete"), role: .destructive) { self.delete = true }.accessibilityIdentifier("vehicle-delete")
                    if self.delete {
                        Text(L.t("vehicle.deleteConfirm")).font(.footnote)
                        Button(L.t("action.delete"), role: .destructive) {
                            self.model.deleteCar(self.car.id)
                            if self.model.car(self.car.id) == nil { self.dismiss() }
                        }.accessibilityIdentifier("vehicle-confirm-delete")
                    }
                }
            }
            .navigationTitle(L.t(self.editing ? "vehicle.edit" : "vehicle.add")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("action.close")) { self.dismiss() }.accessibilityIdentifier("vehicle-close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("action.save")) { self.save() }.disabled(!self.valid).accessibilityIdentifier("vehicle-save")
                }
            }
        }
        .task(id: self.photo) {
            guard let item = self.photo, let bytes = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: bytes), !Task.isCancelled else { return }
            self.car.photo = ImageInput.jpeg(image)
        }
    }

    private func save() {
        self.car.name = self.car.name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.car.make = self.car.make.trimmingCharacters(in: .whitespacesAndNewlines)
        self.car.model = self.car.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if self.model.updateCar(self.car, initialKM: self.parsedKM, templates: !self.editing && self.usePresets) {
            if self.model.car(self.car.id)?.tasks.isEmpty == false { self.model.requestNotifications() }
            self.dismiss()
        }
    }

    private func field(_ key: String, _ text: Binding<String>) -> some View {
        TextField(L.t(key), text: text).accessibilityIdentifier(key.replacingOccurrences(of: ".", with: "-"))
    }
}

struct TaskList: View {
    @EnvironmentObject private var model: CarStore
    let carID: UUID

    var body: some View {
        if let car = self.model.car(self.carID) {
            List {
                Section(L.t("tasks.scheduled")) {
                    ForEach(car.tasks) { task in
                        self.link(task, id: "edit-task-" + task.id.uuidString)
                    }
                    NavigationLink {
                        TaskEditor(carID: self.carID, task: ServiceTask(title: "", lastDate: self.model.now,
                                                                       lastKM: Odometer(car, on: self.model.now).today))
                    } label: { Label(L.t("tasks.custom"), systemImage: "plus") }
                    .accessibilityIdentifier("new-custom-task")
                }
                Section(L.t("tasks.presets")) {
                    ForEach(Preset.available(for: car.region).filter { preset in !car.tasks.contains { $0.preset == preset.id } }) { preset in
                        self.link(preset.task(on: self.model.now, km: Odometer(car, on: self.model.now).today), id: "add-preset-" + preset.id)
                    }
                }
            }.navigationTitle(L.t("tasks.title")).accessibilityIdentifier("task-list")
        }
    }

    private func link(_ task: ServiceTask, id: String) -> some View {
        NavigationLink {
            TaskEditor(carID: self.carID, task: task)
        } label: {
            HStack {
                ArtImage(name: task.image.rawValue).frame(width: 36, height: 36)
                VStack(alignment: .leading) {
                    Text(task.label)
                    if let due = self.model.due.first(where: { $0.id == task.id }) {
                        Text(due.summary(self.model.settings.distance)).font(.caption).foregroundStyle(Theme.muted)
                    }
                }
            }
        }.accessibilityIdentifier(id)
    }
}

struct TaskEditor: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.dismiss) private var dismiss
    let carID: UUID
    @State var task: ServiceTask
    @State private var km = ""
    @State private var months = ""
    @State private var lastKM = ""
    @State private var initialized = false
    @State private var confirmDelete = false

    private var units: Distance { self.model.settings.distance }
    private var distance: Double? { Units.parse(self.km).map(self.units.asKM) }
    private var interval: Int? { Int(self.months) }
    private var anchor: Double? { Units.parse(self.lastKM).map(self.units.asKM) }
    private var valid: Bool {
        !self.task.label.trimmingCharacters(in: .whitespaces).isEmpty
            && (self.km.isEmpty || (self.distance.map { $0 > 0 && Backup.validMileage($0) } ?? false))
            && (self.months.isEmpty || (self.interval.map { (1...1200).contains($0) } ?? false))
            && (!self.km.isEmpty || !self.months.isEmpty || self.task.fixedDate != nil)
            && (self.anchor.map(Backup.validMileage) ?? false)
    }

    var body: some View {
        Form {
            Section(L.t("tasks.interval")) {
                if self.task.preset == nil {
                    TextField(L.t("tasks.name"), text: self.$task.title).accessibilityIdentifier("task-name")
                } else { Text(self.task.label).font(.headline) }
                TextField(L.f("tasks.distance", self.units.rawValue), text: self.$km).keyboardType(.decimalPad)
                    .accessibilityIdentifier("task-distance")
                TextField(L.t("tasks.months"), text: self.$months).keyboardType(.numberPad)
                    .accessibilityIdentifier("task-months")
                DatePicker(selection: self.$task.lastDate, in: ...self.model.now, displayedComponents: .date) {
                    Text(L.t("tasks.lastDate"))
                }.accessibilityIdentifier("task-last-date")
                TextField(L.f("tasks.lastKM", self.units.rawValue), text: self.$lastKM).keyboardType(.decimalPad)
                    .accessibilityIdentifier("task-last-km")
                Toggle(isOn: Binding(get: { self.task.fixedDate != nil }, set: { self.task.fixedDate = $0 ? self.task.upcomingDate ?? self.model.now : nil })) {
                    Text(L.t("tasks.fixed"))
                }.accessibilityIdentifier("task-fixed-toggle")
                if self.task.fixedDate != nil {
                    DatePicker(selection: Binding(get: { self.task.fixedDate ?? self.model.now }, set: { self.task.fixedDate = $0 }), displayedComponents: .date) {
                        Text(L.t("tasks.fixed"))
                    }.accessibilityIdentifier("task-fixed-date")
                }
            }
            Section(L.t("tasks.art")) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        self.artButton(nil)
                        ForEach(Artwork.allCases) { art in self.artButton(art) }
                    }.padding(.vertical, 4)
                }.scrollIndicators(.hidden)
            }
            if self.model.car(self.carID)?.tasks.contains(where: { $0.id == self.task.id }) == true {
                Section(L.t("hero.next")) {
                    if let current = self.model.due.first(where: { $0.id == self.task.id }) {
                        Button(L.t("action.postpone")) { self.model.act(ServiceNotifications.postpone, on: current); self.dismiss() }
                            .accessibilityIdentifier("task-postpone")
                        Button(L.t("action.skip")) { self.model.act(ServiceNotifications.skip, on: current); self.dismiss() }
                            .accessibilityIdentifier("task-skip")
                    }
                    Button(L.t("action.delete"), role: .destructive) { self.confirmDelete = true }.accessibilityIdentifier("task-delete")
                    if self.confirmDelete {
                        Button(L.t("tasks.deleteConfirm"), role: .destructive) { self.remove() }.accessibilityIdentifier("task-confirm-delete")
                    }
                }
            }
        }
        .navigationTitle(L.t("tasks.edit")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L.t("action.save")) { self.save() }.disabled(!self.valid).accessibilityIdentifier("task-save")
            }
        }
        .onAppear {
            guard !self.initialized else { return }
            self.km = self.task.periodKM.map { Units.input(self.units.fromKM($0)) } ?? ""
            self.months = self.task.months.map(String.init) ?? ""
            self.lastKM = Units.input(self.units.fromKM(self.task.lastKM))
            self.initialized = true
        }
    }

    private func artButton(_ art: Artwork?) -> some View {
        let selected = self.task.art == art?.rawValue
        return Button { self.task.art = art?.rawValue } label: {
            VStack {
                if let art { ArtImage(name: art.rawValue).frame(width: 40, height: 40) }
                else { Image(systemName: "sparkles").frame(width: 40, height: 40) }
                Text(art?.label ?? L.t("tasks.autoArt")).font(.caption2).lineLimit(1)
            }.frame(width: 71, height: 64)
                .background(selected ? Theme.paleBlue : Theme.paper, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("task-art-" + (art?.rawValue ?? "auto"))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func save() {
        guard let anchor = self.anchor, self.valid else { return }
        self.task.title = self.task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if self.km != (self.task.periodKM.map { Units.input(self.units.fromKM($0)) } ?? "") { self.task.periodKM = self.distance }
        if self.lastKM != Units.input(self.units.fromKM(self.task.lastKM)) { self.task.lastKM = anchor }
        self.task.months = self.interval
        if self.model.change({ state in
            guard let c = state.garage.vehicles.firstIndex(where: { $0.id == self.carID }) else { return }
            if let t = state.garage.vehicles[c].tasks.firstIndex(where: { $0.id == self.task.id }) {
                let previous = state.garage.vehicles[c].tasks[t]
                if previous.periodKM != self.task.periodKM || previous.months != self.task.months
                    || previous.lastDate != self.task.lastDate || previous.lastKM != self.task.lastKM
                    || previous.fixedDate != self.task.fixedDate {
                    self.task.reminderRevision = UUID()
                    self.task.scheduleDate = nil
                    self.task.scheduleKM = nil
                    self.task.notifyAfter = nil
                    self.task.postponedKM = nil
                }
                state.garage.vehicles[c].tasks[t] = self.task
            } else { state.garage.vehicles[c].tasks.append(self.task) }
            if self.task.preset == "insurance" { state.garage.vehicles[c].insurance = self.task.fixedDate }
        }) { self.model.requestNotifications(); self.dismiss() }
    }

    private func remove() {
        if self.model.change({ state in
            guard let c = state.garage.vehicles.firstIndex(where: { $0.id == self.carID }) else { return }
            state.garage.vehicles[c].tasks.removeAll { $0.id == self.task.id }
            if self.task.preset == "insurance" { state.garage.vehicles[c].insurance = nil }
        }) { self.dismiss() }
    }
}
