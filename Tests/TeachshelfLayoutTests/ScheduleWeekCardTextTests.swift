import AppKit
import SwiftUI
import Testing
@testable import Teachshelf

@MainActor struct ScheduleWeekCardTextTests {
    @Test func tallCardsRenderTheEndOfWrappedLocationsAndShortCardsStayCompact() throws {
        let location = "方肇周体育馆二楼羽毛球场"
        for width in [62.0, 88.0] {
            let size = CGSize(width: width, height: 120)
            let first = try render(detail: location + " A", size: size)
            let second = try render(detail: location + " B", size: size)
            let differenceRows = try differingRows(first, second)
            #expect(!differenceRows.isEmpty) // The suffix is visible, not lost behind an ellipsis.
            #expect(differenceRows.allSatisfy { $0 > 36 }) // It wraps below the first detail line.
            #expect(differenceRows.allSatisfy { $0 < 115 })
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"] {
                try first.representation(using: .png, properties: [:])?.write(to:
                    URL(fileURLWithPath: output).appendingPathComponent("card-\(Int(width)).png"))
            }
            for height in [16.0, 23.0, 47.0] {
                let compact = CGSize(width: width, height: height)
                let a = try render(detail: location + " A", size: compact)
                let b = try render(detail: location + " B", size: compact)
                #expect(try differingRows(a, b).isEmpty)
                #expect(a.pixelsHigh == Int(height) && a.pixelsWide == Int(width))
            }
        }
    }

    private func render(detail: String, size: CGSize) throws -> NSBitmapImageRep {
        let renderer = ImageRenderer(content: ScheduleWeekCardText(title: "体测", detail: detail, isCompleted: false, size: size)
            .background(Color.white).environment(\.colorScheme, .light))
        return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    }

    private func differingRows(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) throws -> [Int] {
        try (0..<a.pixelsHigh).filter { y in
            for x in 0..<a.pixelsWide {
                let first = try #require(a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                let second = try #require(b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                if abs(first.redComponent - second.redComponent) > 0.02 { return true }
            }
            return false
        }
    }
}
