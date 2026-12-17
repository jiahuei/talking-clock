import AlarmCore
import SwiftUI

struct ClockView: View {
    let audio: AlarmAudio
    @Bindable var session: AnnouncementSession
    let sheetScheme: ColorScheme
    @State private var showingAbout = false
    private var clock: ClockAnnouncements { session.clock }

    var body: some View {
        SkyScreen {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HaloPage {
                    HStack {
                        Text(context.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                            .haloFont(.sans, 20, weight: 500, tracking: -0.01).lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        HaloIconButton(title: "About", systemImage: "info.circle", diameter: 36) { showingAbout = true }
                            .padding(.trailing, -8)
                    }.frame(minHeight: 40)
                    Spacer(minLength: 16)
                    Button {
                        speak()
                    } label: {
                        HaloRing(progress: progress(at: context.date), glow: audio.isSpeaking ? 0.30 : 0) {
                            HaloTime(date: context.date)
                        }
                    }.buttonStyle(.plain).accessibilityLabel(phrase(at: context.date, introduction: true))
                        .accessibilityHint("Say the time")
                    Text(phrase(at: context.date, introduction: false))
                        .haloFont(.serif, 24, weight: 350, italic: true, lineHeight: 1.2)
                        .multilineTextAlignment(.center).frame(maxWidth: 288).padding(.top, 20)
                    Spacer(minLength: 20)
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Speak the time every").haloLabel().padding(.horizontal, 4).padding(.bottom, 8)
                            ClockIntervalPicker(clock: clock)
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 0) {
                                    if let next = clock.next {
                                        Text("Next at \(haloTime(next))")
                                        Text(DisplayDuration.until(next.timeIntervalSince(context.date))).haloLabel()
                                    } else if clock.minutes > 0 {
                                        Text("Preparing announcements…")
                                    } else {
                                        Text("Speaking is off")
                                        Text("Tap the time to hear it").haloLabel()
                                    }
                                }.haloFont(.sans, 15, weight: 400, lineHeight: 1.3).padding(.leading, 4)
                                Spacer(minLength: 0)
                                speakButton
                            }.padding(.top, 12)
                            if clock.minutes > 0 {
                                Text(
                                    clock.hasActivity
                                        ? "Background speech is on. Choose Off or stop from the Live Activity."
                                        : "Live Activity unavailable. Keep the app open for announcements."
                                ).haloLabel().fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                                    .padding(.top, 10)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingAbout) { AboutView(audio: audio).haloSystemSheet(sheetScheme) }
    }

    private var speakButton: some View {
        Button(audio.isSpeaking ? "Stop" : "Say the time") {
            if audio.isSpeaking { audio.stop() } else { speak() }
        }.buttonStyle(SpeakButtonStyle(speaking: audio.isSpeaking))
            .accessibilityLabel(audio.isSpeaking ? "Stop" : "Say the time")
    }

    private func speak() {
        Task { do { try await audio.speakNow() } catch { session.errorMessage = error.localizedDescription } }
    }

    private func phrase(at date: Date, introduction: Bool) -> String {
        SpokenTime.clock(
            hour: Calendar.current.component(.hour, from: date),
            minute: Calendar.current.component(.minute, from: date), includesIntroduction: introduction)
    }

    private func progress(at date: Date) -> Double {
        guard let next = clock.next, clock.minutes > 0 else { return 0 }
        return 1 - next.timeIntervalSince(date) / Double(clock.minutes * 60)
    }
}

// Keep the segmented control's binding stable while the timeline redraws every second.
private struct ClockIntervalPicker: View {
    let clock: ClockAnnouncements

    var body: some View {
        HaloSegmented(
            title: "Speak the time every", selection: Binding(get: { clock.minutes }, set: clock.select),
            options: IntervalScheduler.clockMinutes.map { ("\($0) min", $0) } + [("Off", 0)])
    }
}

/// The 58-point accent circle: a waveform to speak, or a stop square while speaking.
private struct SpeakButtonStyle: ButtonStyle {
    let speaking: Bool
    @Environment(\.halo) private var palette
    func makeBody(configuration: Configuration) -> some View {
        Image(systemName: speaking ? "stop.fill" : "waveform").font(
            .system(size: speaking ? 18 : 22, weight: .semibold)
        )
        .foregroundStyle(palette.onAccent.color).frame(width: 58, height: 58)
        .background(palette.accent.color, in: Circle())
        .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct AboutView: View {
    let audio: AlarmAudio
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("How it speaks") {
                    Text(
                        "Choose an interval in Clock to hear the time. With a Live Activity, Clock can speak while locked. Quitting the app stops announcements. Keep the app open for Timer interval speech."
                    )
                    Text("System alarms use a recording of their scheduled time and label. Open the app to snooze.")
                    Text(
                        "Use your iPhone's alarm volume, and test an alarm with your iPhone locked before relying on it."
                    )
                }
                Section("Private by design") {
                    Text("Everything stays on your iPhone. No account, no tracking.")
                    NavigationLink("Privacy Policy") {
                        ScrollView {
                            Text(
                                "Talking Clock stores alarms and generated speech on your device. It does not collect analytics, create accounts, or send your alarm data to a server. Deleting the app removes its local data. Support links open GitHub in your browser, where GitHub's privacy policy applies."
                            )
                            .padding()
                        }.navigationTitle("Privacy Policy")
                    }
                    Link("Support", destination: URL(string: "https://github.com/jiahuei/talking-clock/issues")!)
                }
                #if DEBUG
                    // Debug builds only, and kept out of the simulator screenshots.
                    if ProcessInfo.processInfo.environment["SCREENSHOT_SCENARIO"] == nil {
                        Section("Debug") {
                            NavigationLink("Alarm sound test") { AlarmSoundTestView(audio: audio) }
                        }
                    }
                #endif
            }.navigationTitle("About")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.presentationDetents([.large])
    }
}
