import AppKit
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct MaterialImportTests {
    @Test func preparesInvisiblyAndReusesTheSameNativePanelForEveryClick() throws {
        let (root, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = store.state
        var constructions = 0, presentations = 0
        var prepared: NSOpenPanel?
        var finish: (([URL]?) -> Void)?
        let controller = MaterialImportController(makePanel: {
            constructions += 1
            let panel = NSOpenPanel()
            prepared = panel
            return panel
        }, presentPanel: { panel, _, completion in
            #expect(panel === prepared)
            presentations += 1
            finish = completion
        })
        let start = ProcessInfo.processInfo.systemUptime
        controller.prepare()
        let initializationMS = (ProcessInfo.processInfo.systemUptime - start) * 1_000
        controller.prepare()
        #expect(constructions == 1 && presentations == 0)
        let panel = try #require(prepared)
        #expect(!panel.isVisible && !controller.isPresenting)
        #expect(panel.canChooseFiles && panel.canChooseDirectories && panel.allowsMultipleSelection)
        let clicked = ProcessInfo.processInfo.systemUptime
        #expect(controller.chooseFiles(in: store))
        let clickMS = (ProcessInfo.processInfo.systemUptime - clicked) * 1_000
        print("Import panel preparation: \(initializationMS) ms; prepared click dispatch (injected presenter): \(clickMS) ms")
        #expect(!controller.chooseFiles(in: store))
        #expect(presentations == 1 && constructions == 1)
        finish?(nil)
        #expect(!controller.isPresenting)
        #expect(controller.chooseFiles(in: store))
        #expect(presentations == 2 && constructions == 1)
        finish?(nil)
        #expect(store.state == before && store.repository.state == before)
        #expect(!store.showingImport && store.importURLs.isEmpty)
    }

    @Test func reusedPanelIgnoresOldCallbacksAndAcceptsOnlyTheCurrentSelection() async throws {
        let (root, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = store.state
        let current = root.appendingPathComponent("当前选择.txt")
        let stale = root.appendingPathComponent("过期选择.txt")
        var completions: [([URL]?) -> Void] = []
        let controller = MaterialImportController { _, _, completion in completions.append(completion) }
        controller.prepare()
        #expect(controller.chooseFiles(in: store))
        controller.cancel()
        #expect(controller.chooseFiles(in: store))
        completions[0]([stale])
        completions[0](nil)
        #expect(controller.isPresenting && !store.showingImport)
        completions[1]([current])
        completions[1]([stale])
        let deadline = Date().addingTimeInterval(1)
        while !store.showingImport, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(store.showingImport && store.importURLs == [current])
        #expect(!controller.isPresenting)
        #expect(store.state == before && store.repository.state == before)
    }

    @Test func busyEditsAndOtherSheetsRejectImportBeforeConstructingAPanel() throws {
        let (root, store) = try fixture()
        defer { store.beforeLeavingMaterial = nil; try? FileManager.default.removeItem(at: root) }
        var constructions = 0
        let controller = MaterialImportController(makePanel: { constructions += 1; return NSOpenPanel() })
        store.isBusy = true
        #expect(!controller.chooseFiles(in: store))
        store.isBusy = false; store.showingCourseEditor = true
        #expect(!controller.chooseFiles(in: store))
        store.showingCourseEditor = false; store.showingImport = true
        #expect(!controller.chooseFiles(in: store))
        store.showingImport = false; store.beforeLeavingMaterial = { false }
        #expect(!controller.chooseFiles(in: store))
        store.beforeLeavingMaterial = { store.isBusy = true; return true }
        #expect(!controller.chooseFiles(in: store))
        #expect(constructions == 0 && !controller.isPresenting)
    }

    @Test func librarySwitchAndCancelledPendingCompletionCannotShowImportSheet() async throws {
        let (root, store) = try fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var finish: (([URL]?) -> Void)?
        let controller = MaterialImportController { _, _, completion in finish = completion }
        #expect(controller.chooseFiles(in: store))
        finish?([root.appendingPathComponent("取消.txt")])
        controller.cancel()
        try await Task.sleep(for: .milliseconds(30))
        #expect(!store.showingImport && store.importURLs.isEmpty)
        #expect(controller.chooseFiles(in: store))
        store.repository = try LibraryRepository(root: root.appendingPathComponent("Other"))
        store.reload()
        finish?([root.appendingPathComponent("旧库.txt")])
        try await Task.sleep(for: .milliseconds(30))
        #expect(!store.showingImport && store.importURLs.isEmpty && !controller.isPresenting)
    }

    private func fixture() throws -> (URL, AppStore) {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("material-import-\(UUID())")
        let repository = try LibraryRepository(root: root.appendingPathComponent("Library"))
        return (root, AppStore(repository: repository, remembersLocation: false))
    }
}
