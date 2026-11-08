import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleSnapshotTests {
    @Test func copiesOnlyTheDisplayedWeekAsPNGInBothAppearancesWithoutChangingLibrary() async throws {
        _ = NSApplication.shared
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("schedule-snapshot-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        let repository = try LibraryRepository(root: path)
        let monday = try #require(TimetableTerm.academicCalendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        try repository.saveTimetableTerm(TimetableTerm(name: "截图验证学期", weekOneMonday: monday, weekCount: 1,
            sectionTimes: UndergraduateTimetableDefaults.sectionTimes,
            meetings: [TimetableMeeting(title: "周一课程", weeks: [1], weekday: 1, startSection: 1, sectionCount: 2),
                       TimetableMeeting(title: "周日第11节", weeks: [1], weekday: 7, startSection: 11, sectionCount: 1)]))
        let tuesday = monday.addingTimeInterval(24 * 3600)
        let activity = StudyTask(title: "体测", startsAt: tuesday.addingTimeInterval(10 * 3600), isAllDay: false,
            endsAt: tuesday.addingTimeInterval(12 * 3600), location: "方肇周体育馆二楼羽毛球场", colorHex: "#9A79CC")
        try repository.saveTask(activity)
        let store = AppStore(repository: repository, remembersLocation: false)
        let selection = ScheduleSelection(selectedDate: monday)
        selection.reconcile(store.state)
        let before = try Data(contentsOf: path.appendingPathComponent("library.json"))
        let snapshot = ScheduleSnapshot()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1000, height: 650),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for (scheme, size) in [(ColorScheme.light, CGSize(width: 750, height: 600)), (.dark, CGSize(width: 552, height: 570))] {
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let week = ScheduleWeekView(selection: selection, adjusting: .constant(false), onMeeting: { _ in },
                onPlan: { _ in }, onCreate: { _, _ in })
                .frame(width: size.width, height: size.height)
                .background(Color(nsColor: .textBackgroundColor))
                .background(ScheduleSnapshotAnchor(snapshot: snapshot))
            let host = NSHostingView(rootView: VStack(spacing: 0) {
                Color(red: 0, green: 1, blue: 0).frame(height: 45) // Navigation must not enter the PNG.
                HStack(spacing: 0) {
                    week
                    Color(red: 1, green: 0, blue: 1).frame(width: 230) // Inspector must not enter the PNG.
                }
            }.environmentObject(store).environment(\.colorScheme, scheme)
                .environment(\.appTheme, AppTheme(hex: "#3B72B8", dark: scheme == .dark)))
            window.contentView = host
            window.setContentSize(CGSize(width: size.width + 230, height: size.height + 45))
            window.orderFront(nil)
            try await Task.sleep(for: .milliseconds(180))
            pasteboard.setString("previous clipboard", forType: .string)
            let pixels = try snapshot.copy(store: store, selection: selection, theme: AppTheme(hex: "#3B72B8", dark: scheme == .dark), at: monday, to: pasteboard)
            let png = try #require(pasteboard.data(forType: .png))
            #expect(png.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
            #expect(pasteboard.string(forType: .string) == nil)
            let bitmap = try #require(NSBitmapImageRep(data: png))
            #expect(CGSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh) == pixels)
            #expect(abs(pixels.width - size.width * window.backingScaleFactor) <= 2)
            #expect(abs(pixels.height - size.height * window.backingScaleFactor) <= 2)
            var nonBackgroundPixels = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 8) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 8) {
                    let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    #expect(!(color.redComponent > 0.95 && color.blueComponent > 0.95 && color.greenComponent < 0.05))
                    #expect(!(color.greenComponent > 0.95 && color.redComponent < 0.05 && color.blueComponent < 0.05))
                    if abs(color.redComponent - color.blueComponent) > 0.08 { nonBackgroundPixels += 1 }
                }
            }
            #expect(nonBackgroundPixels > 50) // The course cards are rendered, not a blank background.
            // Selection decorations must not leak into the photo. Rendering must not
            // clear the real selection or an in-progress time preview either.
            selection.setDate(tuesday)
            // Changing the real date intentionally cancels a drag; let that UI update settle.
            try await Task.sleep(for: .milliseconds(100))
            selection.selectedEventID = try #require(ScheduleData.planEvents(on: tuesday, in: store.state, selection: selection)
                .first(where: { $0.planOccurrence?.task.id == activity.id })?.id)
            let selectedID = selection.selectedEventID
            selection.timePreview = PlanTimeRange(start: 600, end: 720)
            let preview = selection.timePreview
            try snapshot.copy(store: store, selection: selection, theme: AppTheme(hex: "#3B72B8", dark: scheme == .dark), at: monday, to: pasteboard)
            let selectedPhoto = try #require(pasteboard.data(forType: .png))
            let unchangedPhoto = try sameRenderedPixels(png, selectedPhoto)
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"], !unchangedPhoto {
                let folder = URL(fileURLWithPath: output)
                try png.write(to: folder.appendingPathComponent("photo-expected-\(scheme).png"))
                try pasteboard.data(forType: .png)?.write(to: folder.appendingPathComponent("photo-actual-\(scheme).png"))
            }
            #expect(unchangedPhoto)
            #expect(selection.selectedDate == tuesday)
            #expect(selection.selectedEventID == selectedID)
            #expect(selection.timePreview == preview)
            // Export still follows the user's content filters.
            selection.showsTasks = false
            try snapshot.copy(store: store, selection: selection, theme: AppTheme(hex: "#3B72B8", dark: scheme == .dark), at: monday, to: pasteboard)
            #expect(pasteboard.data(forType: .png) != png)
            selection.showsTasks = true
            selection.setDate(monday)
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"] {
                try png.write(to: URL(fileURLWithPath: output).appendingPathComponent("week-\(scheme).png"))
            }
        }
        #expect(try Data(contentsOf: path.appendingPathComponent("library.json")) == before)
        #expect(selection.selectedDate == monday)
    }

    private func sameRenderedPixels(_ first: Data, _ second: Data) throws -> Bool {
        if first == second { return true }
        let a = try #require(NSBitmapImageRep(data: first)), b = try #require(NSBitmapImageRep(data: second))
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, a.colorSpace == b.colorSpace,
              a.bitsPerSample == 8, b.bitsPerSample == 8, a.bitsPerPixel == b.bitsPerPixel,
              !a.isPlanar, !b.isPlanar, let firstPixels = a.bitmapData, let secondPixels = b.bitmapData else { return false }
        // ImageRenderer can round antialiased edge pixels by one 8-bit level
        // after another view is rasterized. Selection fills/borders exceed this.
        let stride = a.bitsPerPixel / 8
        for y in 0..<a.pixelsHigh {
            for x in 0..<a.pixelsWide {
                for channel in 0..<stride {
                    let ca = firstPixels[y * a.bytesPerRow + x * stride + channel]
                    let cb = secondPixels[y * b.bytesPerRow + x * stride + channel]
                    if abs(Int(ca) - Int(cb)) > 1 { return false }
                }
            }
        }
        return true
    }

    @Test func unavailableCanvasKeepsThePreviousClipboard() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-unavailable-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        let store = AppStore(repository: try LibraryRepository(root: path), remembersLocation: false)
        let selection = ScheduleSelection()
        let theme = AppTheme(hex: "#3B72B8", dark: false)
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("keep", forType: .string)
        let count = pasteboard.changeCount
        let snapshot = ScheduleSnapshot()
        #expect(throws: LibraryError.self) { try snapshot.copy(store: store, selection: selection, theme: theme, to: pasteboard) }
        let detached = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 600))
        snapshot.canvas = detached
        #expect(throws: LibraryError.self) { try snapshot.copy(store: store, selection: selection, theme: theme, to: pasteboard) }
        #expect(pasteboard.changeCount == count)
        #expect(pasteboard.string(forType: .string) == "keep")
    }
}
