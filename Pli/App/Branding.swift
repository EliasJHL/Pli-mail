import Foundation

/// Product naming lives in Config/Branding.xcconfig; code only reads it back.
enum Branding {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Pli"
}
