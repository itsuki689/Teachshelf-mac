import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct MaterialPresentationTests {
    @Test func gridKeepsFoldersAndFilesAtTheCurrentLevelRegardlessOfListExpansion() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("material-grid-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try LibraryRepository(root: root)
        let course = Course(name: "文件夹与封面")
        try repo.saveCourse(course)
        for name in ["根目录资料", "子目录资料", "底层资料"] {
            let file = root.appendingPathComponent("\(name).txt")
            try name.write(to: file, atomically: true, encoding: .utf8)
            _ = try repo.importFiles(urls: [file], courseID: course.id, category: "课件", copy: true)
        }
        let files = repo.state.materials
        let outer = try repo.createMaterialFolder(name: "教学网站", courseID: course.id, materialIDs: [files[1].id])
        let inner = try repo.createMaterialFolder(name: "课件", courseID: course.id, parentID: outer.id, materialIDs: [files[2].id])
        let empty = try repo.createMaterialFolder(name: "空文件夹", courseID: course.id)
        let before = try Data(contentsOf: root.appendingPathComponent("library.json"))
        let store = AppStore(repository: repo, remembersLocation: false)
        store.navigate(to: .course(course.id))
        store.toggleMaterialFolder(outer.id)
        store.toggleMaterialFolder(inner.id)
        #expect(store.materialBrowserRows.count == 6)
        #expect(Set(store.materialCoverRows.map(\.id)) == [outer.id, empty.id, files[0].id])
        #expect(store.materialCoverRows.first { $0.id == outer.id }?.materialIDs == [files[1].id, files[2].id])

        let suite = "material-grid-\(UUID())"
        let prefs = try #require(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set("covers", forKey: "libraryPresentation")
        let host = NSHostingView(rootView: LibraryWorkspace().appTheme().environmentObject(store).defaultAppStorage(prefs))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 650), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        defer { window.close() }
        for (label, folderID, expected) in [
            ("root", nil as UUID?, Set([outer.id, empty.id, files[0].id])),
            ("nested", Optional(outer.id), Set([inner.id, files[1].id])),
            ("leaf", Optional(inner.id), Set([files[2].id]))
        ] {
            store.openMaterialFolder(folderID)
            #expect(Set(store.materialCoverRows.map(\.id)) == expected)
            for scheme in [ColorScheme.light, .dark] {
                host.rootView = LibraryWorkspace().appTheme().environmentObject(store).defaultAppStorage(prefs)
                window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                try await Task.sleep(for: .milliseconds(150)); host.layoutSubtreeIfNeeded()
                #expect(host.fittingSize.width <= 900)
                if let path = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"],
                   let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("grid-\(label)-\(scheme).png"))
                }
            }
        }
        store.openMaterialFolder(nil)
        store.search = files[2].title
        #expect(store.materialCoverRows.map(\.id) == [outer.id])
        store.openMaterialFolder(outer.id)
        #expect(store.materialCoverRows.map(\.id) == [inner.id])
        store.openMaterialFolder(inner.id)
        #expect(store.materialCoverRows.map(\.id) == [files[2].id])
        #expect(try Data(contentsOf: root.appendingPathComponent("library.json")) == before)
    }

    @Test func popupAnimatesOnceAndImmediateDismissalLeavesNoChildWindow() async throws {
        _ = NSApplication.shared
        let parent = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 20, y: 320, width: 34, height: 32))
        parent.contentView?.addSubview(anchor)
        defer { parent.close() }
        let coordinator = SolidChoicePopup<Text>.Coordinator()
        coordinator.show(from: anchor, title: "类别", size: CGSize(width: 200, height: 100), surface: .controlBackgroundColor, content: Text("选项"), reduceMotion: false)
        let panel = try #require(parent.childWindows?.first)
        let layer = try #require(panel.contentView?.layer)
        let mask = try #require(layer.mask)
        let animation = try #require(mask.animation(forKey: ChoicePopupReveal.animationKey) as? CAKeyframeAnimation)
        #expect(animation.duration == 0.24)
        let paths = try #require(animation.values as? [CGPath])
        #expect(paths.count == 2)
        #expect(paths.first?.boundingBoxOfPath.height == 10)
        #expect(paths.last?.boundingBoxOfPath == layer.bounds)
        // A downward reveal keeps the top edge stationary in either layer coordinate system.
        let topEdges = paths.map { layer.isGeometryFlipped ? $0.boundingBoxOfPath.minY : $0.boundingBoxOfPath.maxY }
        #expect(Set(topEdges).count == 1)
        #expect(paths[0].boundingBoxOfPath.height < paths[1].boundingBoxOfPath.height)
        let frame = panel.frame
        coordinator.show(from: anchor, title: "类别", size: CGSize(width: 200, height: 100), surface: .controlBackgroundColor, content: Text("更新选项"), reduceMotion: false)
        #expect(parent.childWindows?.count == 1)
        #expect(panel.frame == frame)
        coordinator.close()
        #expect(parent.childWindows?.isEmpty != false)
        #expect(!panel.isVisible)
        #expect(layer.animationKeys()?.isEmpty != false)
        #expect(mask.animationKeys()?.isEmpty != false)
        #expect(layer.mask == nil)
        coordinator.show(from: anchor, title: "类别", size: CGSize(width: 200, height: 100), surface: .controlBackgroundColor, content: Text("减少动态效果"), reduceMotion: true)
        let reducedPanel = try #require(parent.childWindows?.first)
        #expect(reducedPanel.contentView?.layer?.animationKeys()?.isEmpty != false)
        #expect(reducedPanel.contentView?.layer?.mask == nil)
        coordinator.close()
        coordinator.show(from: anchor, title: "类别", size: CGSize(width: 200, height: 100), surface: .controlBackgroundColor, content: Text("完成展开"), reduceMotion: false)
        let completedPanel = try #require(parent.childWindows?.first)
        try await Task.sleep(for: .milliseconds(500))
        #expect(completedPanel.contentView?.layer?.mask == nil)
        #expect(completedPanel.contentView?.layer?.animationKeys()?.isEmpty != false)
        coordinator.close()
    }
}
