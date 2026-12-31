// swiftc Source/n/PowerChannel.swift Source/Tests/PowerChannelTests.swift -o /tmp/PowerChannelTests && /tmp/PowerChannelTests
import Foundation

@main
struct PowerChannelTests {
    static func main() throws {
        let files = FileManager.default
        let sandbox = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: sandbox) }
        let support = sandbox.appendingPathComponent("User's Library/Application Support/Noctra")
        let channel = try PowerChannel(in: support)
        let next = try PowerChannel(in: support)
        defer { next.close() }

        precondition(channel.directory.deletingLastPathComponent().path == support.path)
        let permissions = try files.attributesOfItem(atPath: channel.directory.path)
        precondition(permissions[.posixPermissions] as? Int == 0o700)
        precondition(channel.has("run") && channel.has("waiting") && channel.has("heartbeat"))

        // A long-lived helper can outlast multiple rounds of temporary file cleanup.
        let run = channel.directory.appendingPathComponent("run")
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7 * 86400)], ofItemAtPath: run.path)
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/bin/sh")
        check.arguments = ["-c", "cd \(channel.quotedPath) && test -f run"]
        try check.run()
        check.waitUntilExit()
        precondition(check.terminationStatus == 0)

        channel.set("awake", true)
        precondition(channel.has("awake") && !next.has("awake"))
        channel.close()
        precondition(!files.fileExists(atPath: channel.directory.path) && next.has("run"))
        print("Power channel tests passed")
    }
}
