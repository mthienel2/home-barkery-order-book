import SwiftUI
import UIKit

/// Where support lives. Pages are served from the `site/` folder via Cloudflare Pages.
enum Links {
    static let supportEmail = "support@crumblebake.com"
    static let website = URL(string: "https://crumblebake.com")!
    static let support = URL(string: "https://crumblebake.com/support")!
    static let privacy = URL(string: "https://crumblebake.com/privacy")!
    /// Apple's standard EULA (subscriptions use it unless the app ships its own terms).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    /// A pre-filled email to support with the details we'd ask for anyway.
    static func supportMail(subject: String = "Crumblebake help") -> URL {
        let body = "\n\n\n—\nApp \(AppInfo.version) · \(AppInfo.deviceModel) · iOS \(AppInfo.osVersion)"
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = supportEmail
        c.queryItems = [URLQueryItem(name: "subject", value: subject), URLQueryItem(name: "body", value: body)]
        return c.url ?? URL(string: "mailto:\(supportEmail)")!
    }
}

enum AppInfo {
    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    /// Hardware identifier such as "iPhone16,1" (more useful for support than "iPhone").
    static var deviceModel: String {
        var info = utsname()
        uname(&info)
        let id = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return id.isEmpty ? UIDevice.current.model : id
    }

    static var osVersion: String { UIDevice.current.systemVersion }
}

/// Settings › Help & feedback: send feedback in the app, email support, and the support / privacy pages.
struct HelpView: View {
    @Environment(SyncService.self) private var sync
    @Environment(\.openURL) private var openURL

    @State private var message = ""
    @State private var wantsReply = false
    @State private var replyTo = ""
    @State private var sending = false
    @State private var status: String?
    @State private var sent = false

    var body: some View {
        Form {
            Section {
                TextField("What’s working, what’s missing, what’s annoying…", text: $message, axis: .vertical)
                    .lineLimit(4...10)
                Toggle("I’d like a reply", isOn: $wantsReply)
                if wantsReply {
                    TextField("Your email", text: $replyTo)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Button(action: send) {
                    if sending { ProgressView() } else { Text("Send feedback").fontWeight(.black) }
                }
                .disabled(sending || trimmed.isEmpty || (wantsReply && !replyTo.contains("@")))
                if !sending && !sent {
                    if trimmed.isEmpty {
                        MissingHint("Write a message to send it.")
                    } else if wantsReply && !replyTo.contains("@") {
                        MissingHint("Add your email so we can reply.")
                    }
                }
                if let status {
                    Text(status).font(.crumbLabelBold).foregroundStyle(sent ? Sprinkles.paidFG : Sprinkles.dueFG)
                }
            } header: { Text("Send feedback") } footer: {
                Text("Goes straight to the person building Crumblebake. Your app version and device model are included.")
            }

            Section("Get help") {
                Button { openURL(Links.supportMail()) } label: {
                    LabeledContent("Email support", value: Links.supportEmail)
                }
                Link("Help page", destination: Links.support)
                Link("Privacy policy", destination: Links.privacy)
            }

            Section {
                LabeledContent("Version", value: AppInfo.version)
            }
        }
        .font(.crumbBody)
        .tint(Sprinkles.accent)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Sprinkles.background)
        .navigationTitle("Help & feedback")
        .onAppear { if replyTo.isEmpty { replyTo = sync.accountEmail ?? "" } }
    }

    private var trimmed: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func send() {
        sending = true
        status = nil
        Task {
            do {
                try await sync.sendFeedback(trimmed, replyTo: wantsReply ? replyTo.trimmingCharacters(in: .whitespaces) : nil)
                message = ""
                sent = true
                status = "Thanks! Your feedback was sent."
            } catch {
                sent = false
                status = "Couldn’t send it right now. You can email \(Links.supportEmail) instead."
            }
            sending = false
        }
    }
}
