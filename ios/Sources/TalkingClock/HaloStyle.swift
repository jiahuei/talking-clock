import AlarmCore
import CoreText
import SwiftUI

extension SkyColor {
    var color: Color { Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255, opacity: opacity) }
}

extension SkyTokens {
    var secondary: Color { text.color.opacity(secondaryOpacity) }
    var hairline: Color { text.color.opacity(0.12) }
}

private struct HaloTokensKey: EnvironmentKey {
    static let defaultValue = SkyPalette.at(minute: 720, dark: false).tokens(dark: false)
}

extension EnvironmentValues {
    var halo: SkyTokens {
        get { self[HaloTokensKey.self] }
        set { self[HaloTokensKey.self] = newValue }
    }
}

/// Holds the eased sky and the text tokens derived from it.
/// The tabs share one model so the tab bar, which sits outside each screen, matches the sky behind it.
@MainActor @Observable final class SkyModel {
    private(set) var sky = SkyPalette.at(minute: 720, dark: false)
    private(set) var tokens = SkyPalette.at(minute: 720, dark: false).tokens(dark: false)
    private let minute: Double?
    @ObservationIgnored private var started = false

    /// Pass `minute` to fix the sky at that time, as the ringing screen does with the alarm's time.
    init(minute: Double? = nil) { self.minute = minute }

    /// Follows the target sky until cancelled. Restart it when the appearance changes.
    /// Only the sky eases; text and panel tokens switch atomically at the luminance thresholds.
    func follow(dark: Bool) async {
        if !started {
            started = true
            sky = target(dark: dark)
            tokens = sky.tokens(dark: dark)
        }
        // Short steps for the first two seconds animate an appearance change; later steps track the time of day.
        var elapsed = 0.0
        while !Task.isCancelled {
            let step = elapsed < 2 ? 0.05 : 1
            do { try await Task.sleep(for: .seconds(step)) } catch { return }
            elapsed += step
            sky = sky.eased(toward: target(dark: dark), elapsed: step)
            tokens = sky.tokens(dark: dark, previousLightText: tokens.lightText)
        }
    }

    private func target(dark: Bool) -> SkyPalette {
        let now = Date()
        let minutes =
            minute
            ?? Double(
                Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now))
        return SkyPalette.at(minute: minutes, dark: dark)
    }
}

struct SkyScreen<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(SkyModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drifting = false

    var body: some View {
        let sky = model.sky
        let tokens = model.tokens
        ZStack {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(colors: [sky.top.color, sky.bottom.color], startPoint: .top, endPoint: .bottom)
                    ForEach(0..<3) { index in
                        let sizes: [CGSize] = [
                            CGSize(width: 0.62, height: 0.40), CGSize(width: 0.58, height: 0.44),
                            CGSize(width: 0.70, height: 0.38),
                        ]
                        let centers: [UnitPoint] = [
                            UnitPoint(x: 0.14, y: 0.12), UnitPoint(x: 0.92, y: 0.62), UnitPoint(x: 0.38, y: 1.04),
                        ]
                        Ellipse().fill(
                            RadialGradient(
                                colors: [sky.lights[index].color, .clear], center: .center, startRadius: 0,
                                endRadius: geometry.size.width * sizes[index].width * 0.72)
                        )
                        .frame(
                            width: geometry.size.width * sizes[index].width * 2,
                            height: geometry.size.height * sizes[index].height * 2
                        )
                        .position(x: geometry.size.width * centers[index].x, y: geometry.size.height * centers[index].y)
                    }
                }
                // Keep the repeating animation off the palette and the ticking foreground text.
                .animation(reduceMotion ? nil : .easeInOut(duration: 34).repeatForever()) { sky in
                    sky.scaleEffect(reduceMotion ? 1.15 : (drifting ? 1.20 : 1.15))
                        .offset(
                            x: !reduceMotion && drifting ? -geometry.size.width * 0.04 : 0,
                            y: !reduceMotion && drifting ? geometry.size.height * 0.03 : 0)
                }
            }.ignoresSafeArea().accessibilityHidden(true)
            content().foregroundStyle(tokens.text.color).tint(tokens.accentText.color).environment(\.halo, tokens)
        }
        .onAppear { drifting = true }
    }
}

