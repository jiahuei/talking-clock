import AlarmCore
import SwiftUI

struct TimerView: View {
    @Bindable var timer: TimerStore
    @Bindable var session: AnnouncementSession
    @Environment(\.scenePhase) private var phase
    @State private var custom = false
    @State private var usesCustom = false
    @Environment(SkyModel.self) private var sky
    private var palette: SkyTokens { sky.tokens }

    var body: some View {
        SkyScreen {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = timer.countdown.remaining(at: context.date)
                HaloPage {
                    HStack(alignment: .bottom) {
                        Text("Timer").haloFont(.serif, 46, weight: 300, tracking: -0.02, lineHeight: 1)
                            .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(timer.countdown.state.rawValue.capitalized).haloFont(.sans, 15, weight: 400)
                            .foregroundStyle(palette.secondary).padding(.bottom, 6)
                    }.padding(.horizontal, 2).padding(.top, 2).padding(.bottom, 18)
                    // Equal space above the ring and below the chips centres them between the title and the card.
                    Spacer(minLength: 0)
                    HaloRing(progress: Double(remaining) / Double(timer.countdown.duration), diameter: 272) {
                        VStack(spacing: 6) {
                            Text(digits(remaining))
                                .haloFont(
                                    .serif, 92, weight: 280, tracking: -0.035, lineHeight: 0.9, opticalSize: 72,
                                    scales: false
                                )
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.3)
                            ViewThatFits(in: .horizontal) {
                                Text("of \(DisplayDuration.long(timer.countdown.duration))")
                                Text("of \(DisplayDuration.short(timer.countdown.duration))")
                            }.haloFont(.serif, 20, weight: 350, italic: true).foregroundStyle(palette.secondary)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }.frame(maxWidth: 272 * 0.78).accessibilityElement(children: .ignore)
                            .accessibilityLabel(
                                "\(SpokenTime.remaining(remaining)) Of \(DisplayDuration.long(timer.countdown.duration))."
                            )
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { presets }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 5)], spacing: 5) { presets }
                    }.padding(.top, 20).disabled(timer.countdown.state == .running || timer.isBusy)
                    Spacer(minLength: 0)
                    GlassPanel {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Say what's left every").haloLabel().padding(.horizontal, 4).padding(.bottom, 8)
                            HaloSegmented(
                                title: "Say what's left every", selection: $session.timerInterval,
                                options: [("30 s", 30), ("1 min", 60), ("5 min", 300)])
                            Text("Keep the app open for interval speech. The final alert uses the system alarm.")
                                .haloLabel().fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                                .padding(.top, 10)
                        }
                    }.padding(.top, 16)
                    RatioRow(ratio: 1.6) {
                        Button("Reset") { timer.reset() }.buttonStyle(HaloButtonStyle())
                        Button(buttonTitle) {
                            if timer.countdown.state == .running {
                                timer.pause()
                            } else {
                                Task { await timer.start() }
                            }
                        }.buttonStyle(HaloButtonStyle(primary: true))
                    }.padding(.top, 12).disabled(timer.isBusy)
                    if timer.isBusy { ProgressView("Preparing timer…").padding(.top, 8) }
                }.onChange(of: context.date) { _, _ in timer.refresh() }
            }
        }
        .sheet(isPresented: $custom) {
            CustomTimerPicker(duration: timer.countdown.duration) { seconds in
                timer.setDuration(seconds)
                usesCustom = true
            }.haloSystemSheet()
        }
        .onChange(of: timer.countdown.deadline) { _, deadline in
            session.updateTimer(deadline: deadline, active: phase == .active)
        }
        .onChange(of: session.timerInterval) { _, _ in
            session.updateTimer(deadline: timer.countdown.deadline, active: phase == .active)
        }
        .alert(
            "Timer needs attention",
            isPresented: Binding(get: { timer.errorMessage != nil }, set: { if !$0 { timer.errorMessage = nil } })
        ) {
            Button("OK") { timer.errorMessage = nil }
        } message: {
            Text(timer.errorMessage ?? "")
        }
    }

    @ViewBuilder private var presets: some View {
        ForEach([1, 5, 10, 25], id: \.self) { minutes in
            let selected = !usesCustom && timer.countdown.duration == minutes * 60
            Button("\(minutes) min") {
                timer.setDuration(minutes * 60)
                usesCustom = false
            }
            .buttonStyle(HaloChipStyle(selected: selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
        Button(usesCustom ? digits(timer.countdown.duration) : "Custom") { custom = true }
            .buttonStyle(HaloChipStyle(selected: usesCustom))
            .accessibilityAddTraits(usesCustom ? .isSelected : [])
    }

    private var buttonTitle: String {
        switch timer.countdown.state {
        case .ready: return "Start"
        case .running: return "Pause"
        case .paused: return "Resume"
        case .done: return "Restart"
        }
    }

    private func digits(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Places two views side by side, the second `ratio` times as wide as the first, as the reference's Reset and Start.
private struct RatioRow: Layout {
    var ratio: CGFloat
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let height = zip(subviews, widths(width)).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }.max()
        return CGSize(width: width, height: height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width)) {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func widths(_ total: CGFloat) -> [CGFloat] {
        let first = (total - spacing) / (1 + ratio)
        return [first, first * ratio]
    }
}

private struct CustomTimerPicker: View {
    @State var duration: Int
    let set: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var minuteFocused: Bool
    var body: some View {
        NavigationStack {
            VStack {
                HStack(spacing: 0) {
                    wheel("Hours", divisor: 3600, range: 0..<24)
                    wheel("Minutes", divisor: 60, range: 0..<60).accessibilityFocused($minuteFocused)
                    wheel("Seconds", divisor: 1, range: 0..<60)
                }
                Text(duration == 0 ? "Choose a length" : DisplayDuration.long(duration))
                    .multilineTextAlignment(.center).padding(.horizontal)
            }
            .navigationTitle("Set timer").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Set timer") {
                        set(duration)
                        dismiss()
                    }.disabled(duration == 0)
                }
            }.onAppear { minuteFocused = true }
        }.presentationDetents([.medium])
    }

    private func wheel(_ label: String, divisor: Int, range: Range<Int>) -> some View {
        Picker(
            label,
            selection: Binding(
                get: { duration / divisor % (divisor == 3600 ? 24 : 60) },
                set: { duration += ($0 - duration / divisor % (divisor == 3600 ? 24 : 60)) * divisor })
        ) {
            ForEach(range, id: \.self) { Text("\($0)").tag($0) }
        }.pickerStyle(.wheel).frame(maxWidth: .infinity).clipped().accessibilityLabel(label)
    }
}
