import Foundation
import Testing
@testable import TeachshelfCore

struct ScheduleCursorSettingsTests {
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWQAAAABJRU5ErkJggg==")!

    @Test func minuteRefreshReusesTheExistingStoredValueAndKeepsLaunchOnlyChoice() throws {
        let decoder = JSONDecoder(), encoder = JSONEncoder()
        #expect(try decoder.decode(ScheduleCursorRefresh.self, from: Data("\"tenMinutes\"".utf8)) == .everyMinute)
        #expect(try encoder.encode(ScheduleCursorRefresh.everyMinute) == Data("\"tenMinutes\"".utf8))
        #expect(try decoder.decode(ScheduleCursorRefresh.self, from: Data("\"onLaunch\"".utf8)) == .onLaunch)
        #expect(ScheduleCursorSettings.default.refresh == .everyMinute)
    }

    @Test func olderLibraryLoadsDefaultsWithoutRewritingRecordsOrIndex() throws {
        let root = sandbox(); defer { try? FileManager.default.removeItem(at: root) }
        let expected: LibraryState
        do {
            let repository = try LibraryRepository(root: root)
            try repository.saveTask(StudyTask(title: "保留原有计划"))
            expected = repository.state
        }
        let index = root.appendingPathComponent("library.json")
        var document = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
        document.removeValue(forKey: "scheduleCursor")
        let bytes = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
        try bytes.write(to: index)
        let reopened = try LibraryRepository(root: root)
        #expect(reopened.state == expected)
        #expect(reopened.state.scheduleCursor == .default)
        #expect(try Data(contentsOf: index) == bytes)
    }

    @Test func avatarAndChoicesSurviveReopeningBackupRestoreAndMigration() throws {
        let parent = sandbox(); defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("Library")
        var expected: LibraryState
        do {
            let repository = try LibraryRepository(root: root)
            try repository.saveTask(StudyTask(title: "设置不改动计划"))
            var settings = ScheduleCursorSettings(style: .avatar, colorHex: "336699", refresh: .onLaunch, avatarPNG: png)
            try repository.saveScheduleCursor(settings)
            settings.colorHex = "#336699"
            expected = repository.state
            #expect(expected.scheduleCursor == settings)
            let backup = parent.appendingPathComponent("Cursor.teachshelfbackup")
            try repository.backup(to: backup)
            try repository.saveScheduleCursor(.init(style: .hidden))
            try repository.restore(from: backup)
            #expect(repository.state == expected)
            let migrated = parent.appendingPathComponent("Migrated")
            try repository.copyLibrary(to: migrated)
            #expect(try LibraryRepository(root: migrated).state == expected)
            settings.style = .hidden
            try repository.saveScheduleCursor(settings)
            expected.scheduleCursor = settings
        }
        #expect(try LibraryRepository(root: root).state == expected) // Hiding retains the custom avatar/color.
    }

    @Test func invalidSettingsLeaveCurrentLibraryAndBackupBytesUntouched() throws {
        let root = sandbox(); defer { try? FileManager.default.removeItem(at: root) }
        let repository = try LibraryRepository(root: root)
        try repository.saveTask(StudyTask(title: "原有计划"))
        let before = repository.state
        let index = root.appendingPathComponent("library.json"), backup = root.appendingPathComponent("library.json.bak")
        let bytes = try Data(contentsOf: index), backupBytes = try Data(contentsOf: backup)
        for invalid in [ScheduleCursorSettings(colorHex: "not-a-color"),
                        ScheduleCursorSettings(avatarPNG: Data("not an image".utf8)),
                        ScheduleCursorSettings(avatarPNG: png + Data(repeating: 0, count: ScheduleCursorSettings.maximumAvatarBytes))] {
            #expect(throws: LibraryError.self) { try repository.saveScheduleCursor(invalid) }
            #expect(repository.state == before)
            #expect(try Data(contentsOf: index) == bytes)
            #expect(try Data(contentsOf: backup) == backupBytes)
        }
    }

    private func sandbox() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Teachshelf-cursor-\(UUID())")
    }
}
