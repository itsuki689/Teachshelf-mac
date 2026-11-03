import AppKit
import Foundation
import ImageIO
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

struct ScheduleCursorTests {
    @Test func automaticSamplesAdvanceEveryMinuteAndCatchUpAfterSleep() {
        let launch = Date(timeIntervalSince1970: 1_800_000_123)
        // Launch at xx:xx:03; the next reading must arrive 57 seconds later.
        for (elapsed, expected): (Double, Double) in [(0, -3), (56, -3), (57, 57), (59, 57), (60, 57), (117, 117), (600, 597), (7_299, 7_257)] {
            let now = launch.addingTimeInterval(elapsed)
            #expect(ScheduleCursorTime.sample(at: now, launchedAt: launch, refresh: .everyMinute) == launch.addingTimeInterval(expected))
            #expect(ScheduleCursorTime.sample(at: now, launchedAt: launch, refresh: .onLaunch) == launch)
        }
        let adjustedClock = launch.addingTimeInterval(-300)
        #expect(ScheduleCursorTime.sample(at: adjustedClock, launchedAt: launch, refresh: .everyMinute) == adjustedClock.addingTimeInterval(-3))
        let entries = Array(EveryMinuteTimelineSchedule().entries(from: launch, mode: .normal).prefix(3))
        let nextMinute = launch.addingTimeInterval(57)
        #expect(entries.contains(nextMinute))
        #expect(entries.contains(nextMinute.addingTimeInterval(60)))
    }

    @Test func currentColumnAndTimeFollowBeijingDateAcrossMidnight() throws {
        let calendar = TimetableTerm.academicCalendar
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 26)))
        let days = try (0..<7).map { try #require(calendar.date(byAdding: .day, value: $0, to: monday)) }
        let thursday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 29, hour: 10, minute: 30, second: 30)))
        #expect(ScheduleCursorTime.dayIndex(for: thursday, days: days) == 3)
        #expect(ScheduleCursorTime.minute(of: thursday) == 630.5)
        let sundayLate = days[6].addingTimeInterval(86399)
        #expect(ScheduleCursorTime.dayIndex(for: sundayLate, days: days) == 6)
        #expect(ScheduleCursorTime.minute(of: sundayLate) > 1439)
        #expect(ScheduleCursorTime.dayIndex(for: sundayLate.addingTimeInterval(1), days: days) == nil)
        #expect(ScheduleCursorTime.dayIndex(for: thursday, days: []) == nil)
        let timeline = ScheduleWeekTimeline(height: 470, sectionCount: 11, times: [])
        let position = timeline.y(for: ScheduleCursorTime.minute(of: thursday))
        #expect(position >= timeline.y(for: 630) && position < timeline.y(for: 631))
    }

    @Test func chosenImageBecomesABoundedPortableThumbnailAndInvalidInputFails() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Teachshelf-avatar-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 256,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let input = folder.appendingPathComponent("chosen.png")
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: input)
        let data = try ScheduleCursorAvatar.thumbnail(at: input)
        #expect(ScheduleCursorSettings(avatarPNG: data).isValid)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 128 && image.height == 64)
        try FileManager.default.removeItem(at: input)
        #expect(NSImage(data: data) != nil)
        try Data("not an image".utf8).write(to: input)
        #expect(throws: LibraryError.self) { try ScheduleCursorAvatar.thumbnail(at: input) }
    }
}
