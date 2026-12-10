import SwiftUI
import ContactsUI

/// Picked contact details. The system contact picker needs no Contacts permission:
/// the app only receives the one contact the baker chooses.
struct PickedContact {
    var name: String
    var phone: String
    var email: String
    var birthday: Date?
}

extension View {
    /// Presents the system contact picker. (CNContactPickerViewController can't be hosted directly in a
    /// SwiftUI sheet, so a tiny invisible controller presents it.)
    func contactPicker(isPresented: Binding<Bool>, onPick: @escaping (PickedContact) -> Void) -> some View {
        background(ContactPickerPresenter(isPresented: isPresented, onPick: onPick).frame(width: 0, height: 0))
    }
}

private struct ContactPickerPresenter: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var onPick: (PickedContact) -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard isPresented, host.presentedViewController == nil else { return }
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey, CNContactEmailAddressesKey, CNContactBirthdayKey]
        DispatchQueue.main.async { host.present(picker, animated: true) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: ContactPickerPresenter
        init(parent: ContactPickerPresenter) { self.parent = parent }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            parent.isPresented = false
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = CNContactFormatter.string(from: contact, style: .fullName)
                ?? [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            var birthday: Date?
            if var comps = contact.birthday {
                if comps.year == nil { comps.year = 2000 } // year unknown: any leap year keeps Feb 29
                birthday = Calendar(identifier: .gregorian).date(from: comps)
            }
            parent.onPick(PickedContact(
                name: name.isEmpty ? (contact.organizationName.isEmpty ? "New customer" : contact.organizationName) : name,
                phone: contact.phoneNumbers.first?.value.stringValue ?? "",
                email: (contact.emailAddresses.first?.value as String?) ?? "",
                birthday: birthday
            ))
            parent.isPresented = false
        }
    }
}

extension Customer {
    /// Digits only, for matching phone numbers typed different ways.
    static func digits(_ phone: String) -> String { phone.filter(\.isNumber) }
}
