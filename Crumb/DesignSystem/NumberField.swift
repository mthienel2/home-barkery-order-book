import SwiftUI

/// A number you can obviously tap and change: a tinted box that turns white with a pink outline
/// while you type. The whole row is tappable, the number updates as you type (so a Save/Done
/// button never misses the last edit), and KeyboardAssist adds the keyboard's Done button and
/// selects the old number so typing replaces it.
struct NumberBox: View {
    @Binding var value: Decimal?
    var placeholder = "0"
    var prefix: String?
    var suffix: String?
    var minWidth: CGFloat = 96
    /// When set, the box is drawn after this label and the whole row focuses the field.
    var title: String?

    @FocusState private var focused: Bool
    @State private var text = ""

    init(value: Binding<Decimal?>, placeholder: String = "0", prefix: String? = nil, suffix: String? = nil,
         minWidth: CGFloat = 96, title: String? = nil) {
        self._value = value
        self.placeholder = placeholder
        self.prefix = prefix
        self.suffix = suffix
        self.minWidth = minWidth
        self.title = title
    }

    var body: some View {
        Group {
            if let title {
                HStack(spacing: 12) {
                    Text(title).foregroundStyle(Sprinkles.muted)
                    Spacer(minLength: 8)
                    box
                }
                .frame(minHeight: Sprinkles.minTouch)
            } else {
                box
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { text = Self.format(value) }
        .onChange(of: text) { _, new in
            let trimmed = new.trimmingCharacters(in: .whitespaces)
            // Only write real changes, so opening a screen never marks anything as edited.
            if trimmed.isEmpty {
                if value != nil { value = nil }
            } else if let d = Self.parse(trimmed), d != value {
                value = d
            }
        }
        .onChange(of: value) { _, new in
            if !focused { text = Self.format(new) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { text = Self.format(value) }
        }
    }

    private var box: some View {
        HStack(spacing: 2) {
            if let prefix { Text(prefix).foregroundStyle(Sprinkles.muted) }
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused)
                .fixedSize(horizontal: false, vertical: true)
            if let suffix { Text(suffix).foregroundStyle(Sprinkles.muted) }
        }
        .font(.crumbBodyBold)
        .padding(.horizontal, 12)
        .frame(minWidth: minWidth, minHeight: 40)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(focused ? Sprinkles.card : Sprinkles.track)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focused ? Sprinkles.accent : .clear, lineWidth: 2)
        )
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title ?? placeholder)
    }

    static func parse(_ s: String) -> Decimal? {
        Decimal(string: s, locale: .current) ?? Decimal(string: s.replacingOccurrences(of: ",", with: "."))
    }

    static func format(_ d: Decimal?) -> String {
        guard let d else { return "" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.maximumFractionDigits = 3
        f.minimumFractionDigits = 0
        return f.string(from: d as NSDecimalNumber) ?? "\(d)"
    }
}

/// A labeled number row for forms: "Hourly rate      [$ 25]".
struct DecimalField: View {
    let title: String
    var prefix: String?
    var suffix: String?
    @Binding var value: Decimal

    init(title: String, prefix: String? = nil, suffix: String? = nil, value: Binding<Decimal>) {
        self.title = title
        self.prefix = prefix
        self.suffix = suffix
        self._value = value
    }

    var body: some View {
        NumberBox(
            value: Binding(get: { value }, set: { value = $0 ?? 0 }),
            prefix: prefix, suffix: suffix, title: title
        )
    }
}

/// Same as DecimalField, shown as a percentage but stored as a fraction (20% → 0.20).
struct PercentField: View {
    let title: String
    @Binding var value: Decimal

    var body: some View {
        NumberBox(
            value: Binding(get: { value * 100 }, set: { value = ($0 ?? 0) / 100 }),
            suffix: "%", title: title
        )
    }
}
