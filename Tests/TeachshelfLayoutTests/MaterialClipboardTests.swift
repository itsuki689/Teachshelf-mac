import AppKit
import Foundation
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor struct MaterialClipboardTests {
    @Test func copiesManagedAndReferencedFilesAsFinderURLsWithoutChangingLibrary() throws {
        try withLibrary { repository, pasteboard, root in
            let managed = root.appendingPathComponent("库内文件.txt")
            let referenced = root.appendingPathComponent("引用文件.txt")
            try Data("managed".utf8).write(to: managed)
            try Data("referenced".utf8).write(to: referenced)
            _ = try repository.importFiles(urls: [managed], courseID: nil, category: "笔记", copy: true)
            _ = try repository.importFiles(urls: [referenced], courseID: nil, category: "笔记", copy: false)
            let before = repository.state
            let index = try Data(contentsOf: repository.root.appendingPathComponent("library.json"))
            let urls = try before.materials.map { try repository.resolveURL($0) }
            pasteboard.setString("previous clipboard", forType: .string)
            #expect(try MaterialClipboard.copy(Set(before.materials.map(\.id)), from: repository, to: pasteboard) == 2)
            let copied = try #require(pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])
            #expect(Set(copied) == Set(urls))
            #expect(copied.contains(referenced))
            #expect(!copied.contains(managed)) // A managed record copies its library file.
            #expect(repository.state == before)
            #expect(try Data(contentsOf: repository.root.appendingPathComponent("library.json")) == index)
            #expect(try String(contentsOf: urls[0], encoding: .utf8) == "managed")
            #expect(try String(contentsOf: referenced, encoding: .utf8) == "referenced")
        }
    }

    @Test func missingFilesAndStaleOrEmptySelectionsPreservePreviousClipboard() throws {
        try withLibrary { repository, pasteboard, root in
            let source = root.appendingPathComponent("missing.txt")
            try Data("file".utf8).write(to: source)
            _ = try repository.importFiles(urls: [source], courseID: nil, category: "笔记", copy: true)
            let material = try #require(repository.state.materials.first)
            try FileManager.default.removeItem(at: repository.resolveURL(material))
            pasteboard.setString("keep this clipboard", forType: .string)
            let changeCount = pasteboard.changeCount
            #expect(throws: LibraryError.self) { try MaterialClipboard.copy([material.id], from: repository, to: pasteboard) }
            #expect(throws: LibraryError.self) { try MaterialClipboard.copy([UUID()], from: repository, to: pasteboard) }
            #expect(try MaterialClipboard.copy([], from: repository, to: pasteboard) == 0)
            #expect(pasteboard.changeCount == changeCount)
            #expect(pasteboard.string(forType: .string) == "keep this clipboard")
        }
    }

    private func withLibrary(_ action: (LibraryRepository, NSPasteboard, URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Teachshelf-copy-\(UUID())")
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally(); try? FileManager.default.removeItem(at: root) }
        let repository = try LibraryRepository(root: root.appendingPathComponent("Library"))
        try action(repository, pasteboard, root)
    }
}
