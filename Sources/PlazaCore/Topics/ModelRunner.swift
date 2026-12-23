import Foundation

/// The model that sorts (the `app-ai-model` skill: ChatGPT runs the apps on Adam's own subscription, Claude stays selectable). IDs are
/// pinned; an unknown stored one falls back to the default.
public enum ModelChoices {
    public static let all: [(id: String, name: String)] = [
        ("gpt-6-luna", "ChatGPT 6 Luna"), ("gpt-6.2-sol", "ChatGPT 6.2 Sol"), ("gpt-6.2-astra", "ChatGPT 6.2 Astra"),
        ("claude-haiku-5-5", "Claude Haiku 5.5"), ("claude-sonnet-5-6", "Claude Sonnet 5.6"),
    ]
    public static let model = "gpt-6-luna", effort = "low"      // cheap, bulk sorting
    public static let efforts = ["low", "medium", "high"]
    public static func known(_ id: String?) -> String { all.contains { $0.id == id } ? id! : model }
}

/// One question to a model through its own command-line program, which keeps its own sign-in: Plaza never sees a token or a key.
public enum ModelRunner {
    public enum Problem: LocalizedError, Equatable {
        case missing(String), signedOut, failed(String)
        public var errorDescription: String? {
            switch self {
            case .missing(let app): return "\(app) isn't on this Mac"
            case .signedOut: return "Not signed in"
            case .failed(let why): return why
            }
        }
    }

    public static var codex: URL? {
        first(["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", "~/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
               "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "~/.local/bin/codex"])
    }
    public static var claude: URL? { first(["~/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]) }
    private static func first(_ paths: [String]) -> URL? {
        paths.map { NSString(string: $0).expandingTildeInPath }.first(where: FileManager.default.isExecutableFile).map(URL.init(fileURLWithPath:))
    }

    public static func chatGPTSignedIn() async -> Bool {
        guard let codex, let r = try? await Shell.run(codex, ["login", "status"], timeout: 15) else { return false }
        return r.ok && (r.text + r.stderr).contains("Logged in")
    }

    /// Opens OpenAI's own sign-in page in the browser and waits for it.
    public static func signIn() async throws {
        guard let codex else { throw Problem.missing("ChatGPT") }
        guard try await Shell.run(codex, ["login"], timeout: 300).ok else { throw Problem.signedOut }
    }

    /// The question goes in as text, the answer comes back as text: no tools, no shell, no saved session, an empty work folder.
    public static func ask(_ prompt: String, schema: String, model: String, effort: String) async throws -> String {
        let work = Paths.scratch.appendingPathComponent("ask-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let gpt = model.hasPrefix("gpt-")
        guard let tool = gpt ? codex : claude else { throw Problem.missing(gpt ? "ChatGPT" : "Claude Code") }
        let schemaFile = work.appendingPathComponent("schema.json"), out = work.appendingPathComponent("out.txt")
        try Data(schema.utf8).write(to: schemaFile)
        let off = ["apps", "browser_use", "computer_use", "plugins", "shell_tool", "unified_exec", "image_generation", "hooks", "goals"].flatMap { ["--disable", $0] }
        let args = gpt
            ? ["exec", "-m", model, "-c", "model_reasoning_effort=\(effort)", "-s", "read-only", "--ephemeral", "--ignore-user-config",
               "--skip-git-repo-check"] + off + ["-C", work.path, "--output-schema", schemaFile.path, "-o", out.path, "-"]
            : ["-p", "--model", model, "--effort", effort, "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]
        let question = gpt ? prompt : prompt + "\n\nAnswer with JSON only, following this schema:\n" + schema
        let r = try await Shell.run(tool, args, input: question, folder: work, timeout: 240)
        let answer = gpt ? (try? String(contentsOf: out, encoding: .utf8)) ?? "" : r.text
        guard r.ok, !answer.isEmpty else {
            let log = (r.stderr + r.text).lowercased()
            if log.contains("not logged in") || log.contains("401") || log.contains("sign in again") { throw Problem.signedOut }
            if log.contains("usage limit") || log.contains("rate limit") || log.contains("429") { throw Problem.failed("Plan limit reached; tries again later") }
            throw Problem.failed("No answer (code \(r.status))")
        }
        return answer
    }
}
