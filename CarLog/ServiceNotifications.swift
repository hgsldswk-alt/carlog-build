import Foundation
import UserNotifications

struct ReminderResponse: Sendable {
    let task: UUID
    let action: String
    let revision: String
}

@MainActor
final class ServiceNotifications: NSObject, UNUserNotificationCenterDelegate {
    nonisolated static let complete = "complete"
    nonisolated static let skip = "skip"
    nonisolated static let postpone = "postpone"
    nonisolated static let tomorrow = "tomorrow"
    private let center = UNUserNotificationCenter.current()
    private let category = "carlog.service"
    private var scheduling: Task<Void, Never>?
    nonisolated(unsafe) var handle: (@Sendable (ReminderResponse) async -> Void)?

    func install() {
        self.center.delegate = self
        let actions = [
            UNNotificationAction(identifier: Self.complete, title: L.t("action.complete"), options: .authenticationRequired),
            UNNotificationAction(identifier: Self.skip, title: L.t("action.skip"), options: .authenticationRequired),
            UNNotificationAction(identifier: Self.postpone, title: L.t("action.postpone"), options: .authenticationRequired)
        ]
        self.center.setNotificationCategories([UNNotificationCategory(identifier: self.category, actions: actions, intentIdentifiers: [])])
    }

    func denied() async -> Bool { await self.center.notificationSettings().authorizationStatus == .denied }

    func request() async {
        if await self.center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await self.center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    func schedule(_ garage: Garage, now: Date) {
        self.scheduling?.cancel()
        self.scheduling = Task { [weak self] in
            guard let self else { return }
            let pending = await self.center.pendingNotificationRequests()
            let delivered = await self.center.deliveredNotifications()
            let settings = await self.center.notificationSettings()
            guard !Task.isCancelled else { return }
            let permitted = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
            let candidates = (garage.settings.reminders && permitted) ? self.requests(garage, now: now) : []
            let identifiers = Set(candidates.map(\.identifier))
            let currentItems = Set(DueEngine.items(garage.vehicles, on: now).map { "carlog.\($0.id).\($0.task.reminderKey)." })
            self.center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter {
                $0.hasPrefix("carlog.") && !identifiers.contains($0)
            })
            self.center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter { id in
                id.hasPrefix("carlog.") && (!garage.settings.reminders || !currentItems.contains(where: { id.hasPrefix($0) }))
            })
            let deliveredIDs = Set(delivered.map(\.request.identifier))
            let pendingTimes = Dictionary(uniqueKeysWithValues: pending.map {
                ($0.identifier, $0.content.userInfo["time"] as? TimeInterval ?? 0)
            })
            for request in candidates where !deliveredIDs.contains(request.identifier) {
                if let previous = pendingTimes[request.identifier],
                   let current = request.content.userInfo["time"] as? TimeInterval, previous == current { continue }
                guard !Task.isCancelled else { return }
                try? await self.center.add(request)
            }
        }
    }

    private func requests(_ garage: Garage, now: Date) -> [UNNotificationRequest] {
        var candidates: [(Date, UNNotificationRequest)] = []
        for item in DueEngine.items(garage.vehicles, on: now) {
            guard let due = item.predictedDate else { continue }
            let advanced = ["shaken", "japan12", "inspection", "insurance"].contains(item.task.preset ?? "")
                || [.inspection, .insurance].contains(item.task.image)
            let snooze = item.task.notifyAfter
            for lead in (advanced ? [30, 7, 0] : [0]) {
                var day = Civil.add(-lead, to: due)
                if lead > 0 && (Civil.days(now, day) < 0 || (snooze.map { day < $0 } ?? false)) { continue }
                if let snooze { day = max(day, snooze) }
                let time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
                let content = UNMutableNotificationContent()
                content.title = item.task.label + " · " + item.vehicle.displayName
                content.body = lead > 0 ? L.f("notifications.advance", String(lead)) : item.summary(garage.settings.distance)
                if lead == 0 && item.days > 0 { content.body = L.t("due.today") }
                content.categoryIdentifier = self.category
                content.sound = .default
                content.userInfo = ["task": item.id.uuidString, "revision": item.task.reminderKey, "time": time.timeIntervalSince1970]
                let trigger = time <= now
                    ? UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
                    : UNTimeIntervalNotificationTrigger(timeInterval: time.timeIntervalSince(now), repeats: false)
                let identifier = "carlog.\(item.id).\(item.task.reminderKey).\(lead)"
                candidates.append((max(now, time), UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)))
            }
        }
        return candidates.sorted { $0.0 < $1.0 }.prefix(60).map { $0.1 }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let data = response.notification.request.content.userInfo
        if let raw = data["task"] as? String, let id = UUID(uuidString: raw),
           let revision = data["revision"] as? String {
            await self.handle?(ReminderResponse(task: id, action: response.actionIdentifier, revision: revision))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
