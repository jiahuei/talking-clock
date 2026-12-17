import AlarmCore
import AlarmKit
import SwiftUI

struct MainView: View {
    @Bindable var store: AlarmStore
    let audio: AlarmAudio
    @Bindable var session: AnnouncementSession
    @Bindable var timer: TimerStore
    @State private var editing: AlarmRecord?
    @State private var deleting: AlarmRecord?
    @State private var cancelling: AlarmRecord?
    @State private var authorizationDenied = AlarmManager.shared.authorizationState == .denied
    @State private var sky = SkyModel()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TabView {
            ClockView(audio: audio, session: session, sheetScheme: scheme)
                .tabItem { Label("Clock", systemImage: "clock") }
            alarmScreen.tabItem { Label("Alarm", systemImage: "alarm") }
            TimerView(timer: timer, session: session, sheetScheme: scheme)
                .tabItem { Label("Timer", systemImage: "timer") }
        }
        // Applying toolbarColorScheme to the tab bar masks the selected tint on iPhone.
        // Match the bar to the sky while keeping the original scheme for the sheets.
        .environment(\.colorScheme, sky.tokens.lightText ? .dark : .light)
        .tint(sky.tokens.accentText.color)
        .environment(sky)
        .task(id: scheme) { await sky.follow(dark: scheme == .dark) }
        .sheet(item: $editing) { alarm in AlarmEditor(alarm: alarm, store: store, audio: audio) }
        .fullScreenCover(isPresented: Binding(get: { !store.ringing.isEmpty }, set: { _ in })) {
            if let alarm = store.ringing.first { RingingView(alarm: alarm, store: store) }
        }
        .alarmDeleteConfirmation(for: $deleting, store: store)
        .confirmationDialog(
            cancelling.map { "Cancel the \(haloTime($0.fireDate ?? $0.displayDate())) snooze?" } ?? "Cancel snooze?",
            isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } }),
            titleVisibility: .visible
        ) {
            if let child = cancelling {
                Button("Keep snooze", role: .cancel) { cancelling = nil }
                Button("Cancel snooze", role: .destructive) { Task { _ = await store.delete(child) } }
            }
        } message: {
            if let child = cancelling,
                let parent = store.records.first(where: { $0.id == child.parentID }),
                !parent.weekdays.isEmpty, parent.isEnabled
            {
                Text("\(parent.label) will still ring at its next scheduled time.")
            } else {
                Text("This alarm won't ring again.")
            }
        }
        .alert(
            "Alarm needs attention",
            isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })
        ) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .alert(
            "Speech needs attention",
            isPresented: Binding(
                get: { session.errorMessage != nil || session.clock.errorMessage != nil },
                set: {
                    if !$0 {
                        session.errorMessage = nil
                        session.clock.errorMessage = nil
                    }
                })
        ) {
            Button("OK") { session.errorMessage = nil }
        } message: {
            Text(session.errorMessage ?? session.clock.errorMessage ?? "")
        }
        .task {
            for await state in AlarmManager.shared.authorizationUpdates {
                authorizationDenied = state == .denied
                store.refresh()
            }
        }
    }

    private var alarmScreen: some View {
        SkyScreen {
            HaloPage {
                HStack(alignment: .bottom) {
                    Text("Alarms").haloFont(.serif, 46, weight: 300, tracking: -0.02, lineHeight: 1)
                        .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                    Spacer()
                    HaloIconButton(title: "Add alarm", systemImage: "plus") { editing = AlarmRecord() }
                }.padding(.horizontal, 2).padding(.top, 2).padding(.bottom, 18)
                VStack(spacing: 10) {
                    status
                    // Relative times such as "in 9 min" count down without a store change.
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        VStack(spacing: 10) {
                            nextAlarm(at: context.date)
                            if !store.primaryAlarms.isEmpty { alarmList(at: context.date) }
                        }
                    }
                    if store.primaryAlarms.isEmpty {
                        ContentUnavailableView {
                            Label("No alarms yet", systemImage: "alarm")
                        } description: {
                            Text("Add an alarm to hear the time when it rings.")
                        } actions: {
                            Button("Create an alarm") { editing = AlarmRecord() }
                                .buttonStyle(HaloButtonStyle(primary: true)).frame(maxWidth: 240)
                        }
                    }
                    if store.isBusy { ProgressView("Preparing alarm…") }
                }
                Spacer(minLength: 0)
            }.disabled(store.isBusy)
        }
    }

    private func nextAlarm(at date: Date) -> some View {
        GlassPanel(padding: EdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Next alarm").haloLabel().padding(.bottom, 12)
                if let (alarm, next) = store.nextAlarm(after: date) {
                    HaloInlineTime(date: next, size: 54, weight: 280, periodSize: 24, opticalSize: 72)
                    Text(
                        "\(alarm.label)\(alarm.parentID == nil ? "" : ", snoozed"), \(DisplayDuration.until(next.timeIntervalSince(date)))"
                    ).haloFont(.serif, 18, weight: 350, italic: true).padding(.top, 4)
                } else {
                    Text("None").haloFont(.serif, 54, weight: 280, tracking: -0.02, lineHeight: 1, opticalSize: 72)
                    Text("Turn on an alarm below").haloFont(.serif, 18, weight: 350, italic: true).padding(.top, 4)
                }
            }
        }
    }

    private func alarmList(at date: Date) -> some View {
        GlassPanel(padding: EdgeInsets(), radius: 26) {
            VStack(spacing: 0) {
                ForEach(store.primaryAlarms) { alarm in
                    if alarm.id != store.primaryAlarms.first?.id {
                        Rectangle().fill(sky.tokens.hairline).frame(height: 1)
                    }
                    alarmRow(alarm)
                    ForEach(store.records.filter { $0.parentID == alarm.id }) { child in
                        snoozeRow(child, at: date)
                    }
                }
            }
        }
    }

    private func alarmRow(_ alarm: AlarmRecord) -> some View {
        // A snooze replaces the ringing state on its parent row.
        let ringing =
            store.ringing.contains(where: { $0.id == alarm.id })
            && !store.records.contains(where: { $0.parentID == alarm.id })
        return HStack(spacing: 12) {
            Button {
                editing = alarm
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HaloInlineTime(date: alarm.displayDate(), size: 34, weight: 300, periodSize: 17)
                        .opacity(store.isScheduled(alarm) ? 1 : 0.4)
                    (Text("\(alarm.label), \(alarm.repeatDescription().lowercased())")
                        + (ringing
                            ? Text(", ") + Text("ringing now").fontWeight(.semibold).foregroundStyle(.tint) : Text("")))
                        .haloLabel().multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Edit \(alarm.label), \(haloTime(alarm.displayDate()))")
            Toggle(
                "\(alarm.label) alarm",
                isOn: Binding(
                    get: { store.isScheduled(alarm) },
                    set: { enabled in
                        var updated = alarm
                        updated.isEnabled = enabled
                        Task { _ = await store.save(updated) }
                    })
            ).toggleStyle(HaloToggleStyle())
        }.padding(.vertical, 10).padding(.horizontal, 16)
            .contextMenu { Button("Delete alarm", systemImage: "trash", role: .destructive) { deleting = alarm } }
    }

    private func snoozeRow(_ child: AlarmRecord, at date: Date) -> some View {
        let fireDate = child.fireDate ?? child.displayDate()
        return HStack(spacing: 10) {
            Image(systemName: "arrow.turn.down.right").font(.system(size: 15, weight: .medium)).foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Snoozed until \(haloTime(fireDate))").haloFont(.sans, 15, weight: 500)
                Text(DisplayDuration.until(fireDate.timeIntervalSince(date))).haloLabel()
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancel") { cancelling = child }.buttonStyle(HaloMiniButtonStyle())
        }.padding(.top, 9).padding(.bottom, 11).padding(.leading, 18).padding(.trailing, 14)
            .background(sky.tokens.accent.color.opacity(0.1))
            .overlay(alignment: .top) {
                HaloLine().stroke(sky.tokens.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
            }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
    @ViewBuilder private var status: some View {
        if store.storageFailed {
            Label(
                "Saved alarms could not be read. Your data is preserved; changes are disabled.",
                systemImage: "externaldrive.badge.exclamationmark"
            )
            .font(.subheadline).foregroundStyle(.red)
        } else if store.needsRecovery {
            VStack(alignment: .leading, spacing: 10) {
                Label(
                    "An alarm change is unfinished",
                    systemImage: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                Text("Retry to finish saving and synchronize your alarms.").font(.subheadline).foregroundStyle(
                    .secondary)
                Button("Retry sync") { Task { await store.retry() } }.buttonStyle(.bordered)
                Button("Discard change", role: .destructive) { Task { await store.discardChange() } }
                    .font(.subheadline)
            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(
                .orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
        }
        if authorizationDenied {
            VStack(alignment: .leading, spacing: 8) {
                Label("Alarm access is off", systemImage: "bell.slash")
                Text("Allow alarms in Settings, then turn your alarms back on.").font(.subheadline)
                Button("Open Settings") { openSettings() }
            }.padding().background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
        }
    }

}

private struct RingingView: View {
    let alarm: AlarmRecord
    @Bindable var store: AlarmStore
    @State private var sky: SkyModel
    @Environment(\.colorScheme) private var scheme

    init(alarm: AlarmRecord, store: AlarmStore) {
        self.alarm = alarm
        self.store = store
        _sky = State(initialValue: SkyModel(minute: Double(alarm.hour * 60 + alarm.minute)))
    }

    var body: some View {
        SkyScreen {
            HaloPage(bottom: 8) {
                Label {
                    Text("Alarm")
                } icon: {
                    Image(systemName: "bell.fill").font(.system(size: 17))
                }.labelStyle(HaloHeaderLabelStyle()).haloFont(.sans, 20, weight: 500, tracking: -0.01)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                Spacer(minLength: 16)
                Text(alarm.label).haloFont(.serif, 34, weight: 350, italic: true).multilineTextAlignment(.center)
                    .padding(.bottom, 26)
                HaloRing(progress: 1, glow: 0.22, breath: 0.9) {
                    HaloTime(date: alarm.displayDate(), periodSize: 22)
                }
                Text(SpokenTime.alarm(alarm)).haloFont(.sans, 18, weight: 400).foregroundStyle(sky.tokens.secondary)
                    .multilineTextAlignment(.center).padding(.top, 30)
                Spacer(minLength: 24)
                HStack(spacing: 10) {
                    Button("Snooze \(alarm.snoozeMinutes) min") { Task { _ = await store.snooze(alarm) } }
                        .buttonStyle(HaloButtonStyle())
                    Button("Stop") { Task { _ = await store.stop(alarm) } }
                        .buttonStyle(HaloButtonStyle(primary: true))
                }.disabled(store.isBusy)
                if let error = store.errorMessage { Text(error).haloLabel().padding(.top, 8) }
            }
        }
        .environment(sky)
        .task(id: scheme) { await sky.follow(dark: scheme == .dark) }
        .interactiveDismissDisabled()
    }
}

/// The ringing screen's header: an icon 8 points before its title.
private struct HaloHeaderLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
            configuration.title
        }
    }
}

extension View {
    /// Confirms deleting an alarm and names it, so every delete path asks the same question.
    func alarmDeleteConfirmation(
        for alarm: Binding<AlarmRecord?>, store: AlarmStore, completion: @escaping (Bool) -> Void = { _ in }
    ) -> some View {
        confirmationDialog(
            alarm.wrappedValue.map { "Delete \(haloTime($0.displayDate())) alarm?" } ?? "Delete alarm?",
            isPresented: Binding(get: { alarm.wrappedValue != nil }, set: { if !$0 { alarm.wrappedValue = nil } }),
            titleVisibility: .visible, presenting: alarm.wrappedValue
        ) { record in
            Button("Cancel", role: .cancel) { alarm.wrappedValue = nil }
            Button("Delete alarm", role: .destructive) {
                Task { completion(await store.delete(record)) }
            }
        } message: { record in
            Text("\(record.label), \(record.repeatDescription().lowercased()).")
        }
    }
}
