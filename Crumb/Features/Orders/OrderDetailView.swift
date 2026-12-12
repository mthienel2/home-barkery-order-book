import SwiftUI
import SwiftData
import PhotosUI
import UIKit

/// Mockup: project/AppOrderDetail.dc.html — status progress, details, inspiration photos,
/// deposit and balance, Share PDF and Mark paid.
struct OrderDetailView: View {
    @Bindable var order: Order
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var bakeries: [Bakery]
    @Environment(\.isReadOnly) private var isReadOnly

    @State private var showEdit = false
    @State private var showDuplicate = false
    @State private var paymentSheet: PaymentKind?
    @State private var requestSheet: PaymentRequest.Kind?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var confirmCancel = false

    var body: some View {
        // Deleted while on screen (account deleted, sync removed it): draw nothing.
        if order.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                StatusProgress(status: order.status) { newStatus in
                    order.status = newStatus
                    Telemetry.track(.orderStatusChanged, ["status": newStatus.rawValue])
                    save()
                }
                .disabled(isReadOnly)
                detailsCard
                photosSection
                moneyCard
                actions
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .crumbScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Sprinkles.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit order", systemImage: "pencil") { showEdit = true }
                    Button("Same as last time", systemImage: "plus.square.on.square") { showDuplicate = true }
                    if !order.isPaidInFull && order.status != .cancelled {
                        // Customers sometimes pay the balance early; the main button only asks at pickup.
                        Button("Record a payment", systemImage: "dollarsign.circle") {
                            paymentSheet = (!order.isDepositPaid && order.depositDue > 0) ? .deposit : .balance
                        }
                    }
                    Menu("Set status") {
                        ForEach(OrderStatus.selectable) { s in
                            Button(s.title) { order.status = s; save() }
                        }
                    }
                    Divider()
                    Button("Cancel order", systemImage: "xmark.circle", role: .destructive) { confirmCancel = true }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Sprinkles.accent)
                }
                .accessibilityLabel("Order actions")
                .disabled(isReadOnly)
            }
        }
        .sheet(isPresented: $showEdit) { NewOrderView(editing: order) }
        .sheet(isPresented: $showDuplicate) { NewOrderView(duplicating: order) }
        .sheet(item: $requestSheet) { kind in
            if let bakery = bakeries.first {
                PaymentRequestSheet(order: order, bakery: bakery, kind: kind)
            }
        }
        .sheet(item: $paymentSheet) { kind in
            RecordPaymentSheet(order: order, kind: kind)
                .presentationDetents([.medium])
        }
        .alert("Cancel this order?", isPresented: $confirmCancel) {
            Button("Cancel order", role: .destructive) { order.status = .cancelled; save() }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("It stays in your history and frees up the day.")
        }
        .onChange(of: photoItems) { _, items in Task { await addPhotos(items) } }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(order.customer?.shortName ?? "No customer")
                    .font(.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                Text([order.title, order.servings.map { "serves \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.crumbLabel)
                    .foregroundStyle(Sprinkles.muted)
            }
            Spacer()
            Pill(text: order.status.title, style: order.status == .cancelled ? .neutral : .mint)
        }
        .padding(.top, 8)
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailRow(label: order.fulfillment == .delivery ? "Delivery" : "Pickup",
                      value: order.pickupAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()))
            if order.fulfillment == .delivery, !order.address.isEmpty {
                DetailRow(label: "Address", value: order.address)
            }
            if !flavorLine.isEmpty { DetailRow(label: "Flavor", value: flavorLine) }
            if !order.designNotes.isEmpty { DetailRow(label: "Design", value: order.designNotes) }
            DetailRow(label: "Allergens",
                      value: order.allergens.isEmpty ? "None noted" : order.allergens.joined(separator: ", "),
                      valueColor: order.allergens.isEmpty ? Sprinkles.muted : Sprinkles.ink)
            if let allergies = order.customer?.allergies, !allergies.isEmpty {
                DetailRow(label: "Customer allergies", value: allergies, valueColor: Sprinkles.dueFG)
            }
            if !order.internalNotes.isEmpty { DetailRow(label: "Notes", value: order.internalNotes) }
        }
        .crumbCard()
    }

    private var flavorLine: String {
        [order.flavors, order.fillings.isEmpty ? "" : "\(order.fillings.lowercased()) filling"]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var photosSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Inspiration")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(order.photos.sorted { $0.createdAt < $1.createdAt }) { photo in
                    PhotoTile(photo: photo)
                        .contextMenu {
                            Button("Remove photo", systemImage: "trash", role: .destructive) { removePhoto(photo) }
                        }
                        .overlay(alignment: .topTrailing) {
                            if !isReadOnly {
                                // Visible remove button (the long-press menu still works too).
                                Button { removePhoto(photo) } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Sprinkles.ink.opacity(0.7))
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove photo")
                            }
                        }
                }
                if order.photos.count < 6 && !isReadOnly {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 6 - order.photos.count, matching: .images) {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Sprinkles.card)
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Sprinkles.outline, style: StrokeStyle(lineWidth: 2, dash: [6])))
                            .overlay(Image(systemName: "plus").font(.title2.weight(.bold)).foregroundStyle(Sprinkles.accent))
                            .aspectRatio(1, contentMode: .fit)
                    }
                    .accessibilityLabel("Add inspiration photo")
                }
            }
        }
    }

    private var moneyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailRow(label: "Price", value: Money.format(order.total, cents: true))
            CrumbDivider()
            if let paidAt = order.depositPaidAt {
                let method = order.payments.first { $0.kind == .deposit }?.method.title ?? order.paymentMethod?.title ?? ""
                DetailRow(label: "Deposit · \([method, paidAt.formatted(.dateTime.month(.abbreviated).day())].filter { !$0.isEmpty }.joined(separator: ", "))",
                          value: "✓ \(Money.format(order.depositDue, cents: true))",
                          valueColor: Sprinkles.paidFG)
            } else if order.depositDue > 0 {
                DetailRow(label: "Deposit due", value: Money.format(order.depositDue, cents: true), valueColor: Sprinkles.dueFG)
            }
            if order.isPaidInFull {
                DetailRow(label: "Balance", value: "✓ Paid in full", valueColor: Sprinkles.paidFG)
            } else {
                DetailRow(label: "Balance due \(balanceDueDate.formatted(.dateTime.month(.abbreviated).day()))",
                          value: Money.format(order.balanceDue, cents: true))
            }
        }
        .crumbCard()
    }

    private var balanceDueDate: Date {
        let days = bakeries.first?.balanceReminderDays ?? 3
        return Calendar.current.date(byAdding: .day, value: -days, to: order.pickupAt) ?? order.pickupAt
    }

    /// What's owed right now: the deposit until it's in, then the balance.
    private var requestKind: PaymentRequest.Kind? {
        guard order.status != .cancelled, !isReadOnly, order.status != .inquiry else { return nil }
        if !order.isDepositPaid && order.depositDue > 0 { return .deposit }
        if !order.isPaidInFull && order.balanceDue > 0 { return .balance }
        return nil
    }

    @ViewBuilder private var actions: some View {
        if let kind = requestKind, bakeries.first != nil {
            Button {
                requestSheet = kind
                Telemetry.track(.paymentRequestOpened, ["kind": kind == .deposit ? "deposit" : "balance"])
            } label: {
                Label("Request \(kind == .deposit ? "deposit" : "balance") · \(Money.format(kind == .deposit ? order.depositDue : order.balanceDue, cents: true))",
                      systemImage: "paperplane.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        HStack(spacing: 12) {
            if let bakery = bakeries.first {
                let docKind = OrderDocument.Kind.of(order)
                ShareLink(item: OrderPDF(order: order, bakery: bakery), preview: SharePreview("\(order.customer?.shortName ?? "Order") – \(docKind.rawValue)")) {
                    Text("Share \(docKind.rawValue.lowercased())")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            if order.status != .cancelled && !isReadOnly {
                primaryAction
            }
        }
    }

    /// The one next step for this order, walking the progress bar a stage at a time:
    /// deposit (or confirm) → start baking → ready → balance paid → picked up / delivered.
    @ViewBuilder private var primaryAction: some View {
        let delivery = order.fulfillment == .delivery
        let early: Set<OrderStatus> = [.inquiry, .quoted, .confirmed]
        Group {
            if early.contains(order.status) && !order.isDepositPaid && order.depositDue > 0 {
                Button("Deposit received") { paymentSheet = .deposit }
            } else if order.status == .inquiry || order.status == .quoted {
                Button("Confirm order") { advance(to: .confirmed) }
            } else if order.status == .confirmed {
                Button("Start baking") { advance(to: .inProgress) }
            } else if order.status == .inProgress {
                Button(delivery ? "Ready to deliver" : "Ready for pickup") { advance(to: .ready) }
            } else if order.status == .ready && !order.isPaidInFull {
                Button("Mark paid") { paymentSheet = .balance }
            } else if order.status == .ready {
                Button(delivery ? "Delivered" : "Picked up") { advance(to: .completed) }
            }
        }
        .buttonStyle(PrimaryButtonStyle())
    }

    private func advance(to status: OrderStatus) {
        order.status = status
        Telemetry.track(.orderStatusChanged, ["status": status.rawValue, "via": "next_step"])
        save()
    }

    // MARK: Actions

    private func save() {
        order.touch()
        try? context.save()
        ReminderScheduler.reschedule(for: order, bakery: bakeries.first)
    }

    private func removePhoto(_ photo: OrderPhoto) {
        if photo.storagePath != nil {
            context.insert(PendingDeletion(table: "order_photos", rowID: photo.id))
        }
        order.photos.removeAll { $0.id == photo.id }
        save()
        // The tile (and its context menu) may still be on screen; delete once it has gone.
        SafeDelete.afterClosing { context.delete(photo); try? context.save() }
    }

    private func addPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) {
                order.photos.append(OrderPhoto(kind: .inspiration, imageData: ImageDownscaler.jpeg(from: data)))
            }
        }
        photoItems = []
        save()
    }
}

