import Foundation

/// Lightweight rolling diagnostic log (`~/Library/Logs/AppleMusicChorus/diagnostic.log`)
/// recording only state transitions (track changes, stops, clears, seeks, permission errors)
/// capped to 64 KB so troubleshooting playback issues takes seconds with negligible overhead.
final class DiagnosticLogger: @unchecked Sendable {
    static let shared = DiagnosticLogger()

    private let queue = DispatchQueue(label: "com.applemusicchorus.diaglog", qos: .utility)
    private let fileURL: URL
    private let maxBytes: UInt64 = 64 * 1024
    private let formatter: ISO8601DateFormatter

    private init() {
        let fm = FileManager.default
        let logsDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/AppleMusicChorus", isDirectory: true)
        try? fm.createDirectory(at: logsDir, withIntermediateDirectories: true)
        self.fileURL = logsDir.appendingPathComponent("diagnostic.log")
        self.formatter = ISO8601DateFormatter()
        self.formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func log(_ message: String) {
        let ts = formatter.string(from: Date())
        let line = "[\(ts)] \(message)\n"
        queue.async { [fileURL, maxBytes] in
            let fm = FileManager.default
            if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
               let size = attrs[.size] as? UInt64,
               size > maxBytes {
                if let existing = try? Data(contentsOf: fileURL) {
                    let keep = existing.suffix(Int(maxBytes / 2))
                    try? keep.write(to: fileURL, options: .atomic)
                }
            }
            guard let data = line.data(using: .utf8) else { return }
            if fm.fileExists(atPath: fileURL.path),
               let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
}
