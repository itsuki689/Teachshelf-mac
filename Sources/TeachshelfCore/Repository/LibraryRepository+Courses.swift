import Foundation

extension LibraryState {
    public var coursesInSidebarOrder: [Course] {
        var remaining = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0) })
        let ordered = (sidebarCourseOrder ?? []).compactMap { remaining.removeValue(forKey: $0) }
        return ordered + courses.filter { remaining[$0.id] != nil }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

extension LibraryRepository {
    @discardableResult
    public func moveSidebarCourse(id: UUID, relativeTo targetID: UUID, after: Bool, visibleCourseIDs: Set<UUID>) throws -> Bool {
        guard id != targetID, visibleCourseIDs.contains(id), visibleCourseIDs.contains(targetID) else { return false }
        return try withLock {
            try synchronizeFileSystem()
            var next = snapshot
            var order = next.coursesInSidebarOrder.map(\.id)
            let visibleSlots = order.indices.filter { visibleCourseIDs.contains(order[$0]) }
            let original = visibleSlots.map { order[$0] }
            var visible = original.filter { $0 != id }
            guard visible.count < original.count, let target = visible.firstIndex(of: targetID) else { return false }
            visible.insert(id, at: after ? target + 1 : target)
            guard visible != original else { return false }
            // Replace only the slots present in the filtered sidebar.
            for (slot, courseID) in zip(visibleSlots, visible) { order[slot] = courseID }
            next.sidebarCourseOrder = order
            try saveSnapshot(next)
            return true
        }
    }

    public func saveCourse(_ course: Course) throws {
        try commit { state in
            var course = course
            if let existing = state.courses.first(where: { $0.id == course.id }) {
                course.storageDirectory = existing.storageDirectory
                course.materialRootName = existing.materialRootName
                course.isMissing = existing.isMissing
                if existing.name != course.name, let path = existing.storageDirectory {
                    let parent = String(path[..<path.lastIndex(of: "/")!])
                    course.storageDirectory = parent + "/" + MaterialStorageLayout.component(course.name, byteLimit: 120) + " [\(course.id)]"
                }
            }
            guard !course.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw LibraryError.invalidInput("请输入课程名称。") }
            if let folder = course.homeworkFolder,
               folder != state.courses.first(where: { $0.id == course.id })?.homeworkFolder {
                try validateMount(URL(fileURLWithPath: folder), for: course.id, in: state)
            }
            if let index = state.courses.firstIndex(where: { $0.id == course.id }) { state.courses[index] = course }
            else { state.courses.append(course) }
            for index in state.tasks.indices where state.tasks[index].courseID == course.id && !state.tasks[index].isArchived { state.tasks[index].courseNameSnapshot = course.name }
            for index in state.tasks.indices where !state.tasks[index].isArchived {
                for e in state.tasks[index].exceptions.indices where state.tasks[index].exceptions[e].details?.courseID == course.id {
                    state.tasks[index].exceptions[e].details?.courseNameSnapshot = course.name
                }
            }
        }
    }

    public func deleteCourse(id: UUID) throws {
        try commit { state in
            guard let course = state.courses.first(where: { $0.id == id }) else { throw LibraryError.missingRecord("课程") }
            state.courses.removeAll { $0.id == id }
            state.sidebarCourseOrder?.removeAll { $0 == id }
            state.teachingConnections.removeAll { $0.courseID == id }
            state.materialFolders.removeAll { $0.courseID == id }
            for index in state.materials.indices where state.materials[index].courseID == id {
                state.materials[index].folderID = nil
                state.materials[index].customOrder = nil
                state.materials[index].courseID = nil
            }
            for index in state.tasks.indices where state.tasks[index].courseID == id {
                state.tasks[index].courseID = nil
                if !state.tasks[index].isArchived || state.tasks[index].courseNameSnapshot == nil { state.tasks[index].courseNameSnapshot = course.name }
            }
            for index in state.tasks.indices {
                for e in state.tasks[index].exceptions.indices where state.tasks[index].exceptions[e].details?.courseID == id {
                    state.tasks[index].exceptions[e].details?.courseID = nil
                    if !state.tasks[index].isArchived || state.tasks[index].exceptions[e].details?.courseNameSnapshot == nil {
                        state.tasks[index].exceptions[e].details?.courseNameSnapshot = course.name
                    }
                }
            }
            for termIndex in state.timetableTerms.indices {
                for meetingIndex in state.timetableTerms[termIndex].meetings.indices where state.timetableTerms[termIndex].meetings[meetingIndex].courseID == id {
                    state.timetableTerms[termIndex].meetings[meetingIndex].courseID = nil
                }
                for index in state.timetableTerms[termIndex].reschedules.indices where state.timetableTerms[termIndex].reschedules[index].meeting.courseID == id {
                    state.timetableTerms[termIndex].reschedules[index].meeting.courseID = nil
                }
                for index in state.timetableTerms[termIndex].cancellations.indices where state.timetableTerms[termIndex].cancellations[index].savedReschedule?.meeting.courseID == id {
                    state.timetableTerms[termIndex].cancellations[index].savedReschedule?.meeting.courseID = nil
                }
            }
        }
    }

    public func archiveCourse(id: UUID, archived: Bool) throws {
        try commit { state in
            guard let index = state.courses.firstIndex(where: { $0.id == id }) else { throw LibraryError.missingRecord("课程") }
            state.courses[index].isArchived = archived
        }
    }

    func ensureCourse(_ id: UUID?) throws {
        if let id, !snapshot.courses.contains(where: { $0.id == id }) { throw LibraryError.missingRecord("课程") }
    }
}
