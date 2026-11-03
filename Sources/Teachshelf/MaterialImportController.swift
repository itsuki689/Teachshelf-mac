import AppKit
import TeachshelfCore

/// Keep the file service connection ready before the first import click.
@MainActor final class MaterialImportController {
    typealias PanelPresenter = (NSOpenPanel, NSWindow?, @escaping ([URL]?) -> Void) -> Void
    private let makePanel: () -> NSOpenPanel
    private let presentPanel: PanelPresenter
    private var panel: NSOpenPanel?
    private var preparing = false
    private var requestID: UUID?
    var isPresenting: Bool { requestID != nil }

    init(makePanel: @escaping () -> NSOpenPanel = { NSOpenPanel() }, presentPanel: PanelPresenter? = nil) {
        self.makePanel = makePanel
        self.presentPanel = presentPanel ?? Self.presentNativePanel
    }

    // NSOpenPanel initialization synchronously connects to the system file service.
    // Do this before the main window appears, without displaying a panel or choosing files.
    func prepare() {
        guard panel == nil, !preparing else { return }
        preparing = true
        defer { preparing = false }
        let value = makePanel()
        value.canChooseFiles = true
        value.canChooseDirectories = true
        value.allowsMultipleSelection = true
        value.message = "选择资料文件或文件夹"
        panel = value
    }

    @discardableResult func chooseFiles(in store: AppStore) -> Bool {
        let repository = store.repository
        func eligible() -> Bool {
            store.repository === repository && !store.isBusy && !store.showingImport
                && !store.showingCourseEditor && !store.showingTeachingWebsite && store.toolbarPlanDraft == nil
        }
        guard !isPresenting, !preparing, eligible() else { return false }
        let parent = NSApp.keyWindow ?? NSApp.mainWindow
        guard parent?.attachedSheet == nil, parent?.sheetParent == nil,
              store.beforeLeavingMaterial?() != false, !isPresenting, eligible() else { return false }
        let id = UUID()
        requestID = id
        // Fallback for callers without an app window (e.g. a menu during launch).
        prepare()
        guard requestID == id else { return false }
        guard eligible(), let panel else { requestID = nil; return false }
        var finished = false
        presentPanel(panel, parent) { [weak self, weak store] urls in
            guard let self, self.requestID == id, !finished else { return }
            finished = true
            guard let urls, !urls.isEmpty else { self.requestID = nil; return }
            Task { @MainActor [weak self, weak store] in
                await Task.yield()
                guard let self, self.requestID == id else { return }
                self.requestID = nil
                guard let store, store.repository === repository, !store.isBusy, !store.showingImport,
                      !store.showingCourseEditor, !store.showingTeachingWebsite, store.toolbarPlanDraft == nil else { return }
                store.importURLs = urls
                store.showingImport = true
            }
        }
        return true
    }

    func cancel() {
        guard isPresenting else { return }
        requestID = nil
        panel?.cancel(nil)
    }

    private static func presentNativePanel(_ panel: NSOpenPanel, parent: NSWindow?, completion: @escaping ([URL]?) -> Void) {
        let finished: (NSApplication.ModalResponse) -> Void = { [weak panel] response in
            completion(response == .OK ? panel?.urls : nil)
        }
        if let parent { panel.beginSheetModal(for: parent, completionHandler: finished) }
        else { panel.begin(completionHandler: finished) }
    }
}
