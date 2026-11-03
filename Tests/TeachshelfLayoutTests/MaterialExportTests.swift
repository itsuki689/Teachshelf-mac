import AppKit
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct MaterialExportTests {
    @Test func choosingDestinationReturnsBeforeSelectionAndCoalescesClicks() throws {
        let (root, store, ids) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = store.state
        var finish: ((URL?) -> Void)?
        var presentations = 0
        let controller = MaterialExportController { panel, _, completion in
            presentations += 1
            #expect(panel.allowedContentTypes == [.zip])
            #expect(panel.message.contains("1 份资料"))
            finish = completion
        }
        #expect(controller.chooseDestination(for: ids, in: store))
        #expect(presentations == 1 && finish != nil)
        #expect(!store.isBusy)
        #expect(!controller.chooseDestination(for: ids, in: store))
        #expect(presentations == 1)
        finish?(nil)
        #expect(controller.panel == nil)
        #expect(store.state == before && store.repository.state == before)
        #expect(controller.chooseDestination(for: ids, in: store))
        #expect(presentations == 2)
        controller.cancel()
    }

    @Test func busyMissingSelectionAndCancelledEditsNeverPresent() throws {
        let (root, store, ids) = try fixture()
        defer { store.beforeLeavingMaterial = nil; try? FileManager.default.removeItem(at: root) }
        var presentations = 0
        let controller = MaterialExportController { _, _, _ in presentations += 1 }
        store.isBusy = true
        #expect(!controller.chooseDestination(for: ids, in: store))
        store.isBusy = false
        #expect(!controller.chooseDestination(for: [], in: store))
        #expect(!controller.chooseDestination(for: [UUID()], in: store))
        store.beforeLeavingMaterial = { false }
        #expect(!controller.chooseDestination(for: ids, in: store))
        store.beforeLeavingMaterial = { store.isBusy = true; return true }
        #expect(!controller.chooseDestination(for: ids, in: store))
        #expect(presentations == 0)
    }

    @Test func acceptingExportsTheCapturedSelectionOnlyOnceWithoutChangingLibrary() async throws {
        let (root, store, ids) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = store.state
        let target = root.appendingPathComponent("导出.zip")
        var finish: ((URL?) -> Void)?
        let controller = MaterialExportController { _, _, completion in finish = completion }
        #expect(controller.chooseDestination(for: ids, in: store))
        store.selectMaterials([])
        finish?(target)
        finish?(target)
        let deadline = Date().addingTimeInterval(5)
        while !store.status.hasPrefix("已导出"), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.status.hasPrefix("已导出 1 份资料"))
        #expect(store.errorMessage == nil && !store.isBusy && controller.panel == nil)
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(store.state == before && store.repository.state == before)
    }

    @Test func cancelledAndReplacedLibraryRequestsCannotExportLater() async throws {
        let (root, store, ids) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var finish: ((URL?) -> Void)?
        let controller = MaterialExportController { _, _, completion in finish = completion }
        let target = root.appendingPathComponent("不得生成.zip")
        #expect(controller.chooseDestination(for: ids, in: store))
        controller.cancel()
        finish?(target)
        #expect(controller.chooseDestination(for: ids, in: store))
        store.repository = try LibraryRepository(root: root.appendingPathComponent("Other"))
        store.reload()
        finish?(target)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(!store.isBusy && controller.panel == nil)
    }

    private func fixture() throws -> (URL, AppStore, Set<UUID>) {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("material-export-\(UUID())")
        let repo = try LibraryRepository(root: root.appendingPathComponent("Library"))
        let file = root.appendingPathComponent("选中的资料.txt")
        try "导出测试".write(to: file, atomically: true, encoding: .utf8)
        _ = try repo.importFiles(urls: [file], courseID: nil, category: "课件", copy: true)
        let store = AppStore(repository: repo, remembersLocation: false)
        return (root, store, Set(repo.state.materials.map(\.id)))
    }
}
