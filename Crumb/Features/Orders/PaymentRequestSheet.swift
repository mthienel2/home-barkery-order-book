import SwiftUI
import MessageUI
import UIKit

/// Builds a payment request message with links that open Venmo / Cash App with the amount filled in.
/// Neither app reports back when the customer pays, so the baker still taps "Deposit received" / "Mark paid".
struct PaymentRequest {
    enum Kind { case deposit, balance }

    let kind: Kind
    var amount: Decimal
    let customerFirstName: String
    let orderTitle: String
    let pickup: Date
    let bakeryName: String
    let handles: [String: String]   // Bakery.paymentHandles, keyed by PaymentMethod.title

    var venmoUser: String? { PaymentHandle.bare(handles[PaymentMethod.venmo.title], for: .venmo) }
    var cashtag: String? { PaymentHandle.bare(handles[PaymentMethod.cashApp.title], for: .cashApp) }
    var zelle: String? { PaymentHandle.bare(handles[PaymentMethod.zelle.title], for: .zelle) }
    var hasAnyMethod: Bool { venmoUser != nil || cashtag != nil || zelle != nil }

    /// "65" or "65.50" — the format both apps accept in links.
    var amountString: String {
        let rounded = PricingEngine.round(amount, scale: 2)
        let isWhole = rounded == PricingEngine.round(rounded, scale: 0)
        return isWhole ? "\(PricingEngine.round(rounded, scale: 0))" : String(format: "%.2f", NSDecimalNumber(decimal: rounded).doubleValue)
    }

    var label: String { kind == .deposit ? "deposit" : "balance" }

    /// The payment note in Venmo, which both the baker and the customer see in their feeds:
    /// "Sweets by Sam deposit for Dec 18". No order details, since Venmo notes can be public.
    var venmoNote: String {
        let day = pickup.formatted(.dateTime.month(.abbreviated).day())
        let name = bakeryName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "\(label.capitalized) for \(day)" : "\(name) \(label) for \(day)"
    }

    /// Opens Venmo's pay screen with recipient, amount and note filled in.
    /// Spaces in the note are "+" (as in Venmo's own examples), which reads far better than %20.
    var venmoURL: URL? {
        guard let venmoUser,
              let user = venmoUser.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        var safe = CharacterSet.alphanumerics
        safe.insert(charactersIn: "-._~ ")
        let note = (venmoNote.addingPercentEncoding(withAllowedCharacters: safe) ?? label)
            .replacingOccurrences(of: " ", with: "+")
        return URL(string: "https://venmo.com/\(user)?txn=pay&amount=\(amountString)&note=\(note)")
    }

    /// Cash App fills in the amount (it doesn't support a note in the link).
    var cashAppURL: URL? {
        guard let cashtag,
              let tag = cashtag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://cash.app/$\(tag)/\(amountString)")
    }

    /// The text the customer receives.
    var message: String {
        var lines: [String] = []
        let hello = customerFirstName.isEmpty ? "Hi!" : "Hi \(customerFirstName)!"
        let day = pickup.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        lines.append("\(hello) The \(label) for your order on \(day) is \(Money.format(amount, cents: true)).")
        var methods: [String] = []
        if let venmoURL { methods.append("Pay with Venmo:\n\(venmoURL.absoluteString)") }
        if let cashAppURL { methods.append("Pay with Cash App:\n\(cashAppURL.absoluteString)") }
        if let zelle { methods.append("Zelle: \(zelle)") }
        for method in methods {
            lines.append("")
            lines.append(method)
        }
        lines.append("")
        lines.append(bakeryName.isEmpty ? "Thank you!" : "Thank you! – \(bakeryName)")
        return lines.joined(separator: "\n")
    }
}

/// "Request $65": preview the message, then text it (or share it any other way).
struct PaymentRequestSheet: View {
    @Bindable var order: Order
    let bakery: Bakery
    let kind: PaymentRequest.Kind

    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var message = ""
    @State private var edited = false
    @State private var showComposer = false
    @State private var copied = false

