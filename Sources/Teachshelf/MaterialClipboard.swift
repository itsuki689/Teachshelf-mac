import AppKit
import TeachshelfCore

@MainActor enum MaterialClipboard {
    @discardableResult
    static func copy(_ ids: Set<UUID>, from repository: LibraryRepository, to pasteboard: NSPasteboard = .general) throws -> Int {
        guard !ids.isEmpty else { return 0 }
        let materials = repository.state.materials.filter { ids.contains($0.id) }
        guard materials.count == ids.count else { throw LibraryError.missingRecord("资料") }
        // Resolve the entire selection before replacing the user's clipboard.
        let urls = try materials.map { try repository.resolveURL($0) }
        pasteboard.clearContents()
        guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else {
            throw LibraryError.invalidInput("无法拷贝资料，请重试。")
        }
        return urls.count
    }
}
