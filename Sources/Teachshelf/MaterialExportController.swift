import AppKit
import UniformTypeIdentifiers
import TeachshelfCore

/// Own the asynchronous save panel so duplicate clicks and stale callbacks cannot export twice.
@MainActor final class MaterialExportController {
    typealias PanelPresenter = (NSSavePanel, NSWindow?, @escaping (URL?) -> Void) -> Void
    private let presentPanel: PanelPresenter
    private(set) var panel: NSSavePanel?

    init(presentPanel: PanelPresenter? = nil) {
        self.presentPanel = presentPanel ?? Self.presentNativePanel
    }

    @discardableResult func chooseDestination(for ids: Set<UUID>, in store: AppStore) -> Bool {
        let repository = store.repository
        func eligible() -> Bool {
            !store.isBusy && self.panel == nil && store.repository === repository && !ids.isEmpty
                && ids.isSubset(of: Set(store.state.materials.map(\.id)))
                && !store.showingImport && !store.showingCourseEditor && !store.showingTeachingWebsite
                && store.toolbarPlanDraft == nil
        }
        guard eligible() else { return false }
        let parent = NSApp.keyWindow ?? NSApp.mainWindow
        guard parent?.attachedSheet == nil, parent?.sheetParent == nil,
              store.beforeLeavingMaterial?() != false, eligible() else { return false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = (store.currentCourseID.map(store.courseName) ?? "课程资料") + ".zip"
        panel.message = "导出所选 \(ids.count) 份资料，保留课程文件夹分组"
        self.panel = panel
        presentPanel(panel, parent) { [weak self, weak store, weak panel] target in
            guard let self, let panel, self.panel === panel else { return }
            guard let target else { self.panel = nil; return }
            // Let AppKit finish dismissing the sheet before publishing the busy state.
            Task { @MainActor [weak self, weak store] in
                await Task.yield()
                guard let self, self.panel === panel else { return }
                self.panel = nil
                guard let store, store.repository === repository, !store.isBusy else { return }
                await store.runOperation("正在生成 ZIP…") {
                    try repository.exportMaterials(ids: ids, to: target)
                    return "已导出 \(ids.count) 份资料到 \(target.lastPathComponent)"
                }
            }
        }
        return true
    }

    func cancel() {
        let previous = panel
        panel = nil
        previous?.cancel(nil)
    }

    private static func presentNativePanel(_ panel: NSSavePanel, parent: NSWindow?, completion: @escaping (URL?) -> Void) {
        let finished: (NSApplication.ModalResponse) -> Void = { [weak panel] response in
            completion(response == .OK ? panel?.url : nil)
        }
        if let parent { panel.beginSheetModal(for: parent, completionHandler: finished) }
        else { panel.begin(completionHandler: finished) }
    }
}
