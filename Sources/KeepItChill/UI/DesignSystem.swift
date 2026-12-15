import AppKit
import SwiftUI

// Keep It Chill design system
// ---------------------------
// Colour carries meaning. Surfaces are neutral slate; a single brand accent ("frost") marks anything
// interactive; three status colours (good / warn / bad) appear only when a value needs attention.
// Type follows one scale, spacing a 4-pt grid, radii a small set. Every screen is built from the
// primitives below, nothing ad hoc.
//
// Note on view state: in the macOS 27 SDK `@State` is a macro whose compiler plugin ships only with
// full Xcode. So the app builds with just the Command Line Tools, views hold SwiftUI's `State`
// storage directly (`private let x = State(initialValue: …)` + `x.wrappedValue`).

enum DS {
    // MARK: Layout
    static let width: CGFloat = 400
    static let height: CGFloat = 640

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Radius {
        static let card: CGFloat = 12
        static let tile: CGFloat = 8
        static let control: CGFloat = 7
    }

    // MARK: Neutrals (light / dark)
    static let bg = dynamic(0xF2F4F7, 0x0E1116)
    static let surface = dynamic(0xFFFFFF, 0x171B22)
    static let raised = dynamic(0xEEF1F5, 0x222832)
    static let thumb = dynamic(0xFFFFFF, 0x323946)
    static let line = dynamic(0x0F172A, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.07)
    static let track = dynamic(0x0F172A, 0xFFFFFF, lightAlpha: 0.07, darkAlpha: 0.09)
    static let text = dynamic(0x101828, 0xEAEEF4)
    static let text2 = dynamic(0x556074, 0x9AA4B5)
    static let text3 = dynamic(0x8A93A3, 0x687284)

    // MARK: Brand & data
    static let accent = dynamic(0x0A7AE0, 0x4DB0FF)       // frost blue: interactive + primary data
    static let accentFill = dynamic(0x0A7AE0, 0x2483F0)   // accent behind white text (keeps contrast in dark)
    static let violet = dynamic(0x7357F6, 0xA390FF)       // second data series
    static let neutral = dynamic(0xA3ADBD, 0x4F5868)      // "system / other" data

    // MARK: Status
    static let good = dynamic(0x0B9E76, 0x3DD6A3)
    static let warn = dynamic(0xD97706, 0xFBBF24)
    static let bad = dynamic(0xE5484D, 0xFF6B6B)

    static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: CGFloat(alpha))
    }
}

// MARK: - Type scale

extension Font {
    static let dsDisplay = Font.system(size: 30, weight: .bold, design: .rounded)
    static let dsMetric = Font.system(size: 21, weight: .semibold, design: .rounded)
    static let dsTitle = Font.system(size: 15, weight: .semibold)
    static let dsHeadline = Font.system(size: 12.5, weight: .semibold)
    static let dsBody = Font.system(size: 12)
    static let dsBodyMedium = Font.system(size: 12, weight: .medium)
    static let dsCaption = Font.system(size: 11)
    static let dsLabel = Font.system(size: 10, weight: .semibold)
    static let dsValue = Font.system(size: 12, weight: .semibold, design: .rounded)
}

// MARK: - Status

enum Status {
    case good, warn, bad

    var color: Color {
        switch self {
        case .good: DS.good
        case .warn: DS.warn
        case .bad: DS.bad
        }
    }

    static func of(_ fraction: Double, warn: Double = 0.75, bad: Double = 0.9) -> Status {
        if fraction >= bad { return .bad }
        if fraction >= warn { return .warn }
        return .good
    }

    static func of(_ severity: Severity) -> Status {
        switch severity {
        case .info: .good
        case .warning: .warn
        case .critical: .bad
        }
    }

    static func of(score: Int) -> Status {
        if score >= 65 { return .good }
        if score >= 40 { return .warn }
        return .bad
    }

    static func of(_ pressure: MemoryPressure) -> Status {
        switch pressure {
        case .normal: .good
        case .warning: .warn
        case .critical: .bad
        }
    }

    static func of(_ thermal: ProcessInfo.ThermalState) -> Status {
        switch thermal {
        case .nominal, .fair: .good
        case .serious: .warn
        default: .bad
        }
    }

    /// Data colour: the accent while healthy, the status colour once stretched.
    func dataColor(_ normal: Color = DS.accent) -> Color { self == .good ? normal : color }

    /// Text colour for a value: plain while healthy, coloured once stretched.
    var valueColor: Color { self == .good ? DS.text : color }
}

// MARK: - Surfaces

