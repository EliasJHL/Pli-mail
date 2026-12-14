import CoreText
import SwiftUI

/// First launch: the brand's sky, then adding an account on the same page.
/// Follows the landing page: morning light, photographic clouds, a paper plane, upright Bodoni
/// with a short blue italic phrase.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var settingUp = false

    var body: some View {
        ZStack {
            SkyBackground()
            VStack(spacing: 0) {
                BrandLockup()
                    .padding(.top, 56)
                headline
                    .padding(.top, settingUp ? 28 : 64)
                if settingUp {
                    AccountSetupView(start: model.setupProvider) { withAnimation(.snappy) { settingUp = false } }
                        .background(Surface.reader, in: .rect(cornerRadius: 22, style: .continuous))
                        .windowShadow()
                        .padding(.top, 32)
                        .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                } else {
                    Text("A lighter, more thoughtful email app for Mac.")
                        .font(.system(size: 19))
                        .foregroundStyle(Sky.ink(colorScheme))
                        .padding(.top, 26)
                    actions
                        .padding(.top, 30)
                        .transition(.opacity)
                }
                Spacer(minLength: Space.xl)
                Text("Mail stays on this Mac. \(Branding.name) only reads your mailbox for now: nothing on the server changes.")
                    .font(Typography.caption)
                    .foregroundStyle(Sky.muted(colorScheme))
                    .multilineTextAlignment(.center)
                    .padding(.bottom, Space.xl)
            }
            .padding(.horizontal, Space.xxl)
        }
        .onAppear { settingUp = model.setupProvider != nil || model.isAccountSetupOpen }
        .onChange(of: model.isAccountSetupOpen) { _, open in
            // "Add Account…" from the menu opens the form here rather than in a sheet.
            if open {
                model.isAccountSetupOpen = false
                withAnimation(.snappy) { settingUp = true }
            }
        }
    }

    private var headline: some View {
        let size: CGFloat = settingUp ? 52 : 76
        let accent = colorScheme == .dark ? Sky.paleBlue : Brand.signatureBlue
        // Bodoni's tall line box would leave a gap; the landing page sets lines at 0.99 em.
        return VStack(spacing: -size * 0.5) {
            Text("Take your inbox")
                .font(DisplayFont.bodoni(size, weight: 560))
            Text("to \(Text("new heights.").font(DisplayFont.bodoni(size, weight: 510, italic: true)).foregroundStyle(accent))")
                .font(DisplayFont.bodoni(size, weight: 560))
        }
        .tracking(-size * 0.04)
        .lineSpacing(0)
        .foregroundStyle(Sky.ink(colorScheme))
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: Space.xl) {
            Button {
                withAnimation(.snappy) { settingUp = true }
            } label: {
                Label("Add an Account", systemImage: "at")
            }
            .buttonStyle(.skyCapsule)
            .keyboardShortcut(.defaultAction)
            Button("Explore the demo") { model.setDemo(true) }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Sky.muted(colorScheme))
                .pointerStyle(.link)
        }
    }
}

/// The icon beside the wordmark, as in the landing page header.
private struct BrandLockup: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: Space.s + 2) {
            Image(nsImage: Brand.appIcon)
                .resizable()
                .frame(width: 34, height: 34)
            Text(Branding.name)
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Sky.ink(colorScheme))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sky

enum Sky {
    static let paleBlue = Color(red: 0xA8 / 255, green: 0xCE / 255, blue: 0xFF / 255)
    static let base = Color(red: 0xDC / 255, green: 0xEE / 255, blue: 0xFF / 255)
    static let night = Color(red: 0x11 / 255, green: 0x19 / 255, blue: 0x23 / 255)

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255)
    }

    static func muted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white.opacity(0.7) : Color(red: 0x4B / 255, green: 0x56 / 255, blue: 0x66 / 255)
    }

    static func image(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "webp").flatMap(NSImage.init(contentsOf:))
    }
}

