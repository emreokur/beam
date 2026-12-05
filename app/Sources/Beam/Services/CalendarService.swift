import AppKit
import EventKit
import Foundation

struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
}

struct CalendarEventItem: Identifiable, Equatable {
    let id: String
    let calendarId: String
    let calendarTitle: String
    let title: String
    let url: String?
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let notes: String?
    let location: String?
    let colorHex: String
    let status: Int
    let isDeclined: Bool

    var meetingLink: String? {
        if let url, !url.isEmpty { return url }
        return CalendarService.extractMeetingLink(notes: notes, location: location)
    }
}

final class CalendarService {
    static let shared = CalendarService()
    private let store = EKEventStore()

    private init() {}

    var authorizationStatusString: String {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .authorized, .fullAccess:
            return "authorized"
        case .denied:
            return "denied"
        case .restricted:
            return "restricted"
        case .notDetermined, .writeOnly:
            return "notDetermined"
        @unknown default:
            return "notDetermined"
        }
    }

    func requestAccess(completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }

    func getCalendars() -> [CalendarInfo] {
        guard authorizationStatusString == "authorized" else { return [] }
        return store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    func getEvents(selectedCalendarIds: [String]?) -> [CalendarEventItem] {
        guard authorizationStatusString == "authorized" else { return [] }
        let start = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 14, to: start) else { return [] }

        var calendars = store.calendars(for: .event)
        if let selectedCalendarIds {
            let allowed = Set(selectedCalendarIds)
            calendars = calendars.filter { allowed.contains($0.calendarIdentifier) }
            if calendars.isEmpty { return [] }
        }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).map { ev in
            let declined = ev.attendees?.contains {
                $0.isCurrentUser && $0.participantStatus == .declined
            } ?? false
            return CalendarEventItem(
                id: ev.eventIdentifier ?? UUID().uuidString,
                calendarId: ev.calendar.calendarIdentifier,
                calendarTitle: ev.calendar.title,
                title: ev.title ?? "",
                url: ev.url?.absoluteString,
                startDate: ev.startDate,
                endDate: ev.endDate,
                isAllDay: ev.isAllDay,
                notes: ev.notes,
                location: ev.location,
                colorHex: hexString(from: ev.calendar.color),
                status: ev.status.rawValue,
                isDeclined: declined
            )
        }
    }

    func focusDate(_ date: Date) {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let formatted = df.string(from: date)
        let script = """
        tell application "Calendar"
          activate
          view calendar at date "\(formatted)"
        end tell
        """
        _ = AppleScriptHelper.runAppleScript(script)
    }

    private static let meetingDomains = [
        "https://us01web.zoom.us", "https://us02web.zoom.us",
        "https://us03web.zoom.us", "https://us04web.zoom.us",
        "https://us05web.zoom.us", "https://us06web.zoom.us",
        "https://meet.google.com", "https://meet.ffmuc.net",
        "https://meet.jit.si", "https://teams.microsoft.com",
    ]

    static func extractMeetingLink(notes: String?, location: String?) -> String? {
        if let location, location.hasPrefix("http") {
            return location
        }
        guard let notes else { return nil }
        let tokens = notes
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "<", with: " ")
            .replacingOccurrences(of: ">", with: " ")
            .split(separator: " ")
            .map(String.init)
        return tokens.first { tok in
            tok.hasPrefix("http") && meetingDomains.contains { tok.contains($0) }
        }
    }

    private func hexString(from color: NSColor?) -> String {
        guard let converted = color?.usingColorSpace(.sRGB) else { return "#007AFF" }
        let r = Int(round(converted.redComponent * 255))
        let g = Int(round(converted.greenComponent * 255))
        let b = Int(round(converted.blueComponent * 255))
        return String(format: "#%02x%02x%02x", r, g, b)
    }
}