/// Fills the visible height so spacers can centre content as the reference does, and scrolls at large text sizes.
struct HaloPage<Content: View>: View {
    var bottom: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0, content: content)
                    .padding(.horizontal, 20).padding(.bottom, bottom)
                    .frame(maxWidth: 540, minHeight: geometry.size.height, alignment: .top)
                    .frame(maxWidth: .infinity)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - Type

enum HaloFamily {
    /// Times, titles, sentences and labels.
    case serif
    /// Interface text.
    case sans
}

/// A resolved type role from issue #7 section 5.1, set in the bundled Newsreader and Geist variable fonts.
struct HaloFont {
    let font: Font
    /// The natural line height, used to tighten or loosen lines to the reference's CSS line heights.
    let lineHeight: CGFloat

    // OpenType axis tags as Core Text variation identifiers.
    private static let weightAxis = NSNumber(value: 0x7767_6874)  // 'wght'
    private static let opticalSizeAxis = NSNumber(value: 0x6F70_737A)  // 'opsz'

    /// Newsreader's optical size follows the point size, as CSS does by default, unless `opticalSize` is given.
    init(_ family: HaloFamily, size: CGFloat, weight: CGFloat, italic: Bool, opticalSize: CGFloat? = nil) {
        // These are the PostScript names inside the files listed under UIAppFonts.
        let name = family == .sans ? "Geist-Regular" : italic ? "Newsreader16pt-Italic" : "Newsreader16pt-Regular"
        var axes = [Self.weightAxis: weight]
        if family == .serif { axes[Self.opticalSizeAxis] = min(72, max(6, opticalSize ?? size)) }
        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontNameAttribute as String: name, kCTFontVariationAttribute as String: axes] as CFDictionary)
        let face = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        font = Font(face)
        lineHeight = CTFontGetAscent(face) + CTFontGetDescent(face) + CTFontGetLeading(face)
    }
}

private struct HaloFontModifier: ViewModifier {
    let family: HaloFamily
    let size: CGFloat
    let weight: CGFloat
    let italic: Bool
    let tracking: CGFloat
    let lineHeight: CGFloat?
    let opticalSize: CGFloat?
    let scales: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let points =
            scales
            ? UIFontMetrics.default.scaledValue(
                for: size,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
            : size
        let resolved = HaloFont(family, size: points, weight: weight, italic: italic, opticalSize: opticalSize)
        // CSS line height spreads the difference evenly above and below each line.
        let extra = lineHeight.map { $0 * points - resolved.lineHeight } ?? 0
        content.font(resolved.font).tracking(tracking * points)
            .lineSpacing(max(0, extra)).padding(.vertical, extra / 2)
    }
}

extension View {
    /// Applies a Halo Ramp type role. Sizes are in points and `tracking` is in ems, as in the reference CSS.
    /// Interface text scales with Dynamic Type; pass `scales: false` for the fixed display times inside rings.
    /// Display times pass an `opticalSize` of 72 to use Newsreader's display cut at any size.
    func haloFont(
        _ family: HaloFamily, _ size: CGFloat, weight: CGFloat, italic: Bool = false, tracking: CGFloat = 0,
        lineHeight: CGFloat? = nil, opticalSize: CGFloat? = nil, scales: Bool = true
    ) -> some View {
        modifier(
            HaloFontModifier(
                family: family, size: size, weight: weight, italic: italic, tracking: tracking,
                lineHeight: lineHeight, opticalSize: opticalSize, scales: scales))
    }

    /// A sheet follows the system appearance even when a night sky has made the tab bar dark.
    func haloSystemSheet(_ scheme: ColorScheme) -> some View {
        tint(.orange).environment(\.colorScheme, scheme)
    }

    /// Secondary labels: Geist 400 at 13.5 in the secondary colour.
    func haloLabel() -> some View { modifier(HaloLabel()) }
}

private struct HaloLabel: ViewModifier {
    @Environment(\.halo) private var palette
    func body(content: Content) -> some View {
        content.haloFont(.sans, 13.5, weight: 400).foregroundStyle(palette.secondary)
    }
}