extension PaymentKind: Identifiable { var id: String { rawValue } }

extension PaymentRequest.Kind: Identifiable {
    var id: String { self == .deposit ? "deposit" : "balance" }
}

// MARK: - Status progress bar

struct StatusProgress: View {
    let status: OrderStatus
    var onSelect: (OrderStatus) -> Void

    var body: some View {
        let steps = OrderStatus.progression
        let currentIndex = steps.firstIndex(of: status) ?? -1
        HStack(alignment: .top, spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.element) { index, step in
                Button { onSelect(step) } label: {
                    VStack(spacing: 6) {
                        Capsule()
                            .fill(index <= currentIndex ? Sprinkles.accent : Sprinkles.track)
                            .frame(height: 8)
                        Text(step.title)
                            .font(.nunito(11, index == currentIndex ? .black : .semibold))
                            .foregroundStyle(index <= currentIndex ? Sprinkles.ink : Sprinkles.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: Sprinkles.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status: \(status.title)")
    }
}

// MARK: - Photo tile

struct PhotoTile: View {
    let photo: OrderPhoto

    var body: some View {
        if photo.isAlive { content } else { Color.clear }
    }

    @ViewBuilder private var content: some View {
        Group {
            if let data = photo.imageData, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Sprinkles.softPink
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityLabel("Inspiration photo")
    }
}

enum ImageDownscaler {
    /// Keeps photos around 300 KB (spec running-cost assumption): longest side 1600 px, JPEG 0.75.
    static func jpeg(from data: Data, maxDimension: CGFloat = 1600) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }
}

// MARK: - Record payment

struct RecordPaymentSheet: View {
    @Bindable var order: Order
    let kind: PaymentKind
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var bakeries: [Bakery]

    @State private var amountText = ""
    @State private var method: PaymentMethod = .venmo

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                FieldLabel(text: "Amount")
                CrumbTextField(placeholder: "0", text: $amountText)
                    .keyboardType(.decimalPad)
                FieldLabel(text: "Paid with")
                FlowLayout(spacing: 8) {
                    ForEach(PaymentMethod.allCases) { m in
                        Chip(title: m.title, isSelected: method == m) { method = m }
                    }
                }
                Spacer()
                if amount == nil {
                    MissingHint("Enter an amount above $0 to save.")
                }
                Button(kind == .deposit ? "Save deposit" : "Save payment", action: record)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(amount == nil)
            }
            .padding(20)
            .crumbScreen()
            // Title in the bar next to Cancel, so the button never sits on top of it.
            .navigationTitle(kind == .deposit ? "Deposit received" : "Paid in full")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            amountText = "\(kind == .deposit ? order.depositDue : order.balanceDue)"
            method = order.paymentMethod ?? PaymentMethod.preferred.first ?? .venmo
        }
    }

    private var amount: Decimal? {
        Decimal(string: amountText, locale: .current).flatMap { $0 > 0 ? $0 : nil }
    }

    private func record() {
        guard let amount else { return }
        order.payments.append(PaymentEntry(kind: kind, amount: amount, method: method))
        order.paymentMethod = method
        switch kind {
        case .deposit:
            order.depositPaidAt = .now
            if order.status == .inquiry || order.status == .quoted { order.status = .confirmed }
        case .balance:
            if order.balanceDue <= 0 { order.balancePaidAt = .now }
        case .refund:
            break
        }
        order.touch()
        try? context.save()
        ReminderScheduler.reschedule(for: order, bakery: bakeries.first)
        Telemetry.track(.paymentRecorded, ["kind": kind.rawValue, "method": method.rawValue])
        dismiss()
    }
}
