import SwiftUI

struct CalendarView: View {
    @ObservedObject var state: AppState

    var body: some View {
        let flatEvents = state.filteredCalendarEvents

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    state.widget = .search
                    state.setQuerySilently("")
                    state.refreshSearch()
                    state.focusRequestToken += 1
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)

                SpotlightSearchField(
                    text: $state.query,
                    placeholder: "Search Upcoming Events",
                    focusToken: state.focusRequestToken,
                    font: BeamDesign.secondaryInputNSFont
                )
                .frame(height: 28)

                Button {
                    state.refreshCalendar()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(height: 60)

            HairlineDivider()

            if state.calendarAuthStatus != "authorized" {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.exclamationmark")
                        .font(.system(size: 32))
                        .foregroundStyle(Color.accentColor)
                    Text("Calendar Access Required")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Allow Beam to read your calendars to view upcoming meetings and join links.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)

                    Button("Grant Calendar Access") {
                        CalendarService.shared.requestAccess { _ in
                            state.refreshCalendar()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.groupedCalendarEvents.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary.opacity(0.7))
                    Text("No upcoming events in the next 14 days")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(state.groupedCalendarEvents) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.title)
                                    .font(BeamDesign.sectionHeaderFont)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)

                                ForEach(group.events) { ev in
                                    let flatIndex = flatEvents.firstIndex(where: { $0.id == ev.id }) ?? -1
                                    let isSelected = flatIndex == state.selectedIndex

                                    Button {
                                        if flatIndex >= 0 { state.selectedIndex = flatIndex }
                                        state.openCalendarEvent(ev)
                                    } label: {
                                        HStack(spacing: 12) {
                                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                                .fill(isSelected ? Color.white : Color(hex: ev.colorHex))
                                                .frame(width: 4, height: 30)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(ev.title)
                                                    .font(BeamDesign.rowTitleFont)
                                                    .foregroundStyle(isSelected ? .white : .primary)
                                                    .lineLimit(1)
                                                Text(timeSummary(ev))
                                                    .font(BeamDesign.rowSubtitleFont)
                                                    .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                                            }

                                            Spacer()

                                            if ev.meetingLink != nil {
                                                Text("Join Meeting")
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        Capsule().fill(isSelected ? Color.white.opacity(0.22) : Color.accentColor.opacity(0.16))
                                                    )
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(
                                            RoundedRectangle(cornerRadius: BeamDesign.rowCornerRadius, style: .continuous)
                                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.045))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }

            HairlineDivider()

            HStack {
                Text("\(flatEvents.count) upcoming events")
                    .font(BeamDesign.footerFont)
                    .foregroundStyle(.secondary)
                Spacer()
                if !flatEvents.isEmpty {
                    Button {
                        state.executeSelected()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Open / Join")
                                .font(.system(size: 13.5, weight: .semibold))
                            KeycapView(label: "⏎", accent: true)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
        }
    }

    private func timeSummary(_ ev: CalendarEventItem) -> String {
        if ev.isAllDay {
            return "All Day · \(ev.calendarTitle)"
        }
        let df = DateFormatter()
        df.timeStyle = .short
        return "\(df.string(from: ev.startDate)) – \(df.string(from: ev.endDate)) · \(ev.calendarTitle)"
    }
}