/// Splits a localized short time into its digits and a lowercase day period, such as "7:24" and "am".
/// A 24-hour setting yields no period.
func haloTimeParts(_ date: Date) -> (time: String, period: String?) {
    let formatter = DateFormatter()
    formatter.setLocalizedDateFormatFromTemplate("jmm")
    let value = formatter.string(from: date)
    guard let period = [formatter.amSymbol, formatter.pmSymbol].compactMap({ $0 }).first(where: { value.contains($0) })
    else { return (value, nil) }
    return (value.replacingOccurrences(of: period, with: "").trimmingCharacters(in: .whitespaces), period.lowercased())
}

/// Formats a time for running text, such as "7:24 am".
func haloTime(_ date: Date) -> String {
    let parts = haloTimeParts(date)
    return parts.period.map { "\(parts.time) \($0)" } ?? parts.time
}

// MARK: - Components

struct GlassPanel<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
    var radius: CGFloat = 30
    @ViewBuilder var content: () -> Content

    var body: some View {
        content().padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .haloGlass(RoundedRectangle(cornerRadius: radius))
    }
}

private struct HaloGlass<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    @Environment(\.halo) private var palette
    func body(content: Content) -> some View {
        let shadow: Color =
            palette.lightText
            ? .black.opacity(0.5) : Color(red: 30 / 255, green: 45 / 255, blue: 70 / 255).opacity(0.14)
        content.background {
            // The sky behind the panels is already a soft blur, so a backdrop blur would add cost without changing it.
            shape.fill(palette.glass.color).shadow(color: shadow, radius: 12, y: 12)
        }
        .overlay(shape.strokeBorder(.white.opacity(palette.edgeOpacity), lineWidth: 1))
    }
}

extension View {
    /// Fills the shape with the sky-derived glass tokens, edge and shadow.
    func haloGlass<Outline: InsettableShape>(_ shape: Outline) -> some View {
        modifier(HaloGlass(shape: shape))
    }
}

/// A round glass icon button. The circle is drawn at `diameter`, while the tap target stays at least 44.
struct HaloIconButton: View {
    let title: String
    let systemImage: String
    var diameter: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 18, weight: .medium))
                .frame(width: diameter, height: diameter).haloGlass(Circle())
                .frame(width: max(44, diameter), height: max(44, diameter)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

/// Keep the compact row when it fits. The grid needs to grow with the labels at larger text sizes.
struct HaloChoices<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @ScaledMetric private var minimumWidth: CGFloat = 80

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5, content: content)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 5)], spacing: 5, content: content)
        }
    }
}

