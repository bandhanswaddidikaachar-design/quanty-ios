import Foundation
import EventKit

struct ReminderPayload: Codable, Equatable {
    let id: String
    let title: String
    let notes: String?
    let due: String?
    let completed: Bool
    let list: String?
}

/// EventKit reminders read/write used by the connector command dispatcher
/// (`reminders.list`, `reminders.create`).
struct RemindersService {
    private let store = EKEventStore()

    func requestAccess() async throws {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        switch status {
        case .fullAccess:
            return
        case .denied, .restricted:
            throw NativeServiceError.permissionDenied("Reminders access is denied. Enable it in Settings > Quanty.")
        default:
            break
        }
        do {
            let granted = try await store.requestFullAccessToReminders()
            if !granted {
                throw NativeServiceError.permissionDenied("Reminders access was not granted.")
            }
        } catch let error as NativeServiceError {
            throw error
        } catch {
            throw NativeServiceError.failed("Reminders permission failed: \(error.localizedDescription)")
        }
    }

    func listReminders(includeCompleted: Bool = false, limit: Int = 50) async throws -> [ReminderPayload] {
        try await requestAccess()
        let calendars = store.calendars(for: .reminder)
        let predicate = store.predicateForReminders(in: calendars)
        let reminders: [EKReminder] = await withCheckedContinuation { continuation in
            var finished = false
            store.fetchReminders(matching: predicate) { result in
                guard !finished else { return }
                finished = true
                continuation.resume(returning: result ?? [])
            }
        }
        let filtered = reminders.filter { includeCompleted || !$0.isCompleted }
        let sorted = filtered.sorted { lhs, rhs in
            let left = lhs.dueDateComponents?.date ?? Date.distantFuture
            let right = rhs.dueDateComponents?.date ?? Date.distantFuture
            return left < right
        }
        return sorted.prefix(max(1, limit)).map { Self.payload(from: $0) }
    }

    func createReminder(title: String, notes: String? = nil, due: Date? = nil) async throws -> ReminderPayload {
        try await requestAccess()
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NativeServiceError.invalidInput("Reminder title is required.")
        }
        guard let calendar = store.defaultCalendarForNewReminders() else {
            throw NativeServiceError.unavailable("No default reminders list is configured on this device.")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = calendar
        reminder.title = trimmed
        reminder.notes = notes
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: due
            )
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            throw NativeServiceError.failed("Could not save reminder: \(error.localizedDescription)")
        }
        return Self.payload(from: reminder)
    }

    private static func payload(from reminder: EKReminder) -> ReminderPayload {
        var dueString: String?
        if let due = reminder.dueDateComponents?.date {
            dueString = ServiceDates.iso(due)
        }
        return ReminderPayload(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "(untitled)",
            notes: reminder.notes,
            due: dueString,
            completed: reminder.isCompleted,
            list: reminder.calendar?.title
        )
    }
}
