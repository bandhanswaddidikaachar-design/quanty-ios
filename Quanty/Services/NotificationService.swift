import Foundation
import UserNotifications
#if canImport(AlarmKit)
import AlarmKit
#endif

struct ScheduledAlarmPayload: Codable, Equatable {
    let id: String
    let title: String
    let fireAt: String
    let scheduler: String
}

/// Schedules alarms and timers. When Apple's AlarmKit is present in the SDK
/// (iOS 26+) the app reports that capability, and falls back to local
/// notifications for deterministic scheduling on every iOS 17+ device.
final class NotificationService {
    static let shared = NotificationService()

    private let center = UNUserNotificationCenter.current()
    private let alarmPrefix = "quanty.alarm."

    var supportsAlarmKit: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    var schedulerName: String {
        supportsAlarmKit ? "Local notifications (AlarmKit detected)" : "Local notifications"
    }

    func requestAuthorization() async throws {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if !granted {
                throw NativeServiceError.permissionDenied("Notification permission was not granted. Enable notifications for Quanty in Settings.")
            }
        } catch let error as NativeServiceError {
            throw error
        } catch {
            throw NativeServiceError.failed("Notification permission failed: \(error.localizedDescription)")
        }
    }

    func scheduleAlarm(title: String, fireAt: Date, identifier: String? = nil) async throws -> ScheduledAlarmPayload {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NativeServiceError.invalidInput("Timer label is required.")
        }
        guard fireAt.timeIntervalSinceNow > 0.5 else {
            throw NativeServiceError.invalidInput("Alarm time must be in the future.")
        }
        try await requestAuthorization()

        let alarmID = identifier ?? UUID().uuidString
        let content = UNMutableNotificationContent()
        content.title = "Quanty timer"
        content.body = trimmed
        content.sound = .default

        let interval = max(1, fireAt.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: alarmPrefix + alarmID,
            content: content,
            trigger: trigger
        )
        do {
            try await center.add(request)
        } catch {
            throw NativeServiceError.failed("Could not schedule timer: \(error.localizedDescription)")
        }
        return ScheduledAlarmPayload(
            id: alarmID,
            title: trimmed,
            fireAt: ServiceDates.iso(fireAt),
            scheduler: schedulerName
        )
    }

    func scheduleTimer(title: String, seconds: Double, identifier: String? = nil) async throws -> ScheduledAlarmPayload {
        guard seconds >= 1, seconds <= 86_400 else {
            throw NativeServiceError.invalidInput("Timer duration must be between 1 second and 24 hours.")
        }
        return try await scheduleAlarm(
            title: title,
            fireAt: Date().addingTimeInterval(seconds),
            identifier: identifier
        )
    }

    func cancel(identifier: String) {
        center.removePendingNotificationRequests(withIdentifiers: [alarmPrefix + identifier])
    }
}
