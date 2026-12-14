import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Accounts", systemImage: "at") { AccountsSettings() }
            Tab("Notifications", systemImage: "bell.badge") { NotchSettings() }
            Tab("Accessibility", systemImage: "accessibility") { AccessibilityPreferences() }
            Tab("Intelligence", systemImage: "sparkles") { IntelligenceSettings() }
        }
        .frame(width: 520)
        .scenePadding()
    }
}

private struct GeneralSettings: View {
    @AppStorage(ListDensity.storageKey) private var density = ListDensity.standard

    var body: some View {
        Form {
            Picker("Message list", selection: $density) {
                ForEach(ListDensity.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup)
            Text("Compact shows two lines per message. Text sizes stay the same.")
                .font(Typography.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct NotchSettings: View {
    @AppStorage(NotchPreferences.enabledKey) private var enabled = true
    @AppStorage(NotchPreferences.dismissKey) private var dismissAfter = NotchPreferences.defaultDismiss
    @AppStorage(MenuBarLabel.showsUnreadKey) private var showsUnread = false

    var body: some View {
        Form {
            Section("Menu Bar") {
                Toggle("Show unread count", isOn: $showsUnread)
            }
            Section {
                Toggle("Show sign-in codes from the notch", isOn: $enabled)
                Picker("Hide after", selection: $dismissAfter) {
                    ForEach(NotchPreferences.dismissChoices, id: \.self) { seconds in
                        Text(seconds == 0 ? "When copied or closed" : "\(Int(seconds)) seconds").tag(seconds)
                    }
                }
                .disabled(!enabled)
            } footer: {
                Text("Hovering over a code keeps it on screen. On displays without a notch, codes appear just below the menu bar.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Show a Test Code") { NotchController.shared.present(DemoMailbox.simulatedCodeAlert) }
                    .disabled(!enabled)
            }
        }
        .formStyle(.grouped)
    }
}

/// Pli's own settings can only add to the system's accessibility settings, never turn them off.
private struct AccessibilityPreferences: View {
    @AppStorage(AccessibilitySettings.reduceMotionKey) private var reduceMotion = false
    @AppStorage(AccessibilitySettings.reduceTransparencyKey) private var solidPanels = false
    @AppStorage(AccessibilitySettings.increaseContrastKey) private var outlinedPanels = false

    var body: some View {
        Form {
            Section {
                Toggle("Reduce motion", isOn: $reduceMotion)
                Toggle("Solid panels", isOn: $solidPanels)
                Toggle("Outline panels", isOn: $outlinedPanels)
            } footer: {
                Text("These apply in \(Branding.name) even when they're off in System Settings. When they're on in System Settings, they always apply.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct IntelligenceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Engine") {
                LabeledContent("Answers come from") {
                    HStack(spacing: Space.s) {
                        Text(model.ai.descriptor.name)
                        if model.ai.descriptor.isSimulated { DemoBadge() }
                    }
                }
                LabeledContent("Status") {
                    Text("Simulated responses for review. No model is connected.").foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Model", value: model.ai.model.displayName)
                LabeledContent("Runtime", value: "MLX")
                LabeledContent("Status") { status }
                LabeledContent("Size on disk", value: ByteCountFormatter.string(fromByteCount: model.ai.model.approximateBytes, countStyle: .file))
                LabeledContent("This Mac", value: "\(LocalModelLocator.physicalMemory) memory")
            } header: {
                Text("Local model")
            } footer: {
                Text("Planned: the model is downloaded only after you approve it and runs on this Mac. Not yet connected or tested.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("Download Model…") {}
                    .disabled(true)
                    .help("Installing a model needs approval. Planned for phase 7.")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var status: some View {
        switch model.ai.modelState {
        case .notInstalled: Text("Not installed").foregroundStyle(.secondary)
        case .incomplete: Text("Incomplete download").foregroundStyle(.orange)
        case .installed(let bytes):
            Text("Installed · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))").foregroundStyle(.green)
        }
    }
}
