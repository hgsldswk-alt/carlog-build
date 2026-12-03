import CoreImage.CIFilterBuiltins
import PDFKit
import SwiftUI
import UIKit

struct ReportPacket {
    let data: Data
    let url: URL
}

enum ReportFiles {
    static let page = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)

    static func temp(_ data: Data, name: String) throws -> URL {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("CarLogExports", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let now = Int(Date.now.timeIntervalSince1970)
        for path in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? [] {
            if let stamp = path.lastPathComponent.split(separator: "-").first.flatMap({ Int($0) }), now - stamp > 86_400 {
                try? FileManager.default.removeItem(at: path)
            }
        }
        let directory = temp.appendingPathComponent(String(now) + "-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    @MainActor
    static func qr(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let scaled = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    @MainActor
    static func pdf(car: Vehicle, prefs: Preferences, date: Date) -> Data {
        let rows = car.timeline.filter { !$0.isFuel }
        let qr = Self.qr(Launch.storeURL)
        let code = try? vehicleCode(car, tasks: car.tasks)
        let font = UIFont.systemFont(ofSize: 11)
        let sub = UIFont.systemFont(ofSize: 10)
        let blue = UIColor(rgb: 0x2B4C9B)
        let muted = UIColor(rgb: 0x505662)
        let margin: CGFloat = 34
        let width = page.width - 2 * margin
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: L.t("report.title"), kCGPDFContextCreator as String: "Car Maintenance Log"]
        let renderer = UIGraphicsPDFRenderer(bounds: Self.page, format: format)
        return renderer.pdfData { context in
            var y: CGFloat = 0
            var pageNumber = 0
            func text(_ value: String, _ x: CGFloat, _ cursor: CGFloat, _ w: CGFloat, _ h: CGFloat,
                      _ font: UIFont, _ color: UIColor = .black) {
                (value as NSString).draw(with: CGRect(x: x, y: cursor, width: w, height: h),
                                         options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                         attributes: [.font: font, .foregroundColor: color], context: nil)
            }
            func start() {
                context.beginPage()
                pageNumber += 1
                text(L.f("report.heading", car.displayName), margin, margin, width, 42, .boldSystemFont(ofSize: 20), blue)
                let profile = [car.vin.isEmpty ? "" : "VIN " + car.vin, car.year,
                               prefs.distance.text(Odometer(car, on: date).today), L.f("report.count", String(rows.count))]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                text(profile, margin, margin + 42, width, 30, sub, muted)
                text(String(pageNumber), page.width - margin - 30, page.height - 28, 30, 16, sub, muted)
                y = margin + 77
            }
            start()
            for row in rows {
                let title = row.title(prefs.volume)
                let note = [row.note, row.receiptLocation.isEmpty ? "" : L.f("record.receiptAt", row.receiptLocation)]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                let photoHeight: CGFloat = row.photos.isEmpty ? 0 : 48
                let titleHeight = max(16, min(75, (title as NSString).boundingRect(
                    with: CGSize(width: 325, height: 500), options: .usesLineFragmentOrigin,
                    attributes: [.font: font], context: nil).height.rounded(.up) + 3))
                let noteHeight: CGFloat = note.isEmpty ? 0 : min(128, (note as NSString).boundingRect(
                    with: CGSize(width: 325, height: 500), options: .usesLineFragmentOrigin,
                    attributes: [.font: sub], context: nil).height.rounded(.up) + 3)
                let height = max(35, titleHeight + noteHeight + photoHeight + 11)
                if y + height > page.height - 45 { start() }
                text(Civil.text(row.date), margin, y, 107, 27, sub)
                text(prefs.distance.text(row.km), margin, y + 24, 107, 18, sub, muted)
                text(title, margin + 112, y, 325, titleHeight, font)
                if !note.isEmpty { text(note, margin + 112, y + titleHeight, 325, noteHeight, sub, muted) }
                if let amount = row.amount {
                    text(prefs.money(amount), margin + 437, y, width - 437, 24, .boldSystemFont(ofSize: 11))
                }
                for (index, bytes) in row.photos.prefix(4).enumerated() {
                    guard let image = UIImage(data: bytes), image.size.width > 0, image.size.height > 0 else { continue }
                    let scale = min(42 / image.size.width, 42 / image.size.height)
                    image.draw(in: CGRect(x: margin + 112 + CGFloat(index) * 48, y: y + titleHeight + noteHeight + 3,
                                          width: image.size.width * scale, height: image.size.height * scale))
                }
                y += height
                context.cgContext.setStrokeColor(UIColor(rgb: 0xDDDAD1).cgColor)
                context.cgContext.setLineWidth(0.5)
                context.cgContext.move(to: CGPoint(x: margin, y: y))
                context.cgContext.addLine(to: CGPoint(x: page.width - margin, y: y))
                context.cgContext.strokePath()
                y += 6
            }
            if rows.isEmpty { text(L.t("history.empty"), margin, y, width, 24, font, muted); y += 33 }
            if code != nil || qr != nil {
                if y + 96 > page.height - 40 { start() }
                y += 7
                var x = margin
                if let qr {
                    context.cgContext.interpolationQuality = .none
                    qr.draw(in: CGRect(x: margin, y: y, width: 55, height: 55))
                    x += 65
                }
                if let url = Launch.storeURL {
                    context.setURL(url, for: CGRect(x: x, y: y, width: width - (x - margin), height: 17))
                    text(url.absoluteString, x, y, width - (x - margin), 17, sub, blue)
                    y += 20
                }
                if let code {
                    text(L.t("code.limits"), x, y, width - (x - margin), 26, sub, muted)
                    let lines = stride(from: 0, to: code.count, by: 60).map { offset in
                        String(code.dropFirst(offset).prefix(60))
                    }
                    text(lines.joined(separator: "\n"), x, y + 27, width - (x - margin), 53,
                         .monospacedSystemFont(ofSize: 8, weight: .medium), blue)
                }
            }
        }
    }

    static func vehicleCode(_ car: Vehicle, tasks: [ServiceTask]) throws -> String {
        let modelName = VehicleCode.clean([car.make, car.model].filter { !$0.isEmpty }.joined(separator: " "))
        guard !modelName.isEmpty else { throw StoreIssue.invalid }
        return try VehicleCode(model: modelName, tasks: tasks).encode()
    }

    static func csv(_ garage: Garage) -> Data {
        var lines = ["vehicle,date,odometer_km,service,fuel_liters,amount,currency,note,receipt_location"]
        for car in garage.vehicles {
            for row in car.timeline {
                let cells = [car.displayName, row.date.ISO8601Format(), String(row.km), row.items.map(\.label).joined(separator: " + "),
                             row.liters.map { String($0) } ?? "", row.amount.map { String($0) } ?? "",
                             garage.settings.currency, row.note, row.receiptLocation]
                lines.append(cells.map(Self.csvCell).joined(separator: ","))
            }
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func csvCell(_ value: String) -> String {
        var safe = value
        let trimmed = safe.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.first, "=+-@".contains(first) { safe = "'" + safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

struct ReportView: View {
    @EnvironmentObject private var model: CarStore
    let packet: ReportPacket
    let back: () -> Void
    let cover: () -> Void
    let showCode: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                PageTitle(title: L.t("report.title"), symbol: "xmark", actionLabel: L.t("action.close"),
                          actionID: "report-close", action: self.back)
                PDFPreview(data: self.packet.data).frame(minHeight: 350, idealHeight: 480)
                    .frame(height: 440).card(6).accessibilityIdentifier("report-pdf")
                HStack(spacing: 8) {
                    Primary(title: L.t("report.print"), id: "report-print", secondary: true) { self.printDocument() }
                    ShareLink(item: self.packet.url) {
                        Text(L.t("report.share")).font(.subheadline.bold()).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.blue, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                    }.accessibilityIdentifier("report-share")
                }
                HStack {
                    Primary(title: L.t("code.create"), id: "report-code", secondary: true, action: self.showCode)
                    Primary(title: L.t("share.report"), id: "report-cover", secondary: true, action: self.cover)
                }
                Text(L.t("code.limits")).font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }.padding(18)
        }.screen("report-screen")
    }

    private func printDocument() {
        guard UIPrintInteractionController.isPrintingAvailable else { self.model.message = L.t("error.print"); return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = L.t("report.title")
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = self.packet.data
        controller.present(animated: true, completionHandler: nil)
    }
}

private struct PDFPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePage
        view.displayDirection = .horizontal
        view.usePageViewController(true, withViewOptions: nil)
        view.backgroundColor = .white
        view.document = PDFDocument(data: self.data)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
