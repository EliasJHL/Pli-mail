import Foundation

/// A local model the app knows how to run with MLX.
/// The repository ids are candidates: the final choice follows real benchmarks on this Mac.
struct LocalModelSpec: Hashable, Sendable {
    var repository: String
    var displayName: String
    var approximateBytes: Int64
    var minimumMemory: UInt64

    static let qwen4B = LocalModelSpec(
        repository: "mlx-community/Qwen3-4B-Instruct-2507-4bit",
        displayName: "Qwen 4B Instruct · 4-bit",
        approximateBytes: 2_300_000_000,
        minimumMemory: 16 << 30)

    static let qwen8B = LocalModelSpec(
        repository: "mlx-community/Qwen3-8B-4bit",
        displayName: "Qwen 8B · 4-bit",
        approximateBytes: 4_600_000_000,
        minimumMemory: 32 << 30)

    /// 16 GB is shared with every other app; 8B only when there is real headroom.
    static var recommended: LocalModelSpec {
        ProcessInfo.processInfo.physicalMemory >= qwen8B.minimumMemory ? qwen8B : qwen4B
    }
}

enum LocalModelState: Hashable {
    case notInstalled
    case incomplete
    case installed(bytes: Int64)
}

/// Finds model weights inside the app's own container. Never looks at other apps' models.
enum LocalModelLocator {
    static var modelsDirectory: URL {
        URL.applicationSupportDirectory.appending(path: Branding.name, directoryHint: .isDirectory)
            .appending(path: "Models", directoryHint: .isDirectory)
    }

    static func directory(for spec: LocalModelSpec) -> URL {
        modelsDirectory.appending(path: spec.repository.replacingOccurrences(of: "/", with: "--"), directoryHint: .isDirectory)
    }

    static func state(of spec: LocalModelSpec) -> LocalModelState {
        let folder = directory(for: spec)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.fileSizeKey])
        else { return .notInstalled }
        let weights = files.filter { $0.pathExtension == "safetensors" }
        guard files.contains(where: { $0.lastPathComponent == "config.json" }), !weights.isEmpty else { return .incomplete }
        let bytes = weights.reduce(Int64(0)) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return .installed(bytes: bytes)
    }

    static var physicalMemory: String {
        ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
    }
}