/// The reference's segmented control: a 12% track with the selected segment filled in the text colour.
struct HaloSegmented<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    /// Each option's label and value.
    let options: [(String, Value)]
    @Environment(\.halo) private var palette

    var body: some View {
        HaloChoices {
            ForEach(options.indices, id: \.self) { index in
                let (label, value) = options[index]
                let selected = value == selection
                Button {
                    selection = value
                } label: {
                    Text(label).haloFont(.sans, 14, weight: 500).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(selected ? palette.selectedText.color : palette.secondary)
                        .background(selected ? palette.text.color : .clear, in: Capsule())
                        .contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4).background(palette.hairline, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// Timer length chips; a selected chip looks like a selected segment.
struct HaloChipStyle: ButtonStyle {
    var selected = false
    @Environment(\.halo) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.haloFont(.sans, 13.5, weight: 500).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10).frame(minHeight: 36)
            .foregroundStyle(selected ? palette.selectedText.color : palette.text.color)
            .background(selected ? palette.text.color : palette.hairline, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : !isEnabled && !selected ? 0.45 : 1)
    }
}

/// A small pill button for rows, such as Cancel on a snoozed alarm.
struct HaloMiniButtonStyle: ButtonStyle {
    @Environment(\.halo) private var palette
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.haloFont(.sans, 13.5, weight: 500).padding(.horizontal, 13).frame(minHeight: 32)
            .background(palette.hairline, in: Capsule()).opacity(configuration.isPressed ? 0.7 : 1)
            .frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// The reference's 52 x 32 switch: a 12% track when off and the accent when on.
struct HaloToggleStyle: ToggleStyle {
    @Environment(\.halo) private var palette
    func makeBody(configuration: Configuration) -> some View {
        Capsule().fill(configuration.isOn ? palette.accent.color : palette.hairline).frame(width: 52, height: 32)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 28, height: 28).shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                    .padding(2)
            }
            .animation(.easeOut(duration: 0.2), value: configuration.isOn)
            .frame(minHeight: 44).contentShape(Rectangle())
            .onTapGesture { configuration.isOn.toggle() }
            // Keep the system switch semantics for VoiceOver and UI tests.
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct HaloRing<Content: View>: View {
    var progress: Double
    var diameter: CGFloat = 304
    /// Glow opacity: 0.30 while Clock speaks and 0.22 on the ringing screen.
    var glow: Double = 0
    /// Seconds for one breath of the glow.
    var breath: Double = 1.6
    @ViewBuilder var content: () -> Content
    @Environment(\.halo) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    var body: some View {
        ZStack {
            Circle().stroke(palette.hairline, lineWidth: 2)
            Circle().trim(from: 0, to: min(1, max(0, progress)))
                .stroke(palette.accent.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.3), value: progress)
            content()
        }
        .frame(width: diameter, height: diameter)
        .background {
            // The glow reaches 22% of the ring's size beyond it on each side.
            // As a background it cannot enlarge the ring's frame, which would also enlarge the ring's strokes.
            Circle().fill(
                RadialGradient(
                    colors: [palette.accent.color, palette.accent.color.opacity(0)], center: .center, startRadius: 0,
                    endRadius: diameter * 0.72)
            )
            .frame(width: diameter * 1.44, height: diameter * 1.44)
            .opacity(glow)
            .animation(.easeInOut(duration: 0.6), value: glow)
            .animation(reduceMotion ? nil : .easeInOut(duration: breath).repeatForever()) { halo in
                halo.scaleEffect(reduceMotion ? 1 : (breathing ? 1.04 : 0.86))
            }
            .onAppear { breathing = true }
            .allowsHitTesting(false)
        }
    }
}

/// A horizontal line through the middle of its frame, for the dashed divider above a snoozed alarm.
struct HaloLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// The large ring time with its italic day period beneath, both at fixed display sizes.
struct HaloTime: View {
    let date: Date
    var size: CGFloat = 112
    var periodSize: CGFloat = 24
    var diameter: CGFloat = 304

    var body: some View {
        let parts = haloTimeParts(date)
        VStack(spacing: 4) {
            Text(parts.time)
                .haloFont(
                    .serif, size, weight: 280, tracking: -0.035, lineHeight: 0.9, opticalSize: 72, scales: false
                )
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
            if let period = parts.period {
                Text(period).haloFont(.serif, periodSize, weight: 350, italic: true, scales: false)
            }
        }.frame(maxWidth: diameter * 0.84)
            .accessibilityElement(children: .ignore).accessibilityLabel(haloTime(date))
    }
}

/// A list or card time with a small italic day period beside it, such as "6:30 am".
struct HaloInlineTime: View {
    let date: Date
    var size: CGFloat
    var weight: CGFloat
    var periodSize: CGFloat
    var opticalSize: CGFloat?

    var body: some View {
        let parts = haloTimeParts(date)
        HStack(alignment: .firstTextBaseline, spacing: periodSize / 6) {
            Text(parts.time)
                .haloFont(.serif, size, weight: weight, tracking: -0.02, lineHeight: 1, opticalSize: opticalSize)
                .monospacedDigit()
            if let period = parts.period { Text(period).haloFont(.serif, periodSize, weight: 350, italic: true) }
        }.lineLimit(1).accessibilityElement(children: .combine)
    }
}

struct HaloButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.halo) private var palette
    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label.haloFont(.sans, 17, weight: 600).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(minHeight: 60)
            .foregroundStyle(primary ? palette.onAccent.color : palette.text.color)
        Group {
            if primary {
                label.background(palette.accent.color, in: Capsule())
            } else {
                label.haloGlass(Capsule())
            }
        }.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
