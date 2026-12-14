import MailEngine
import MailSync
import SwiftUI

/// The database could not be opened: say so rather than showing an empty mailbox.
struct LibraryErrorView: View {
    let reason: String

    var body: some View {
        ContentUnavailableView {
            Label("Mail Unavailable", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("\(Branding.name) couldn't open its mail database. \(reason)")
        }
        .background(Surface.reader)
    }
}

// MARK: - Adding an account

struct AccountSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var provider: AccountProvider?
    @State private var name = ""
    @State private var address = ""
    @State private var password = ""
    @State private var host = ""
    @State private var port = 993
    @State private var username = ""
    @State private var usesPassword = false
    @State private var working = false
    @State private var error: String?
    @FocusState private var focusedField: Bool

    /// Closes the setup: dismisses the sheet, or returns to the welcome.
    let onClose: () -> Void

    init(start: AccountProvider? = nil, onClose: @escaping () -> Void) {
        _provider = State(initialValue: start)
        _port = State(initialValue: start?.defaultPort ?? 993)
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let provider {
                form(provider)
            } else {
                providers
            }
        }
        .frame(width: 440)
        .disabled(working)
    }

    private var providers: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Add an Account")
                .font(.system(size: 15, weight: .semibold))
            VStack(spacing: 2) {
                ForEach(AccountProvider.allCases) { option in
                    let available = option.oauth != nil || option.acceptsPassword
                    Button {
                        provider = option
                        port = option.defaultPort
                        usesPassword = option.oauth == nil
                        error = nil
                    } label: {
                        HStack(spacing: Space.m) {
                            ProviderLogo(provider: option.mailProvider, size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title).font(.system(size: 13, weight: .medium))
                                Text(option.requirement).font(Typography.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if available {
                                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, Space.m)
                        .frame(height: 46)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.quiet)
                    .disabled(!available)
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(Space.xl)
    }

    private func form(_ provider: AccountProvider) -> some View {
        let oauth = provider.oauth
        let password = usesPassword || oauth == nil
        return VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name, prompt: Text("Shown in the sidebar"))
                    TextField("Email", text: $address, prompt: Text("name@example.com"))
                        .textContentType(.emailAddress)
                        .focused($focusedField)
                    if provider == .imap {
                        TextField("IMAP Server", text: $host, prompt: Text("imap.example.com"))
                        TextField("Username", text: $username, prompt: Text("Same as email"))
                    }
                    if provider == .proton || provider == .imap {
                        TextField("Port", value: $port, format: .number.grouping(.never))
                    }
                    if password {
                        SecureField(passwordLabel(provider), text: $password)
                    }
                } header: {
                    HStack(spacing: Space.s) {
                        ProviderLogo(provider: provider.mailProvider, size: 18)
                        Text(provider.title)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: Space.s) {
                        if let note = provider.setupNote(usingPassword: password) {
                            Text(note).foregroundStyle(.secondary)
                        }
                        HStack(spacing: Space.l) {
                            if password, let help = provider.passwordHelp {
                                Button(provider == .proton ? "Bridge settings" : "How to create an app password") { openURL(help) }
                                    .buttonStyle(.link)
                            }
                            if oauth != nil, provider.acceptsPassword {
                                Button(usesPassword ? "Sign in with \(provider.companyName) instead" : "Use an app password instead") {
                                    usesPassword.toggle()
                                    error = nil
                                }
                                .buttonStyle(.link)
                            }
                        }
                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .accessibilityAddTraits(.isStaticText)
                        }
                    }
                    .font(Typography.caption)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Back") {
                    self.provider = nil
                    error = nil
                }
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel, action: onClose)
                    .keyboardShortcut(.cancelAction)
                if let oauth, !password {
                    Button("Continue with \(provider.companyName)") { signIn(provider, oauth: oauth) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!address.contains("@"))
                } else {
                    Button("Sign In") { signIn(provider, oauth: nil) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(address.isEmpty || self.password.isEmpty || (provider == .imap && host.isEmpty))
                }
            }
            .padding([.horizontal, .bottom], Space.xl)
        }
        .onAppear { focusedField = true }
    }

    private func passwordLabel(_ provider: AccountProvider) -> LocalizedStringKey {
        switch provider {
        case .proton: "Bridge Password"
        case .imap: "Password"
        default: "App Password"
        }
    }

    private func signIn(_ provider: AccountProvider, oauth: OAuthConfiguration?) {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                // The provider's page runs in the system's web authentication sheet; Pli never sees the password.
                var tokens: OAuthTokens?
                if let oauth { tokens = try await OAuthSignIn.authorize(oauth, loginHint: address) }
                try await model.library.add(.init(
                    provider: provider, name: name, address: address, password: tokens == nil ? password : "",
                    host: host, port: port, username: username, tokens: tokens))
                password = ""
                model.setDemo(false)
                onClose()
            } catch OAuthError.cancelled {
                // Closed the sign-in page: nothing to report.
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension AccountProvider {
    var requirement: String {
        switch self {
        case .iCloud: String(localized: "App-specific password from your Apple Account")
        case .gmail:
            oauth != nil ? String(localized: "Sign in with Google") : String(localized: "App password · needs 2-Step Verification")
        case .outlook: oauth != nil ? String(localized: "Sign in with Microsoft") : String(localized: "Microsoft sign-in isn't set up in this build")
        case .fastmail: String(localized: "App password from Fastmail settings")
        case .proton: String(localized: "Through Proton Mail Bridge · paid plans")
        case .imap: String(localized: "Any server with IMAP over TLS")
        }
    }

    var companyName: String { self == .outlook ? "Microsoft" : "Google" }

    func setupNote(usingPassword: Bool) -> String? {
        switch self {
        case .gmail where usingPassword:
            String(localized: "Works with personal accounts that use 2-Step Verification. Work accounts may require Google sign-in.")
        case .proton:
            String(localized: "Proton Mail Bridge must be running. In Bridge, set Advanced settings › Connection mode to SSL, then copy the password Bridge shows for this account.")
        case .imap: String(localized: "Encrypted connection (implicit TLS) only.")
        default: nil
        }
    }
}

// MARK: - Sync status

/// The sidebar's last line: where synchronization stands, and what to do when it's stuck.
struct SyncFooter: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let library = model.library
        HStack(spacing: Space.s + 1) {
            content(library)
            Spacer(minLength: 0)
        }
        .font(Typography.caption)
        .padding(.horizontal, Space.xl + 2)
        .frame(minHeight: 38)
        .overlay(alignment: .top) { Rectangle().fill(Color.separatorSoft).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func content(_ library: MailLibrary) -> some View {
        let states = library.status
        if let failed = model.accounts.first(where: { states[$0.id] == .signInFailed }) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text("Sign-in failed · \(failed.name)").lineLimit(1)
            SettingsLink { Text("Fix…") }.buttonStyle(.link)
        } else if !library.isOnline {
            Image(systemName: "wifi.slash").foregroundStyle(.secondary)
            Text("Offline · showing saved mail").foregroundStyle(.secondary)
        } else if let retry = states.values.compactMap({ if case .failed(_, let at) = $0 { at } else { nil } }).min() {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary)
            Text("Couldn't connect · retrying \(retry, style: .relative)").foregroundStyle(.secondary).lineLimit(1)
            Button("Retry") { library.syncNow() }.buttonStyle(.link)
        } else if library.isSyncing {
            ProgressView().controlSize(.mini)
            Text(progressText(states)).foregroundStyle(.secondary).lineLimit(1)
        } else if let updated = library.lastUpdated {
            Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
            Text("Updated \(updated, style: .relative) ago").foregroundStyle(.secondary)
        } else {
            Text("Waiting to sync").foregroundStyle(.secondary)
        }
    }

    private func progressText(_ states: [Account.ID: MailLibrary.SyncStatus]) -> String {
        for case .syncing(let progress?) in states.values where progress.total > 0 {
            return String(localized: "\(progress.mailbox) · \(progress.fetched) of \(progress.total)")
        }
        return String(localized: "Checking for mail…")
    }
}