/// The standard card: surface fill, hairline border. `glow` adds a soft status-coloured light.
struct Surface<Content: View>: View {
    var padding: CGFloat = 14
    var glow: Color?
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.surface)
                    if let glow {
                        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                            .fill(RadialGradient(colors: [glow.opacity(scheme == .dark ? 0.13 : 0.2), glow.opacity(0)],
                                                 center: .topLeading, startRadius: 0, endRadius: 260))
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).strokeBorder(DS.line))
    }
}

/// Small uppercase label used above values and as section titles inside cards.
struct Overline: View {
    let text: String
    var color: Color = DS.text3

    var body: some View {
        Text(text.uppercased())
            .font(.dsLabel)
            .tracking(0.7)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Title row for a card or a section.
struct CardHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center) {
            Text(title).font(.dsHeadline).foregroundStyle(DS.text)
            Spacer(minLength: 8)
            trailing()
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String) {
        self.title = title
        self.trailing = { EmptyView() }
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var symbol: String?
    var dot = false

    var body: some View {
        HStack(spacing: 4) {
            if dot { Circle().fill(color).frame(width: 6, height: 6) }
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.dsLabel).tracking(0.3).lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
    }
}

/// Soft tinted icon tile: the icon language used across the app.
struct IconTile: View {
    let symbol: String
    var color: Color = DS.accent
    var size: CGFloat = 28

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
            .fill(color.opacity(0.15))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                    .strokeBorder(color.opacity(0.18), lineWidth: 0.5)
            )
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(color)
            )
    }
}

/// The brand mark: frost gradient tile with a snowflake.
struct BrandMark: View {
    var size: CGFloat = 26

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
            .fill(LinearGradient(colors: [Color(nsColor: NSColor(hex: 0x5CD3FF)), Color(nsColor: NSColor(hex: 0x2F6BFF))],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "snowflake")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}

struct Hairline: View {
    var inset: CGFloat = 0

    var body: some View {
        Rectangle().fill(DS.line).frame(height: 1).padding(.leading, inset)
    }
}

struct LegendDot: View {
    let color: Color
    let label: String
    var value: String?

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(label).font(.dsCaption).foregroundStyle(DS.text2)
            if let value {
                Text(value).font(.dsCaption.weight(.semibold)).foregroundStyle(DS.text).monospacedDigit()
            }
        }
    }
}

// MARK: - Buttons

struct DSButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, danger }
    var kind: Kind
    var tint: Color = DS.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, kind == .ghost ? 2 : 10)
            .frame(height: 24)
            .foregroundStyle(foreground)
            .background { background }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Rectangle())
    }

    private var foreground: Color {
        switch kind {
        case .primary, .danger: .white
        case .secondary: DS.text
        case .ghost: tint
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
        switch kind {
        case .primary: shape.fill(tint == DS.accent ? DS.accentFill : tint)
        case .danger: shape.fill(DS.bad)
        case .secondary: shape.fill(DS.raised).overlay(shape.strokeBorder(DS.line))
        case .ghost: Color.clear
        }
    }
}

extension ButtonStyle where Self == DSButtonStyle {
    static func ds(_ kind: DSButtonStyle.Kind, tint: Color = DS.accent) -> DSButtonStyle {
        DSButtonStyle(kind: kind, tint: tint)
    }
}

/// Square icon button for toolbars and row actions.
struct IconButton: View {
    let symbol: String
    var help: String = ""
    var tint: Color = DS.text2
    let action: () -> Void
    private let hovering = State(initialValue: false)

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(hovering.wrappedValue ? DS.text : tint)
                .frame(width: 26, height: 26)
                .background(hovering.wrappedValue ? DS.raised : Color.clear,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering.wrappedValue = $0 }
    }
}

// MARK: - Segmented control

struct SegmentOption<Value: Hashable> {
    let value: Value
    var label: String?
    var symbol: String?
}

struct Segmented<Value: Hashable>: View {
    let options: [SegmentOption<Value>]
    @Binding var selection: Value
    var height: CGFloat = 28
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                segment(options[index])
            }
        }
        .padding(3)
        .background(DS.raised, in: RoundedRectangle(cornerRadius: DS.Radius.control + 2, style: .continuous))
    }

    private func segment(_ option: SegmentOption<Value>) -> some View {
        let selected = option.value == selection
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selection = option.value }
        } label: {
            HStack(spacing: 5) {
                if let symbol = option.symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                }
                if let label = option.label {
                    Text(label).font(.dsBodyMedium)
                }
            }
            .foregroundStyle(selected ? DS.text : DS.text2)
            .frame(maxWidth: option.label == nil ? 34 : .infinity)
            .frame(height: height)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(DS.thumb)
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                        .matchedGeometryEffect(id: "thumb", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(option.label ?? "")
    }
}

// MARK: - Data visualisation

