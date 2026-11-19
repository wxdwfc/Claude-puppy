import Foundation
import Darwin

/// Observes lifecycle events only. Never registers a tool/approval hook or opens a transcript.
enum AntigravityHook {
    enum Event: String, CaseIterable {
        case sessionStart = "SessionStart", preInvocation = "PreInvocation", stop = "Stop"
    }
    static let events = Event.allCases.map(\.rawValue)

    // Decode only metadata. In particular, don't keep lastUserInput or follow transcriptPath.
    private struct Payload: Decodable {
        let conversationId: String
        let hookEventName: String?
        let cwd: String?
        let workspacePaths: [String]?
        let terminationReason: String?
        let fullyIdle: Bool?
        let error: String?

        var stopState: AntigravitySessionRecord.State {
            if terminationReason == "USER_CANCELED" { return .interrupted }
            if error?.isEmpty == false || terminationReason == "ERROR" { return .error }
            // The CLI's bundled contract calls this NO_TOOL_CALL; the public docs say model_stop.
            guard terminationReason == "NO_TOOL_CALL" || terminationReason == "model_stop" else { return .stopped }
            switch fullyIdle {
            case true?: return .completed
            case false?: return .busy  // The loop stopped but background tasks are still running.
            case nil: return .stopped  // Missing evidence is not success.
            }
        }
    }

    static func receive() -> Never {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--antigravity-hook"), i + 1 < args.count,
           let event = Event(rawValue: args[i + 1]), let process = AntigravityProcess.findCLI() {
            try? write(event, data: data, process: process, directory: AntigravitySessionReader.directory,
                       ownsConversation: AntigravityProcess.ownsConversation)
        }
        // agy expects a JSON reply even when the event was ignored. No instructions or decisions.
        print("{}")
        exit(0)
    }

    static func write(_ event: Event, data: Data, process: CodexProcess.Identity, directory: URL,
                      now: Date = Date(), ownsConversation: (String, CodexProcess.Identity) -> Bool) throws {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.hookEventName == nil || payload.hookEventName == event.rawValue else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        // A conversation switch can overlap the old conversation's last hook. Serialize
        // ownership check + update across hook processes; atomic rename alone only protects readers.
        let lock = open(directory.path, O_RDONLY | O_DIRECTORY | O_EXLOCK)
        guard lock >= 0 else { return }
        defer { close(lock) }
        guard ownsConversation(payload.conversationId, process) else { return }

        let url = directory.appendingPathComponent("\(process.pid).json")
        let old = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AntigravitySessionRecord.self, from: $0) }
        let same = old?.process == process && old?.conversationID == payload.conversationId
        let state: AntigravitySessionRecord.State
        switch event {
        case .sessionStart:
            guard !same else { return }
            state = .idle
        case .preInvocation:
            state = .busy
        case .stop:
            guard same, old?.state == .busy else { return }
            state = payload.stopState
        }
        func nonempty(_ s: String?) -> String? { s?.isEmpty == false ? s : nil }
        let cwd = nonempty(payload.cwd) ?? nonempty(payload.workspacePaths?.first) ?? (same ? old?.cwd : nil)
        if same, old?.state == state, old?.cwd == cwd { return }
        let record = AntigravitySessionRecord(process: process, conversationID: payload.conversationId,
                                               cwd: cwd, state: state, statusAt: now)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
    }
}
