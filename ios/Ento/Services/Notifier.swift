import Foundation
import UserNotifications
import EntoCore

/// Local notifications for quantity alerts and date reminders addressed to this user.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()

    func start() { center.delegate = self }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// Announces alerts that started firing since the last check. Returns the
    /// ids that are firing now, to remember for next time.
    func announce(_ triggered: [InventoryData.TriggeredAlert], alreadyNotified: Set<String>) -> Set<String> {
        for alert in triggered where !alreadyNotified.contains(alert.id) {
            let content = UNMutableNotificationContent()
            content.title = alert.alert.condition.title
            content.body = alert.message
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            center.add(UNNotificationRequest(identifier: "alert-\(alert.id)-\(Int(Date().timeIntervalSince1970))",
                                             content: content, trigger: trigger))
        }
        return Set(triggered.map(\.id))
    }

    /// Replaces all scheduled reminder notifications with the current open reminders.
    func schedule(_ reminders: [Reminder], itemName: (String?) -> String?) {
        center.getPendingNotificationRequests { [center] requests in
            let stale = requests.map(\.identifier).filter { $0.hasPrefix("reminder-") }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        let upcoming = reminders.filter { !$0.done && $0.dueDate > Date() }.prefix(48)
        for reminder in upcoming {
            let content = UNMutableNotificationContent()
            content.title = "\(reminder.kind.title) reminder"
            content.body = [reminder.title, itemName(reminder.itemID)].compactMap { $0 }.joined(separator: " · ")
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.dueDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            let request = UNNotificationRequest(identifier: "reminder-\(reminder.id)", content: content, trigger: trigger)
            // Added after the removal above has been queued on the same centre.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [center] in center.add(request) }
        }
    }
}