    private var request: PaymentRequest {
        PaymentRequest(
            kind: kind,
            amount: Decimal(string: amountText, locale: .current) ?? defaultAmount,
            customerFirstName: order.customer?.name.split(separator: " ").first.map(String.init) ?? "",
            orderTitle: order.title,
            pickup: order.pickupAt,
            bakeryName: bakery.name,
            handles: bakery.paymentHandles
        )
    }

    private var defaultAmount: Decimal { kind == .deposit ? order.depositDue : order.balanceDue }
    private var phone: String { order.customer?.phone ?? "" }
    private var canText: Bool { MFMessageComposeViewController.canSendText() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(text: kind == .deposit ? "Deposit amount" : "Balance amount")
                        CrumbTextField(placeholder: "0", text: $amountText)
                            .keyboardType(.decimalPad)
                    }

                    if !request.hasAnyMethod {
                        Text("Add your Venmo, Cash App or Zelle in Settings › Business profile, and this message will include links that open the app with the amount filled in.")
                            .font(.crumbLabelBold)
                            .foregroundStyle(Sprinkles.dueFG)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Sprinkles.dueBG))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(text: "Message")
                        TextEditor(text: Binding(get: { message }, set: { message = $0; edited = true }))
                            .font(.crumbBody)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 200)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).fill(Sprinkles.card))
                            .overlay(RoundedRectangle(cornerRadius: Sprinkles.inputRadius, style: .continuous).strokeBorder(Sprinkles.outline, lineWidth: 1.5))
                        Text("Venmo opens with the amount and note filled in; Cash App fills in the amount. They don’t tell Crumblebake when the money arrives, so tap \(kind == .deposit ? "Deposit received" : "Mark paid") when it does.")
                            .font(.crumbCaption)
                            .foregroundStyle(Sprinkles.muted)
                    }

                    VStack(spacing: 10) {
                        if canText {
                            Button {
                                showComposer = true
                            } label: {
                                Label(phone.isEmpty ? "Text it" : "Text \(request.customerFirstName.isEmpty ? "customer" : request.customerFirstName)", systemImage: "message.fill")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        ShareLink(item: message) {
                            Label(canText ? "Send another way" : "Send", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(canText ? AnyButtonStyle(SecondaryButtonStyle()) : AnyButtonStyle(PrimaryButtonStyle()))
                        Button {
                            UIPasteboard.general.string = message
                            copied = true
                            Telemetry.track(.paymentRequestSent, ["via": "copy"])
                        } label: {
                            Text(copied ? "Copied" : "Copy message")
                        }
                        .font(.crumbLabelBold)
                        .foregroundStyle(Sprinkles.link)
                        .frame(minHeight: Sprinkles.minTouch)
                    }
                }
                .padding(20)
            }
            .crumbScreen()
            .navigationTitle(kind == .deposit ? "Request deposit" : "Request balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showComposer) {
                MessageComposer(recipients: phone.isEmpty ? [] : [phone], messageBody: message) { sent in
                    showComposer = false
                    if sent { Telemetry.track(.paymentRequestSent, ["via": "messages", "venmo": request.venmoURL != nil, "cash_app": request.cashAppURL != nil]) }
                }
                    .ignoresSafeArea()
            }
        }
        .tint(Sprinkles.accent)
        .onAppear {
            amountText = "\(PricingEngine.round(defaultAmount, scale: 2))"
            message = request.message
        }
        .onChange(of: amountText) { _, _ in
            if !edited { message = request.message }
            copied = false
        }
    }
}

/// Type-erased button style so one ShareLink can switch between primary and secondary looks.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

/// The system Messages compose sheet, with the customer's number and the message filled in.
struct MessageComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let messageBody: String
    var onFinish: (_ sent: Bool) -> Void

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.recipients = recipients
        vc.body = messageBody
        vc.messageComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void
        init(onFinish: @escaping (Bool) -> Void) { self.onFinish = onFinish }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            onFinish(result == .sent)
        }
    }
}
