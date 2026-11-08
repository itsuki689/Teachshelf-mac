import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct UnifiedPanelLayoutTests {
    @Test func actualMenuRowsRenderAtTheirMeasuredWidthsInBothTextSizes() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 170), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for fontSize in [DropdownMenuMetrics.compactFontSize, DropdownMenuMetrics.regularFontSize] {
            for (name, titles) in [("short", ["全部类别", "参考资料", "课件"]),
                                   ("long", ["所有课程", "鼓楼腰旗橄榄球1（鼓楼校区高年级）", "2026-2027学年 第1学期"])] {
                let width = DropdownMenuMetrics.contentWidth(titles: titles, fontSize: fontSize)
                let host = NSHostingView(rootView: SolidChoiceList(title: "选项", selection: .constant(0),
                    options: titles.enumerated().map { ChoiceOption(value: $0.offset, title: $0.element) }, fontSize: fontSize) {}
                    .background(Color.white).environment(\.colorScheme, .light))
                window.contentView = host
                window.setContentSize(NSSize(width: width, height: 108))
                try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded()
                #expect(host.bounds.width == width)
                if let path = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"],
                   let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("menu-\(name)-\(Int(fontSize)).png"))
                }
            }
        }
    }

    @Test func menusFitTheLongestOptionOrTriggerUsingTheSameTextSize() {
        let short = ["全部类别", "课件"]
        let regular = DropdownMenuMetrics.contentWidth(titles: short, fontSize: DropdownMenuMetrics.regularFontSize)
        let compact = DropdownMenuMetrics.contentWidth(titles: short, fontSize: DropdownMenuMetrics.compactFontSize)
        #expect(compact < regular)
        #expect(regular < 200)
        let longTitle = String(repeating: "带有完整名称的课程", count: 4)
        let long = DropdownMenuMetrics.contentWidth(titles: short + [longTitle], fontSize: DropdownMenuMetrics.regularFontSize)
        #expect(long > 360)
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 700)
        for (buttonWidth, contentWidth, expected) in [(280.0, regular, 280.0), (34.0, long, long)] {
            let frame = ChoicePopupPlacement.frame(anchor: CGRect(x: 100, y: 620, width: buttonWidth, height: 32),
                                                    preferred: CGSize(width: contentWidth, height: 150), bounds: bounds)
            #expect(frame.width == expected)
            #expect(bounds.contains(frame))
        }
    }

    @Test func dropdownsFlipAndStayInsideWindowAtEveryEdge() {
        let window = CGRect(x: 200, y: 100, width: 777, height: 580)
        for point in [CGPoint(x: 205, y: 105), CGPoint(x: 950, y: 105), CGPoint(x: 205, y: 650), CGPoint(x: 950, y: 650)] {
            let anchor = CGRect(origin: point, size: CGSize(width: 24, height: 28))
            let result = ChoicePopupPlacement.frame(anchor: anchor, preferred: CGSize(width: 360, height: 330), bounds: window)
            #expect(window.insetBy(dx: 6, dy: 6).contains(result))
            #expect(!anchor.intersects(result))
        }
        let tiny = CGRect(x: 0, y: 0, width: 180, height: 160)
        #expect(tiny.contains(ChoicePopupPlacement.frame(anchor: CGRect(x: 170, y: 100, width: 20, height: 20), preferred: CGSize(width: 360, height: 330), bounds: tiny)))
    }

    @Test func panelsFitTheParentAndKeepTheirSizeWhileItResizes() async throws {
        _ = NSApplication.shared
        let parent = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 680), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        parent.contentView = NSView()
        parent.orderFront(nil)
        let host = NSHostingView(rootView: SecondaryPanel(title: "编辑计划", subtitle: "窗口内显示", symbol: "calendar", width: 650, height: 760) {
            SecondaryPanelBody { ForEach(0..<30) { Text("内容 \($0)") } }
        } actions: { Spacer(); Button("取消") {}; Button("保存") {} })
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false; sheet.contentView = host
        defer { parent.endSheet(sheet); sheet.close(); parent.close() }
        parent.beginSheet(sheet, completionHandler: nil)
        #expect(sheet.sheetParent === parent)
        for size in [NSSize(width: 1020, height: 680), NSSize(width: 900, height: 560), NSSize(width: 1260, height: 800)] {
            parent.setContentSize(size)
            try await Task.sleep(for: .milliseconds(200)); host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize.width <= size.width - 48 + 1)
            #expect(host.fittingSize.height <= size.height - 48 + 1)
            let stable = host.fittingSize
            try await Task.sleep(for: .milliseconds(100)); host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize == stable)
        }
    }

    @Test func representativePanelsRenderInBothAppearancesWithoutWritingLibrary() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("unified-panel-fixture-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try LibraryRepository(root: root)
        let store = AppStore(repository: repo, remembersLocation: false)
        let index = root.appendingPathComponent("library.json")
        let before = try Data(contentsOf: index)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 550, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for scheme in [ColorScheme.light, .dark] {
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            for (name, view) in [
                ("course", AnyView(CourseEditor(course: nil))),
                ("import", AnyView(ImportSheet(urls: [URL(fileURLWithPath: "/tmp/课程示例.pdf")]))),
                ("folder", AnyView(MaterialFolderSheet(ids: [], parentID: nil))),
                ("date", AnyView(ScheduleDateSelectionSheet(date: Date()) { _ in })),
                ("quick-add", AnyView(ScheduleQuickAddSheet(interval: DateInterval(start: Date(), duration: 3000),
                    courseID: nil, colorHex: "#A25789")))
            ] {
                let host = NSHostingView(rootView: view.appTheme().environment(\.colorScheme, scheme).environmentObject(store))
                window.contentView = host
                try await Task.sleep(for: .milliseconds(150))
                window.setContentSize(host.fittingSize); host.layoutSubtreeIfNeeded()
                #expect(host.fittingSize.width <= 550)
                #expect(host.fittingSize.height <= 560)
                if let path = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"],
                   let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("\(name)-\(scheme).png"))
                }
            }
        }
        #expect(try Data(contentsOf: index) == before)
    }
}
