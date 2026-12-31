import Foundation

/// One private directory per authorization. The run flag can stay untouched for
/// days, so it must not live in a temporary directory subject to regular cleanup.
struct PowerChannel {
    let directory: URL

    init(in support: URL) throws {
        let files = FileManager.default
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try files.createDirectory(at: support, withIntermediateDirectories: true, attributes: permissions)
        directory = support.appendingPathComponent("Power-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: permissions)
        do {
            for name in ["run", "heartbeat", "waiting"] {
                try Data().write(to: directory.appendingPathComponent(name), options: .atomic)
            }
        } catch {
            close()
            throw error
        }
    }

    var quotedPath: String {
        "'" + directory.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    func has(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    func set(_ name: String, _ on: Bool) {
        let url = directory.appendingPathComponent(name)
        if on { try? Data().write(to: url, options: .atomic) }
        else if has(name) { try? FileManager.default.removeItem(at: url) }
    }

    func close() {
        set("run", false)
        try? FileManager.default.removeItem(at: directory)
    }
}
