import SwiftUI

@main
struct PliApp: App {
    @State private var model = PliApp.makeModel()
    /// When Pli only hosts the unit tests, it opens no window and adds no menu bar item.
    @State private var showsMenuBarItem = !PliApp.isHostingTests

    static let isHostingTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    static func makeModel() -> AppModel {
        if isHostingTests { return AppModel(demo: true) }
        #if DEBUG
            resetIfAsked()
            if let model = DemoDirector.makeModel() { return model }
        #endif
        return AppModel()
    }

    #if DEBUG
        /// `-PliResetOnLaunch YES`: starts as on a Mac that never ran Pli. Removes only Pli's own
        /// data: preferences, local database and Pli's Keychain items.
        private static func resetIfAsked() {
            guard UserDefaults.standard.bool(forKey: "PliResetOnLaunch"), let domain = Bundle.main.bundleIdentifier else { return }
            try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: Branding.name))
            UserDefaults.standard.removePersistentDomain(forName: domain)
            SecItemDelete([kSecClass: kSecClassGenericPassword, kSecAttrService: domain + ".accounts"] as CFDictionary)
            print("Reset: Pli starts as on first launch")
        }
    #endif

    var body: some Scene {
        Window(Branding.name, id: "main") {
            MainWindow()
                .environment(model)
        }
        .defaultSize(width: 1360, height: 840)
        .defaultLaunchBehavior(Self.isHostingTests ? .suppressed : .automatic)
        .commands { PliCommands(model: model) }

        WindowGroup("New Message", id: "composer", for: ComposeSeed.self) { $seed in
            ComposerView(seed: seed ?? ComposeSeed(kind: .new))
                .environment(model)
        }
        .defaultSize(width: 680, height: 620)
        .windowResizability(.contentMinSize)

        Window("About \(Branding.name)", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)

        MenuBarExtra(isInserted: $showsMenuBarItem) {
            MenuBarPanel()
                .environment(model)
        } label: {
            MenuBarLabel(unread: model.messages.filter { $0.mailbox == .inbox && $0.isUnread }.count)
        }
        .menuBarExtraStyle(.window)

        #if DEBUG
            // Review only: the menu bar panel's own view, placed under the real status item for capture,
            // because SwiftUI offers no way to open a MenuBarExtra from code.
            Window("Menu Bar Preview", id: "menubarPreview") {
                MenuBarPanel()
                    .environment(model)
                    .background(.regularMaterial, in: .rect(cornerRadius: 12, style: .continuous))
            }
            .windowStyle(.plain)
            .windowResizability(.contentSize)
            .defaultLaunchBehavior(.suppressed)
        #endif

        Window("Component Gallery", id: "gallery") {
            ComponentGallery()
                .environment(model)
        }
        .defaultSize(width: 980, height: 760)

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        Group {
            if let reason = model.library.openError, !model.isDemo {
                LibraryErrorView(reason: reason)
            } else if model.showsWelcome {
                WelcomeView()
                    .toolbar(removing: .title)
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            } else {
                mail
            }
        }
        .frame(minWidth: 1040, minHeight: 620)
        .sheet(isPresented: Binding(get: { model.isAccountSetupOpen && !model.showsWelcome }, set: { model.isAccountSetupOpen = $0 })) {
            AccountSetupView(start: model.setupProvider) { model.isAccountSetupOpen = false }
        }
        .onAppear {
            model.openWindow = openWindow
            model.undoManager = undoManager
        }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        #if DEBUG
            .task { await DemoDirector.run(model) }
        #endif
    }

    private var mail: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 212, ideal: 240, max: 300)
        } content: {
            MessageListView()
                .navigationSplitViewColumnWidth(min: 330, ideal: 392, max: 520)
        } detail: {
            ReaderView()
                .navigationSplitViewColumnWidth(min: 460, ideal: 640)
        }
        .overlay { CommandPaletteOverlay() }
        .overlay(alignment: .bottomTrailing) {
            if model.isAssistantOpen {
                AssistantPanel()
                    .padding(.trailing, Space.xl)
                    .padding(.bottom, 64)
                    .transition(.scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
    }
}