/// Thin capsule meter. `segments` are fractions of the whole track.
struct Meter: View {
    let segments: [(Double, Color)]
    var height: CGFloat = 4

    init(_ value: Double, color: Color, height: CGFloat = 4) {
        self.segments = [(value, color)]
        self.height = height
    }

    init(segments: [(Double, Color)], height: CGFloat = 6) {
        self.segments = segments
        self.height = height
    }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: segments.count > 1 ? 1.5 : 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    Capsule()
                        .fill(segment.1)
                        .frame(width: max(0, geo.size.width * min(max(segment.0, 0), 1)))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(DS.track, in: Capsule())
        .clipShape(Capsule())
        .animation(.smooth(duration: 0.5), value: segments.map(\.0))
    }
}

struct Ring<Center: View>: View {
    let value: Double
    let color: Color
    var lineWidth: CGFloat = 7
    @ViewBuilder let center: () -> Center

    var body: some View {
        ZStack {
            Circle().stroke(DS.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.005, min(value, 1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            center()
        }
        .padding(lineWidth / 2)
        .animation(.smooth(duration: 0.7), value: value)
    }
}

/// Smooth sparkline with a soft gradient fill and an end dot. Newest value on the right.
struct Sparkline: View {
    let values: [Double]
    var color: Color = DS.accent
    var maxValue: Double?
    var filled = true
    var capacity = 60

    var body: some View {
        GeometryReader { geo in
            // Until enough history exists, spread what there is across the tile instead of a squiggle in the corner.
            let span = min(capacity, max(values.count, 20))
            let points = Self.points(Array(values.suffix(span)), size: geo.size, top: top, capacity: span)
            if points.count > 1 {
                ZStack {
                    if filled {
                        Self.path(points, height: geo.size.height, closed: true)
                            .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    }
                    Self.path(points, height: geo.size.height, closed: false)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    Circle().fill(color).frame(width: 4.5, height: 4.5).position(points[points.count - 1])
                }
            }
        }
    }

    private var top: Double {
        if let maxValue { return max(maxValue, 0.000_001) }
        return max((values.max() ?? 1) * 1.15, 0.000_001)
    }

    private static func points(_ values: [Double], size: CGSize, top: Double, capacity: Int) -> [CGPoint] {
        let step = size.width / CGFloat(max(capacity - 1, 1))
        let offset = CGFloat(max(capacity - values.count, 0)) * step
        let usable = size.height - 3
        var result: [CGPoint] = []
        result.reserveCapacity(values.count)
        for (index, value) in values.enumerated() {
            let fraction = CGFloat(min(max(value / top, 0), 1))
            result.append(CGPoint(x: offset + CGFloat(index) * step, y: 1.5 + usable - fraction * usable))
        }
        return result
    }

    private static func path(_ points: [CGPoint], height: CGFloat, closed: Bool) -> Path {
        var path = Path()
        if closed {
            path.move(to: CGPoint(x: points[0].x, y: height))
            path.addLine(to: points[0])
        } else {
            path.move(to: points[0])
        }
        for i in 0..<(points.count - 1) {
            let p0 = i > 0 ? points[i - 1] : points[i]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = i + 2 < points.count ? points[i + 2] : p2
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: min(height, max(0, p1.y + (p2.y - p0.y) / 6)))
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: min(height, max(0, p2.y - (p3.y - p1.y) / 6)))
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        if closed {
            path.addLine(to: CGPoint(x: points[points.count - 1].x, y: height))
            path.closeSubpath()
        }
        return path
    }
}

// MARK: - Interaction helpers

/// Rounded hover background for list rows.
struct RowHover: ViewModifier {
    private let hovering = State(initialValue: false)

    func body(content: Content) -> some View {
        content
            .background(hovering.wrappedValue ? DS.raised.opacity(0.7) : Color.clear,
                        in: RoundedRectangle(cornerRadius: DS.Radius.tile, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hovering.wrappedValue = $0 }
    }
}

extension View {
    func rowHover() -> some View { modifier(RowHover()) }
}

/// The small chevron that marks something you can open.
struct Disclosure: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(DS.text3)
    }
}

/// Makes a whole card tappable: its border lights up on hover and it dips slightly when pressed.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CardButtonBody(configuration: configuration)
    }
}

private struct CardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    private let hovering = State(initialValue: false)

    var body: some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.accent.opacity(hovering.wrappedValue ? 0.5 : 0), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering.wrappedValue)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .contentShape(Rectangle())
            .onHover { hovering.wrappedValue = $0 }
    }
}

extension ButtonStyle where Self == CardButtonStyle {
    static var card: CardButtonStyle { CardButtonStyle() }
}
