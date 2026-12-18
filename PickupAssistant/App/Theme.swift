import SwiftUI

struct Theme {
    var dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }
    private func paint(_ light: UInt, _ night: UInt) -> Color {
        let n = dark ? night : light
        return Color(red: Double(n >> 16) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255)
    }
    var canvas: Color { paint(0xffffff, 0x101315) }
    var card: Color { paint(0xffffff, 0x1c2124) }
    var sheet: Color { paint(0xffffff, 0x242b2d) }
    var ink: Color { paint(0x0d2144, 0xf7fbfa) }
    var muted: Color { paint(0x4d617c, 0xc0cbc8) }
    var accent: Color { paint(0x1256e6, 0x60f5b4) }
    var onAccent: Color { paint(0xffffff, 0x101315) }
    var code: Color { paint(0x123c96, 0x72f8c1) }
    var chip: Color { paint(0xe2efff, 0x123a2c) }
    var line: Color { paint(0xd7e3f7, 0x353d40) }
    var outline: Color { paint(0xbed5f7, 0x52615f) }
    var negative: Color { paint(0xb52d39, 0xff9398) }
    var count: Color { dark ? accent : ink }
    var sky: LinearGradient {
        LinearGradient(
            colors: [paint(0xc1e2ff, 0x101315), paint(0xf3f8ff, 0x101315)],
            startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.26))
    }
    var button: LinearGradient {
        LinearGradient(
            colors: [paint(0x096afa, 0x60f5b4), paint(0x0745d8, 0x60f5b4)], startPoint: .top, endPoint: .bottom)
    }
}

extension Font {
    static func pickup(_ size: CGFloat, _ weight: Font.Weight = .regular, _ style: UIFont.TextStyle = .body)
        -> Font
    {
        .system(size: UIFontMetrics(forTextStyle: style).scaledValue(for: size), weight: weight)
    }
}
extension Date {
    var display: String {
        let calendar = Calendar.current
        let prefix =
            calendar.isDateInToday(self)
            ? "今天"
            : calendar.isDateInYesterday(self)
                ? "昨天" : formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN")))
        let parts = calendar.dateComponents([.hour, .minute], from: self)
        return prefix + String(format: " %02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}

struct Primary: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let t = Theme(scheme)
        configuration.label.font(.pickup(23, .semibold)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 59).foregroundStyle(t.onAccent)
            .background(t.button, in: RoundedRectangle(cornerRadius: t.dark ? 10 : 15))
            .shadow(color: t.dark ? .clear : t.accent.opacity(0.18), radius: 6, y: 4)
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.4)
    }
}

struct Line: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View { Rectangle().fill(Theme(scheme).line).frame(height: 1) }
}
struct Chevron: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 18, weight: .semibold)).foregroundStyle(
            Theme(scheme).accent
        ).accessibilityHidden(true)
    }
}
struct FieldRow: View {
    let label: String
    var value: String = ""
    var arrow = true
    var tall = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let t = Theme(scheme)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(label).font(.pickup(tall ? 22 : 19, .semibold)).foregroundStyle(t.ink)
                Spacer(minLength: 4)
                if !value.isEmpty {
                    Text(value).font(.pickup(tall ? 19 : 17)).foregroundStyle(t.muted).multilineTextAlignment(
                        .trailing)
                }
                if arrow { Chevron() }
            }.padding(.vertical, 8).frame(minHeight: tall ? 77 : 66).contentShape(Rectangle())
            Line()
        }
    }
}
struct TagFlow: Layout {
    private func layout(_ width: CGFloat, _ subviews: Subviews) -> ([CGRect], CGFloat) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var bottom: CGFloat = 0
        var frames: [CGRect] = []
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width + 0.1 {
                x = 0
                y = bottom + 8
            }
            let frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
            frames.append(frame)
            bottom = max(frame.maxY, bottom)
            x = frame.maxX + 8
        }
        return (frames, bottom)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: layout(width, subviews).1)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = layout(bounds.width, subviews).0
        for (view, frame) in zip(subviews, frames) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }
}