/// Sky photograph, softened at the centre so the lettering stays crisp, with two cloud banks
/// drifting at the edges. At night the same sky sits under a navy veil.
private struct SkyBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var drift = false

    private var reduceMotion: Bool { systemReduceMotion || AccessibilitySettings.reduceMotion }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                (colorScheme == .dark ? Sky.night : Sky.base)
                if let sky = Sky.image("sky") {
                    Image(nsImage: sky).resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height)
                }
                // The vista: brightens the middle where the headline sits.
                RadialGradient(colors: [Color.white.opacity(0.87), .clear], center: UnitPoint(x: 0.5, y: 0.33), startRadius: 0, endRadius: size.width * 0.45)
                LinearGradient(
                    stops: [.init(color: Color(white: 0.92).opacity(0.85), location: 0), .init(color: .white.opacity(0.6), location: 0.32),
                            .init(color: .white.opacity(0.15), location: 0.7)],
                    startPoint: .top, endPoint: .bottom)
                cloud("cloud", width: size.width * 0.65, x: -size.width * 0.32, y: size.height * 0.36, opacity: 0.55, phase: 0)
                cloud("bank", width: size.width * 0.54, x: size.width * 0.50, y: size.height * 0.28, opacity: 0.74, phase: 1)
                if colorScheme == .dark {
                    // Night: deep at the zenith, thinning towards the horizon so the clouds still catch light.
                    LinearGradient(
                        stops: [.init(color: Sky.night.opacity(0.94), location: 0), .init(color: Color(red: 0.07, green: 0.12, blue: 0.22).opacity(0.8), location: 0.55),
                                .init(color: Color(red: 0.10, green: 0.17, blue: 0.30).opacity(0.62), location: 1)],
                        startPoint: .top, endPoint: .bottom)
                }
                if let plane = Sky.image("plane") {
                    Image(nsImage: plane)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 128)
                        .rotationEffect(.degrees(-6))
                        .shadow(color: Color(red: 0.15, green: 0.32, blue: 0.57).opacity(0.19), radius: 13, x: 3, y: 14)
                        .offset(y: drift ? -6 : 6)
                        .position(x: size.width / 2 + min(size.width * 0.29, 447), y: 150)
                        .opacity(colorScheme == .dark ? 0.85 : 1)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 10).repeatForever(autoreverses: true)) { drift = true }
        }
    }

    private func cloud(_ name: String, width: CGFloat, x: CGFloat, y: CGFloat, opacity: Double, phase: Double) -> some View {
        Group {
            if let image = Sky.image(name) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: width)
                    .brightness(0.08)
                    // Photographs end in a hard edge; fade it out as the landing page does.
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .clear, location: 0.99)], startPoint: .top, endPoint: .bottom))
                    .opacity(colorScheme == .dark ? opacity * 0.8 : opacity)
                    // Clouds drift a few points sideways, never across the lettering.
                    .offset(x: x + (drift ? 14 : -14) * (phase == 0 ? 1 : -1), y: y)
            }
        }
    }
}

// MARK: - Display type

/// Bodoni Moda (SIL Open Font License, bundled) for the onboarding headline only.
enum DisplayFont {
    private static let registered: Bool = {
        for name in ["BodoniModa-Roman", "BodoniModa-Italic"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "woff2") else { return false }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()

    static func bodoni(_ size: CGFloat, weight: CGFloat, italic: Bool = false) -> Font {
        guard registered else { return .system(size: size, weight: .medium, design: .serif) }
        var attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: "Bodoni Moda",
            // Weight and a fixed optical size of 16, as on the landing page.
            kCTFontVariationAttribute: [0x7767_6874: weight, 0x6F70_737A: 16] as [Int: CGFloat],
        ]
        if italic { attributes[kCTFontTraitsAttribute] = [kCTFontSymbolicTrait: CTFontSymbolicTraits.traitItalic.rawValue] }
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
    }
}

// MARK: - Pieces

/// The landing page's access button: a blue capsule that lifts on hover and gives on press.
struct SkyCapsuleButtonStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(height: 46)
            .background(Brand.signatureBlue.mix(with: .black, by: hovering ? 0.12 : 0), in: Capsule())
            .shadow(color: Brand.signatureBlue.opacity(0.28), radius: 12, y: 6)
            .offset(y: hovering && !configuration.isPressed ? -1 : 0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.18), value: hovering)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

extension ButtonStyle where Self == SkyCapsuleButtonStyle {
    static var skyCapsule: SkyCapsuleButtonStyle { SkyCapsuleButtonStyle() }
}

extension View {
    /// Layered, diffuse blue shadows for windows and dialogs floating over the sky.
    func windowShadow() -> some View {
        shadow(color: Color(red: 0.11, green: 0.25, blue: 0.44).opacity(0.26), radius: 37, y: 42)
            .shadow(color: Color(red: 0.10, green: 0.24, blue: 0.41).opacity(0.18), radius: 15, y: 14)
            .shadow(color: Color(red: 0.08, green: 0.21, blue: 0.39).opacity(0.05), radius: 2, y: 2)
    }
}
