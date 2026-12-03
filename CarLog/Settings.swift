import StoreKit
import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension UTType {
    static let carlogBackup = UTType(exportedAs: "com.hgsldswk.carlog.backup", conformingTo: .json)
}

struct BytesDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.carlogBackup, .commaSeparatedText] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw StoreIssue.invalid }
        self.bytes = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: self.bytes) }
}

struct SettingsView: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.openURL) private var openURL
    let open: (Modal) -> Void
    @State private var output: BytesDocument?
    @State private var outputType: UTType = .carlogBackup
    @State private var exporting = false
    @State private var importing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageTitle(title: L.t("tab.settings"))
                self.units
                self.transfers
                self.about
            }.padding(18)
        }
        .fileExporter(isPresented: self.$exporting, document: self.output, contentType: self.outputType,
                      defaultFilename: self.outputType == .carlogBackup ? "CarLog-Backup" : "CarLog") { result in
            self.output = nil
            switch result {
            case .success:
                if self.outputType == .commaSeparatedText { self.model.change { _ = $0.access.consume(.csv) } }
            case .failure: self.model.message = L.t("error.export")
            }
        }
        .fileImporter(isPresented: self.$importing, allowedContentTypes: [.carlogBackup]) { result in
            switch result {
            case .success(let url): self.open(.importBackup(url))
            case .failure: self.model.message = L.t("error.import")
            }
        }
        .screen("settings-screen")
    }

    private var units: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("settings.units")).font(.headline)
            self.picker("settings.distance", \.distance, options: Distance.allCases, label: { $0.rawValue })
            self.picker("settings.volume", \.volume, options: Volume.allCases, label: { $0.label })
            self.picker("settings.economy", \.economy, options: Economy.allCases, label: { $0.label })
            let currencies = Set(Locale.commonISOCurrencyCodes + [self.model.settings.currency]).sorted()
            self.picker("settings.currency", \.currency, options: currencies) { code in
                (Locale.current.localizedString(forCurrencyCode: code) ?? code) + " · " + code
            }
            Divider()
            Toggle(isOn: Binding(get: { self.model.settings.reminders }, set: { enabled in
                if self.model.change({ $0.garage.settings.reminders = enabled }), enabled { self.model.requestNotifications() }
            })) { Text(L.t("notifications.title")) }.accessibilityIdentifier("settings-reminders")
            if self.model.denied {
                VehicleLink(title: L.t("notifications.denied"), icon: "bell.slash", id: "settings-notification-permissions") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { self.openURL(url) }
                }
            }
        }.padding(12).card()
    }

    private var transfers: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.t("settings.transfer")).font(.headline).padding(.vertical, 7)
            VehicleLink(title: L.t("backup.export"), icon: "externaldrive", id: "settings-backup") {
                do {
                    self.output = BytesDocument(try JSONEncoder().encode(Backup(self.model.state.garage)))
                    self.outputType = .carlogBackup
                    self.exporting = true
                } catch { self.model.message = L.t("error.export") }
            }
            Divider()
            VehicleLink(title: L.t("backup.import"), icon: "tray.and.arrow.down", id: "settings-restore") { self.importing = true }
            Divider()
            VehicleLink(title: L.t("code.import"), icon: "key", id: "settings-import-code") { self.open(.code(.receive)) }
            Divider()
            VehicleLink(title: L.t("settings.csv"), icon: "tablecells", id: "settings-csv") {
                if self.model.access.allows(.csv) {
                    self.output = BytesDocument(ReportFiles.csv(self.model.state.garage))
                    self.outputType = .commaSeparatedText
                    self.exporting = true
                } else { self.open(.paywall) }
            }
        }.padding(.horizontal, 12).card()
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !self.model.access.unlocked {
                VehicleLink(title: L.t("purchase.title"), icon: "lock.open", id: "settings-pro") { self.open(.paywall) }
                Divider()
            }
            Label(L.t(self.model.access.unlocked ? "widget.enabled" : "widget.locked"), systemImage: "rectangle.grid.2x2")
                .font(.subheadline).padding(.vertical, 12)
            Divider()
            Button {
                var target = URLComponents()
                target.scheme = "mailto"
                target.path = "2522855586@qq.com"
                target.queryItems = [URLQueryItem(name: "subject", value: "Car Maintenance Log " + Launch.version + " Feedback")]
                if let url = target.url { self.openURL(url) }
            } label: {
                HStack {
                    Image(systemName: "envelope").frame(width: 36, height: 36)
                        .background(Theme.paleBlue, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("settings.feedback")).font(.subheadline.bold())
                        Text("2522855586@qq.com").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                }.frame(minHeight: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("settings-feedback")
            Text(L.f("settings.version", Launch.version)).font(.caption).foregroundStyle(Theme.muted).padding(.bottom, 8)
        }.padding(.horizontal, 12).card()
    }

    private func picker<Value: Hashable>(_ key: String, _ path: WritableKeyPath<Preferences, Value>, options: [Value],
                                          label: @escaping (Value) -> String) -> some View {
        Picker(selection: Binding(get: { self.model.settings[keyPath: path] }, set: { value in
            self.model.change { $0.garage.settings[keyPath: path] = value }
        })) {
            ForEach(options, id: \.self) { value in Text(label(value)).tag(value) }
        } label: { Text(L.t(key)) }.accessibilityIdentifier(key.replacingOccurrences(of: ".", with: "-"))
    }
}

