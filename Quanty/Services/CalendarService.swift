import Foundation
import EventKit

struct CalendarEventPayload: Codable, Equatable {
    let id: String
    let title: String
    let start: String
    let end: String
    let location: String?
    let notes: String?
    let calendar: String?
    let allDay: Bool
}

/// EventKit calendar read/write used by the Brain/Apps UI and by the Quanty
/// Mobile Connector command dispatcher (`calendar.list`, `calendar.create`).
struct CalendarService {
    private let store = EKEventStore()

    func requestAccess() async throws {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess:
            return
        case .denied, .restricted:
            throw NativeServiceError.permissionDenied("Calendar access is denied. Enable it in Settings > Quanty.")
        default:
            break
        }
        do {
            let granted = try await store.requestFullAccessToEvents()
            if !granted {
                throw NativeServiceError.permissionDenied("Calendar access was not granted.")
            }
        } catch let error as NativeServiceError {
            throw error
        } catch {
            throw NativeServiceError.failed("Calendar permission failed: \(error.localizedDescription)")
        }
    }

    func listEvents(start: Date, end: Date, limit: Int = 50) async throws -> [CalendarEventPayload] {
        try await requestAccess()
        let calendars = store.calendars(for: .event)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let events = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .prefix(max(1, limit))
        return events.map { Self.payload(from: $0) }
    }

    func createEvent(
        title: String,
        start: Date,
        end: Date,
        notes: String? = nil,
        location: String? = nil,
        allDay: Bool = false
    ) async throws -> CalendarEventPayload {
        try await requestAccess()
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw NativeServiceError.invalidInput("Event title is required.")
        }
        guard let calendar = store.defaultCalendarForNewEvents else {
            throw NativeServiceError.unavailable("No default calendar is configured on this device.")
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = trimmedTitle
        event.startDate = start
        event.endDate = max(end, start.addingTimeInterval(60))
        event.notes = notes
        event.location = location
        event.isAllDay = allDay
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            throw NativeServiceError.failed("Could not save event: \(error.localizedDescription)")
        }
        return Self.payload(from: event)
    }

    private static func payload(from event: EKEvent) -> CalendarEventPayload {
        CalendarEventPayload(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "(untitled)",
            start: ServiceDates.iso(event.startDate),
            end: ServiceDates.iso(event.endDate),
            location: event.location,
            notes: event.notes,
            calendar: event.calendar?.title,
            allDay: event.isAllDay
        )
    }
}
