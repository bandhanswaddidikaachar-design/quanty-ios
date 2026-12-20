import Foundation

enum NativeServiceError: Error, LocalizedError {
    case permissionDenied(String)
    case unavailable(String)
    case invalidInput(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let message): return message
        case .unavailable(let message): return message
        case .invalidInput(let message): return message
        case .failed(let message): return message
        }
    }
}

enum ServiceDates {
    static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func parseISO(_ raw: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: raw) { return date }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            parser.dateFormat = format
            if let date = parser.date(from: raw) { return date }
        }
        return nil
    }
}
