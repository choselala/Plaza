import Foundation

/// Runs a tool and captures its output. Used for yt-dlp, deno, ditto, codesign.
public enum Shell {
    public struct Result: Sendable {
        public let status: Int32
        public let stdout: Data
        public let stderr: String
        public var ok: Bool { status == 0 }
        public var text: String { String(data: stdout, encoding: .utf8) ?? "" }
    }

    public struct Failed: LocalizedError {
        public let tool: String
        public let status: Int32
        public let stderr: String
        public var errorDescription: String? {
            "\(tool) exited \(status): \(Redact.text(String(stderr.suffix(400))))"
        }
    }

    /// Runs off the calling thread; `timeout` kills the process if it hangs (a known yt-dlp failure mode).
    public static func run(_ tool: URL, _ args: [String], env: [String: String] = [:], input: String? = nil, folder: URL? = nil,
                           timeout: TimeInterval = 120) async throws -> Result {
        try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = tool
                p.arguments = args
                var e = ProcessInfo.processInfo.environment
                for (k, v) in env { e[k] = v }
                p.environment = e
                if let folder { p.currentDirectoryURL = folder }
                let stdin = Pipe()
                if input != nil { p.standardInput = stdin }
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                var outData = Data(), errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave()
                }
                group.enter()
                DispatchQueue.global().async {
                    errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave()
                }
                do { try p.run() } catch { cont.resume(throwing: error); return }
                if let input {
                    DispatchQueue.global().async {
                        let h = stdin.fileHandleForWriting
                        _ = fcntl(h.fileDescriptor, F_SETNOSIGPIPE, 1)      // a tool that quits early is an error, not a crash
                        try? h.write(contentsOf: Data(input.utf8)); try? h.close()
                    }
                }
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                p.waitUntilExit()
                killer.cancel()
                group.wait()
                cont.resume(returning: Result(status: p.terminationStatus, stdout: outData,
                                              stderr: String(data: errData, encoding: .utf8) ?? ""))
            }
        }
    }

    public static func checked(_ tool: URL, _ args: [String], env: [String: String] = [:],
                               timeout: TimeInterval = 120) async throws -> Result {
        let r = try await run(tool, args, env: env, timeout: timeout)
        guard r.ok else { throw Failed(tool: tool.lastPathComponent, status: r.status, stderr: r.stderr) }
        return r
    }
}
