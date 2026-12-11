import SwiftUI

// MARK: - Card

struct CrumbCardModifier: ViewModifier {
    var padding: EdgeInsets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    var fill: Color = Sprinkles.card
    var shadow: Bool = true

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Sprinkles.cardRadius, style: .continuous)
                    .fill(fill)
                    .shadow(color: shadow ? Sprinkles.cardShadow : .clear, radius: 0, x: 0, y: 2)
            )
    }
}

extension View {
    /// White rounded card with the Sprinkles 0 2px 0 pink shadow.
    func crumbCard(padding: CGFloat = 16, fill: Color = Sprinkles.card, shadow: Bool = true) -> some View {
        modifier(CrumbCardModifier(padding: EdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding), fill: fill, shadow: shadow))
    }

    func crumbCard(vertical: CGFloat, horizontal: CGFloat) -> some View {
        modifier(CrumbCardModifier(padding: EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)))
    }

    /// Standard screen background + ink color + Nunito body.
    func crumbScreen() -> some View {
        self
            .font(.crumbBody)
            .foregroundStyle(Sprinkles.ink)
            .background(Sprinkles.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)   // drag down to put the keyboard away
    }

}

// MARK: - Pills (status badges)

enum PillStyle {
    case paid, due, pink, mint, neutral

    var colors: (bg: Color, fg: Color) {
        switch self {
        case .paid: (Sprinkles.paidBG, Sprinkles.paidFG)
        case .due: (Sprinkles.dueBG, Sprinkles.dueFG)
        case .pink: (Sprinkles.softPink, Sprinkles.ink)
        case .mint: (Sprinkles.mint, Sprinkles.onMint)
        case .neutral: (Sprinkles.track, Sprinkles.muted)
        }
    }
}

struct Pill: View {
    let text: String
    var style: PillStyle = .pink

    var body: some View {
        Text(text)
            .font(.crumbPill)
            .lineLimit(1)
            .padding(.vertical, 4)
            .padding(.horizontal, 10)
            .background(Capsule().fill(style.colors.bg))
            .foregroundStyle(style.colors.fg)
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nunito(16, .black, relativeTo: .headline))
            .foregroundStyle(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: Sprinkles.primaryButtonHeight)
            .padding(.horizontal, 20)
            .background(Capsule().fill(Sprinkles.accent))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nunito(16, .black, relativeTo: .headline))
            .foregroundStyle(Sprinkles.ink)
            .frame(maxWidth: .infinity, minHeight: Sprinkles.primaryButtonHeight)
            .padding(.horizontal, 20)
            .background(Capsule().fill(Sprinkles.card))
            .overlay(Capsule().strokeBorder(Sprinkles.outline, lineWidth: 2))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// The small "+ New" pill in screen headers.
struct CompactAccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nunito(14, .extraBold, relativeTo: .subheadline))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: Sprinkles.minTouch)
            .background(Capsule().fill(Sprinkles.accent))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

// MARK: - Chips

struct Chip: View {
    let title: String
    var count: Int? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let count, count > 0 {
                    Text("\(count)").opacity(0.8)
                }
            }
            .font(.nunito(14, .extraBold, relativeTo: .subheadline))
            .foregroundStyle(isSelected ? .white : Sprinkles.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Capsule().fill(isSelected ? Sprinkles.accent : Sprinkles.card))
            .overlay(Capsule().strokeBorder(isSelected ? .clear : Sprinkles.outline, lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(minHeight: Sprinkles.minTouch)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Toggle chip used for allergens (soft pink when on).
struct ToggleChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            Text(title)
                .font(.nunito(14, .extraBold, relativeTo: .subheadline))
                .foregroundStyle(Sprinkles.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Capsule().fill(isOn ? Sprinkles.softPink : Sprinkles.card))
                .overlay(Capsule().strokeBorder(isOn ? .clear : Sprinkles.outline, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .frame(minHeight: Sprinkles.minTouch)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Pill segmented control (design level etc.)

struct PillSegmented<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    withAnimation(.snappy(duration: 0.2)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.nunito(14, selected ? .black : .bold, relativeTo: .subheadline))
                        .foregroundStyle(selected ? .white : Sprinkles.ink)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Capsule().fill(selected ? Sprinkles.accent : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Sprinkles.track))
    }
}

// MARK: - Headers

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.crumbLabel)
                        .foregroundStyle(Sprinkles.muted)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 8)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.sectionTitle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Says what's still needed when a Save / Add / Send button is greyed out, so a disabled button
/// never leaves anyone guessing. Show it only while the requirement is unmet.
struct MissingHint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "info.circle.fill").foregroundStyle(Sprinkles.accent)
        }
        .font(.crumbLabelBold)
        .foregroundStyle(Sprinkles.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
        .accessibilityLabel("Still needed: \(text)")
    }
}

/// Plain-language explanations for form fields, shown in a section footer:
/// **Term** what it means. Keeps forms readable for someone pricing for the first time.
struct FieldHints: View {
    let items: [(term: String, meaning: String)]
    init(_ items: [(String, String)]) { self.items = items.map { (term: $0.0, meaning: $0.1) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.term) { item in
                (Text(item.term).fontWeight(.bold) + Text("  ") + Text(item.meaning))
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct FieldLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.crumbLabelBold)
            .foregroundStyle(Sprinkles.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A label/value row inside a card.
struct DetailRow: View {
    let label: String
    let value: String
    var valueColor: Color = Sprinkles.ink

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(.crumbLabel).foregroundStyle(Sprinkles.muted)
            Spacer(minLength: 12)
            Text(value).font(.crumbBodyBold).foregroundStyle(valueColor).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CrumbDivider: View {
    var body: some View { Rectangle().fill(Sprinkles.divider).frame(height: 1) }
}

// MARK: - Inputs

struct CrumbTextField: View {
    let placeholder: String
    @Binding var text: String
    var axis: Axis = .horizontal

    var body: some View {
        TextField(placeholder, text: $text, axis: axis)
            .font(.crumbBody)
            .padding(.horizontal, 14)
            .frame(minHeight: Sprinkles.minTouch)
            .padding(.vertical, axis == .vertical ? 8 : 0)
            .background(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).fill(Sprinkles.card))
            .overlay(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).strokeBorder(Sprinkles.outline, lineWidth: 1.5))
    }
}

// MARK: - Flow layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Read-only mode (lapsed subscription: view and export only)

private struct ReadOnlyKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isReadOnly: Bool {
        get { self[ReadOnlyKey.self] }
        set { self[ReadOnlyKey.self] = newValue }
    }
}
