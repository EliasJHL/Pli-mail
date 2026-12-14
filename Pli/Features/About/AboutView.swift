import SwiftUI

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return String(localized: "Version \(short) (\(build))")
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: Brand.deepBlue.opacity(0.25), radius: 14, y: 8)
                .padding(.top, Space.xxxl)
            Text(Branding.name)
                .font(.system(size: 30, weight: .semibold))
                .padding(.top, Space.l)
            Text(Brand.tagline)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text(version)
                .font(Typography.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .padding(.top, Space.l)
            Label("Development build · demo data only", systemImage: "flask")
                .labelStyle(CompactLabelStyle())
                .font(Typography.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Space.m)
                .frame(height: 24)
                .background(Color.quietFill, in: Capsule())
                .padding(.top, Space.xl)
                .padding(.bottom, Space.xxxl)
        }
        .frame(width: 320)
        .background(Surface.reader)
    }
}