struct BackupImportView: View {
    @EnvironmentObject private var model: CarStore
    @Environment(\.dismiss) private var dismiss
    let url: URL
    @State private var garage: Garage?
    @State private var errorText: String?
    @State private var paywall = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let garage = self.garage {
                        Text(L.f("backup.summary", String(garage.vehicles.count), String(garage.vehicles.reduce(0) { $0 + $1.records.count })))
                            .font(.headline)
                        Text(L.t("backup.replace")).font(.subheadline).foregroundStyle(Theme.muted)
                        Primary(title: L.t("backup.apply"), id: "backup-confirm", symbol: "arrow.down.doc") {
                            if garage.vehicles.count > 1 && !self.model.access.unlocked { self.paywall = true }
                            else if self.model.change({ $0.garage = garage }) {
                                self.model.requestNotifications()
                                self.dismiss()
                            }
                        }
                    } else if let errorText = self.errorText { Text(errorText) }
                    else { ProgressView() }
                }.padding(18)
            }.navigationTitle(L.t("backup.import"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("action.close")) { self.dismiss() }.accessibilityIdentifier("backup-close")
                    }
                }
                .navigationDestination(isPresented: self.$paywall) { PurchaseContent() }
        }.task {
            do {
                let url = self.url
                self.garage = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let values = try url.resourceValues(forKeys: [.isRegularFileKey])
                    guard values.isRegularFile == true else { throw StoreIssue.invalid }
                    return try Backup.read(Data(contentsOf: url, options: .mappedIfSafe))
                }.value
            } catch { self.errorText = L.t("error.import") }
        }
    }
}

struct Paywall: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PurchaseContent(close: { self.dismiss() }).screen("paywall-screen")
    }
}

struct PurchaseContent: View {
    @EnvironmentObject private var model: CarStore
    var close: (() -> Void)?
    private let features = [("vehicle", "car.2"), ("pdf", "doc.richtext"), ("photos", "camera"),
                            ("charts", "chart.bar.xaxis"), ("csv", "tablecells"), ("widget", "rectangle.grid.2x2"),
                            ("scan", "viewfinder")]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                PageTitle(title: L.t("purchase.title"), symbol: self.close == nil ? nil : "xmark",
                          actionLabel: L.t("action.close"), actionID: "paywall-close", action: self.close)
                VStack(spacing: 8) {
                    ArtImage(name: "tools").frame(width: 105, height: 105)
                    Text(L.t("purchase.pitch")).font(.title3.bold()).multilineTextAlignment(.center)
                }.foregroundStyle(.white).frame(maxWidth: .infinity).padding(14)
                    .background(LinearGradient(colors: [Theme.blue, Theme.blueLight], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(self.features, id: \.0) { feature in
                        Label(L.t("purchase.feature." + feature.0), systemImage: feature.1)
                            .font(.subheadline)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).card()
                Text(L.t("purchase.free")).font(.footnote).foregroundStyle(Theme.muted)
                if self.model.access.unlocked {
                    Text(L.t("purchase.restored")).font(.headline)
                } else {
                    Primary(title: L.f("purchase.buy", self.model.storeProduct?.displayPrice ?? (Launch.testing ? "US$3.99" : "")),
                            id: "paywall-buy") { Task { await self.model.buy() } }
                        .disabled(self.model.buying)
                    Button {
                        Task { await self.model.restore() }
                    } label: {
                        Text(L.t("purchase.restore")).font(.footnote.bold())
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(self.model.buying).accessibilityIdentifier("paywall-restore")
                }
                if let message = self.model.message { Text(message).font(.footnote).foregroundStyle(Theme.muted) }
            }.padding(18)
        }.background(Theme.paper.ignoresSafeArea()).task { await self.model.loadProduct() }
    }
}
