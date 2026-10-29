import SwiftUI
import TeachshelfCore

/// The day surface shows one civil date. Untimed deadlines never occupy the execution timeline.
struct ScheduleAgendaView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var selection: ScheduleSelection
    let onMeeting: (ScheduleMeetingContext) -> Void
    let onPlan: (PlanOccurrence) -> Void

    private var events: [PlanDisplayEvent] {
        ScheduleData.planEvents(on: selection.selectedDate, in: store.state, selection: selection)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(TimetableCalendar.formatted(selection.selectedDate, template: "MMM d EEEE"))
                                .font(.title2.weight(.semibold))
                            Text("\(events.filter { !$0.isDeadline }.count) 项安排 · \(events.filter(\.isDeadline).count) 个 DDL")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }.id("day-summary")
                    if events.isEmpty {
                        Text("这一天没有安排").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 24)
                    } else {
                        ForEach([ScheduleDaySection.allDay, .deadlines]) { section in
                            eventSection(section.title, events: events.filter { $0.daySection == section })
                                .id(section)
                        }
                    }
                    timedSection.id(ScheduleDaySection.timed)
                }.frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
            .onAppear { scrollToSelection(proxy) }
            .onChange(of: selection.agendaFocus) { _, _ in scrollToSelection(proxy) }
            .onChange(of: selection.selectedDate) { _, _ in scrollToSelection(proxy) }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        if let focus = selection.agendaFocus { proxy.scrollTo(focus, anchor: .top) }
        else { proxy.scrollTo("day-summary", anchor: .top) }
    }

    @ViewBuilder private func eventSection(_ title: String, events: [PlanDisplayEvent]) -> some View {
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(events) { event in PlanEventRow(event: event) { open(event) } }
            }
        }
    }

    private var timedSection: some View {
        let settings = store.state.scheduleCursor
        let timed = events.filter { $0.daySection == .timed }
        return ScheduleTimeReading(refresh: settings.refresh, launchedAt: store.scheduleLaunchedAt) { now in
            let showsCursor = settings.style != .hidden && TimetableCalendar.calendar.isDate(selection.selectedDate, inSameDayAs: now)
            if !timed.isEmpty || showsCursor {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ScheduleDaySection.timed.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(timed.filter { !showsCursor || $0.date <= now }) { event in
                        PlanEventRow(event: event) { open(event) }
                    }
                    if showsCursor {
                        ScheduleTimeCursor(settings: settings, date: now).padding(.vertical, 4)
                        ForEach(timed.filter { $0.date > now }) { event in
                            PlanEventRow(event: event) { open(event) }
                        }
                    }
                }
            }
        }
    }

    private func open(_ event: PlanDisplayEvent) {
        switch event.source {
        case .plan(let plan): onPlan(plan)
        case .course(let course):
            guard let term = store.state.timetableTerms.first(where: { $0.id == course.termID }) else { return }
            onMeeting(ScheduleMeetingContext(term: term, meeting: course.meeting, date: course.day,
                                            selectedDate: selection.selectedDate, originalDate: course.originalDate))
        }
    }
}
