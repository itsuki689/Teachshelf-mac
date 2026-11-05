import SwiftUI
import AppKit
import TeachshelfCore

/// Automatic readings follow wall-clock minutes, independent of the launch second.
enum ScheduleCursorTime {
    static let interval: TimeInterval = 60
    static func sample(at date: Date, launchedAt: Date, refresh: ScheduleCursorRefresh) -> Date {
        guard refresh == .everyMinute else { return launchedAt }
        return Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / interval) * interval)
    }
    static func minute(of date: Date) -> Double {
        let parts = TimetableCalendar.calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
    }
    static func dayIndex(for date: Date, days: [Date]) -> Int? {
        days.firstIndex { TimetableCalendar.calendar.isDate($0, inSameDayAs: date) }
    }
}

struct ScheduleTimeReading<Content: View>: View {
    let refresh: ScheduleCursorRefresh
    let launchedAt: Date
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        if refresh == .onLaunch { content(launchedAt) }
        else {
            TimelineView(.everyMinute) { context in
                content(ScheduleCursorTime.sample(at: context.date, launchedAt: launchedAt, refresh: refresh))
            }
        }
    }
}

struct ScheduleTimeCursor: View {
    let settings: ScheduleCursorSettings
    let date: Date
    var showsTime = true

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color(hex: settings.colorHex)).frame(height: 3)
                .overlay { Capsule().strokeBorder(.background.opacity(0.65), lineWidth: 0.5) }
            if settings.style == .avatar {
                ZStack {
                    Circle().fill(.background)
                    if let data = settings.avatarPNG, let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().scaledToFill()
                            .frame(width: 20, height: 20).clipShape(Circle())
                    }
                    Circle().strokeBorder(Color(hex: settings.colorHex), lineWidth: 2)
                }.frame(width: 24, height: 24)
            }
        }
        .frame(height: 24)
        .overlay(alignment: .topTrailing) {
            if showsTime {
                Text(TimetableCalendar.formatted(date, template: "HHmm"))
                    .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color(hex: settings.colorHex))
                    .padding(.horizontal, 3).background(.background.opacity(0.9), in: Capsule())
                    .offset(y: -3)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("当前时间，\(TimetableCalendar.formatted(date, template: "MMMdHHmm"))，北京时间")
        .accessibilityIdentifier("schedule.time-cursor")
    }
}

struct ScheduleWeekTimeCursor: View {
    let settings: ScheduleCursorSettings
    let launchedAt: Date
    let days: [Date]
    let metrics: ScheduleWeekMetrics
    let timeline: ScheduleWeekTimeline
    var snapshotDate: Date?

    var body: some View {
        if settings.style != .hidden {
            Group {
                if let snapshotDate {
                    cursor(at: ScheduleCursorTime.sample(at: snapshotDate, launchedAt: launchedAt, refresh: settings.refresh))
                } else {
                    ScheduleTimeReading(refresh: settings.refresh, launchedAt: launchedAt) { now in cursor(at: now) }
                }
            }
            .frame(width: metrics.labelWidth + metrics.columnWidth * 7, height: timeline.height, alignment: .topLeading)
            .clipped().allowsHitTesting(false)
        }
    }

    @ViewBuilder private func cursor(at now: Date) -> some View {
        if let index = ScheduleCursorTime.dayIndex(for: now, days: days) {
            ScheduleTimeCursor(settings: settings, date: now)
                .frame(width: max(0, metrics.columnWidth - 8))
                .offset(x: metrics.labelWidth + CGFloat(index) * metrics.columnWidth + 4,
                        y: timeline.y(for: ScheduleCursorTime.minute(of: now)) - 12)
        }
    }
}