// MARK: - Settings

struct AccountsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var removing: Account?

    var body: some View {
        Form {
            Section {
                if model.library.accounts.isEmpty {
                    Text("No accounts yet.").foregroundStyle(.secondary)
                }
                ForEach(model.library.accounts) { account in
                    HStack(spacing: Space.m) {
                        AccountTile(account: account)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(account.name).font(.system(size: 13, weight: .medium))
                            Text(account.address).font(Typography.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(statusText(model.library.status[account.id])).font(Typography.caption).foregroundStyle(.secondary)
                        Button("Remove…") { removing = account }
                    }
                }
            } footer: {
                Text("Read-only for now: \(Branding.name) downloads mail but never changes it on the server. Passwords are kept in the Keychain.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Add Account…") { adding = true }
                    .disabled(model.library.store == nil)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $adding) { AccountSetupView { adding = false } }
        .confirmationDialog(
            "Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { account in
            Button("Remove from This Mac", role: .destructive) { model.library.remove(account.id) }
        } message: { _ in
            Text("Its downloaded mail and saved password are deleted from this Mac. Nothing changes on the server.")
        }
    }

    private func statusText(_ status: MailLibrary.SyncStatus?) -> String {
        switch status {
        case .syncing: String(localized: "Syncing…")
        case .upToDate(let date): String(localized: "Updated \(date.formatted(.relative(presentation: .named)))")
        case .offline: String(localized: "Offline")
        case .signInFailed: String(localized: "Sign-in failed")
        case .failed: String(localized: "Can't connect")
        case .idle, nil: ""
        }
    }
}
