import Foundation

/// Appends one line to `dock.log`. Directory creation is explicit. A failure is written to stderr
/// and returned so the caller can see why the file was not created.
public enum DockLog {
    public static func write(_ line: String, directory: URL, name: String = "dock.log") -> String? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(name)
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

/// Hover hits and tooltip show/hide. Same directory rules as the dock log, file `hover.log`.
public enum HoverLog {
    public static func write(_ line: String, directory: URL) -> String? {
        DockLog.write(line, directory: directory, name: "hover.log")
    }
}

/// The rows a pinned day card registers for hover. Each one must carry non-empty text.
public struct HoverRegion: Equatable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }

    public static func card(_ notes: [DayCardNotes.Row]) -> [HoverRegion] {
        notes.map { HoverRegion(id: $0.id, text: $0.tip) }
    }
}
