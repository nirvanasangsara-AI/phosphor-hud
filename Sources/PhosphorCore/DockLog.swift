import Foundation

/// Appends one line to `dock.log`. Directory creation is explicit. A failure is written to stderr
/// and returned so the caller can see why the file was not created.
public enum DockLog {
    public static func write(_ line: String, directory: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("dock.log")
            let data = Data((line + "\n").utf8)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else {
                try data.write(to: url, options: .atomic)
            }
            return nil
        } catch {
            let message = "Phosphor dock log failed: \(error.localizedDescription)\n"
            if let bytes = message.data(using: .utf8) {
                try? FileHandle.standardError.write(contentsOf: bytes)
            }
            fputs(message, stderr)
            fflush(stderr)
            return message
        }
    }
}
