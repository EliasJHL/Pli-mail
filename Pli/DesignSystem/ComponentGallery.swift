import MailEngine
import SwiftUI

/// Every reusable component in its states, for design review in both appearances.
struct ComponentGallery: View {
    @Environment(AppModel.self) private var model
    @State private var appearance: ColorScheme?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxxl) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Component Gallery").font(.system(size: 22, weight: .semibold))
                        Text("Reusable pieces of \(Branding.name), in every state.").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(ColorScheme?.none)
                        Text("Light").tag(ColorScheme?.some(.light))
                        Text("Dark").tag(ColorScheme?.some(.dark))
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                section("Accounts") {
                    HStack(spacing: Space.xxl) {
                        ForEach(model.accounts) { account in
                            VStack(spacing: Space.m) {
                                AccountTile(account: account, size: 30, isSelected: account.id == "lumen", unreadCount: model.unreadCount(account: account))
                                Text(account.name).font(Typography.caption).foregroundStyle(.secondary)
                            }
                        }
                        Divider().frame(height: 40)
                        ForEach(MailProvider.allCases, id: \.self) { provider in
                            VStack(spacing: Space.m) {
                                ProviderBadge(provider: provider, size: 16)
                                Text(provider.displayName).font(Typography.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                section("Senders") {
                    HStack(spacing: Space.xl) {
                        ForEach([DemoMailbox.maya, DemoMailbox.lucia, DemoMailbox.theo, DemoMailbox.harbor, DemoMailbox.keystone, DemoMailbox.northline], id: \.address) {
                            SenderAvatar(contact: $0, size: 36)
                        }
                        SenderAvatar(contact: DemoMailbox.maya, size: 36, account: model.accounts[1])
                        SenderAvatar(contact: DemoMailbox.harbor, size: 36, account: model.accounts[3])
                    }
                }

                section("Tags and codes") {
                    VStack(alignment: .leading, spacing: Space.l) {
                        HStack(spacing: Space.s) {
                            ForEach(MessageTag.allCases, id: \.self) { TagBadge(tag: $0) }
                        }
                        HStack(spacing: Space.l) {
                            CodeChip(code: VerificationCode(value: "482913"))
                            CodeChip(code: VerificationCode(value: "K7QM2X"))
                            CountBadge(count: 3)
                            CountBadge(count: 128)
                            UnreadDot()
                            DemoBadge()
                        }
                        HStack(spacing: Space.s) {
                            ForEach(["⌘K", "⇧⌘R", "⌃⌘A", "esc", "↩"], id: \.self) { KeyCap(text: $0) }
                        }
                    }
                }

                section("Buttons") {
                    HStack(spacing: Space.l) {
                        Button("Reply", systemImage: "arrowshape.turn.up.left") {}.buttonStyle(.glassProminent)
                        Button("Forward", systemImage: "arrowshape.turn.up.right") {}.buttonStyle(.glass)
                        Button { } label: { Label("3 trackers blocked", systemImage: "shield.lefthalf.filled") }
                            .buttonStyle(.pill).labelStyle(CompactLabelStyle())
                        Button { } label: { Image(systemName: "flag") }.buttonStyle(.quiet)
                        Button { } label: { Image(systemName: "ellipsis") }.buttonStyle(.quiet)
                        Button("Disabled") {}.buttonStyle(.pill).disabled(true)
                    }
                }

                if let message = model.message("maya-launch") {
                    section("Message row") {
                        MessageRow(message: message)
                            .padding(.horizontal, Space.s)
                            .frame(width: 380)
                            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: Radius.card))
                    }
                    section("Summary") {
                        SummaryCard(message: message).frame(maxWidth: 640)
                    }
                }

                if let message = model.message("harbor-code"), let code = message.verificationCode {
                    section("Code card") {
                        CodeCard(message: message, code: code).frame(maxWidth: 640)
                    }
                }

                section("Attachments") {
                    HStack(spacing: Space.m) {
                        ForEach(model.message("maya-launch")?.attachments ?? []) { AttachmentTile(attachment: $0).frame(width: 240) }
                    }
                }

                section("Notch") {
                    Button("Show the notch") { NotchController.shared.present(DemoMailbox.simulatedCodeAlert) }
                        .buttonStyle(.glass)
                }
            }
            .padding(Space.xxxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(appearance)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(title).font(Typography.sectionHeader).foregroundStyle(.secondary).textCase(.uppercase)
            content()
        }
    }
}
