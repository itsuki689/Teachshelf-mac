import SwiftUI
import AppKit

@main struct TeachshelfApp: App {
    @NSApplicationDelegateAdaptor(TeachshelfAppDelegate.self) private var delegate
    @StateObject private var store = AppStore.bootstrap()

    var body: some Scene {
        WindowGroup("Teachshelf") {
            ContentView().appTheme().appAppearance().environmentObject(store)
                .onAppear {
                    delegate.store = store
                    store.materialImport.prepare()
                    NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
                }
        }
        .defaultSize(width: 1260, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建课程") { store.courseToEdit = nil; store.showingCourseEditor = true }.keyboardShortcut("n")
                Button("导入资料…") { store.chooseImport() }.keyboardShortcut("o")
                Divider()
                Button("打开资料库文件夹") { store.openURL(store.repository.root) }
            }
            CommandGroup(after: .saveItem) {
                Button("保存资料信息") { NotificationCenter.default.post(name: .saveMaterial, object: nil) }.keyboardShortcut("s")
                    .disabled(store.selectedMaterial == nil)
            }
            CommandMenu("前往") {
                Button("全局搜索…") {
                    store.workspaceSearchQuery = ""
                    store.showingWorkspaceSearch = true
                }.keyboardShortcut("k")
                    .disabled(store.isBusy)
                Divider()
                Button("后退") { store.goBack() }.keyboardShortcut("[")
                    .disabled(!store.canGoBack || store.isBusy)
                Button("前进") { store.goForward() }.keyboardShortcut("]")
                    .disabled(!store.canGoForward || store.isBusy)
            }
            CommandMenu("资料") {
                Button("打开") { if let m = store.selectedMaterial { store.openMaterial(m) } }.keyboardShortcut(.return, modifiers: .command)
                Button("快速查看") { if let m = store.selectedMaterial { QuickLookController.shared.show(try? store.repository.resolveURL(m)) } }.keyboardShortcut("y")
                Button("在 Finder 中显示") { if let m = store.selectedMaterial, let url = try? store.repository.resolveURL(m) { store.revealURL(url) } }
                Divider()
                Button("收藏 / 取消收藏") { if let m = store.selectedMaterial { store.favorite(m) } }
                Button("移除所选记录…") { store.removeMaterials(store.selectedMaterialIDs) }.disabled(store.selectedMaterialIDs.isEmpty)
                Divider()
                Button("撤销计划删除") { store.undoTaskDeletion() }.keyboardShortcut("z", modifiers: [.command, .option]).disabled(!store.canUndoTaskDeletion)
            }
        }
        Settings {
            SettingsWorkspace().appTheme().appAppearance().environmentObject(store)
                .frame(width: 650, height: 600)
        }
    }
}

@MainActor final class TeachshelfAppDelegate: NSObject, NSApplicationDelegate {
    weak var store: AppStore?
    private var waitingToQuit = false
    func applicationDidBecomeActive(_ notification: Notification) {
        store?.requestFileSystemSync()
        store?.reminderController?.requestRefresh()
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if store?.editingReminderCounts.isEmpty == false {
            let alert = NSAlert(); alert.messageText = "提醒规则正在编辑"; alert.informativeText = "请先保存或关闭提醒编辑窗口，再退出课屿。"; alert.runModal()
            return .terminateCancel
        }
        if store?.isBusy == true {
            let alert = NSAlert(); alert.messageText = "正在处理文件"; alert.informativeText = "请等待当前操作完成后退出。"; alert.runModal()
            return .terminateCancel
        }
        guard store?.beforeLeavingMaterial?() != false else { return .terminateCancel }
        guard let store else { return .terminateNow }
        store.assistant.stop()
        waitingToQuit = true
        Task { [weak self] in
            await store.reminderController?.stop()
            await store.flushAppearance()
            await store.flushTeachingLogin()
            await store.flushAppearance()
            self?.finishQuit(sender)
        }
        // A stalled WebKit cookie process must not prevent an otherwise safe quit.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            await store.flushAppearance()
            self?.finishQuit(sender)
        }
        return .terminateLater
    }
    private func finishQuit(_ sender: NSApplication) {
        guard waitingToQuit else { return }
        waitingToQuit = false; sender.reply(toApplicationShouldTerminate: true)
    }
}

extension Notification.Name {
    static let saveMaterial = Notification.Name("Teachshelf.saveMaterial")
}
