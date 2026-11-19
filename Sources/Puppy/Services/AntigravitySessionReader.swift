import Foundation

enum AntigravitySessionReader {
    static let directory: URL = {
        if let path = ProcessInfo.processInfo.environment["PUPPY_ANTIGRAVITY_SESSIONS_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".puppy/antigravity-sessions", isDirectory: true)
    }()

    static func scan(directory: URL = directory,
                     identity: (Int32) -> CodexProcess.Identity? = CodexProcess.identity) -> [SessionInfo] {
        AntigravitySessionRecord.liveSessions(in: directory, identity: identity)
    }
}

struct AntigravitySessionRecord: Codable, HookSessionSnapshot {
    enum State: String, Codable {
        case idle, busy, completed, interrupted, error, stopped

        var status: SessionStatus {
            switch self {
            case .idle, .completed: return .idle
            case .busy: return .busy
            case .interrupted: return .other("已中断")
            case .error: return .other("出错")
            case .stopped: return .other("已停止")
            }
        }
    }

    var schemaVersion = 1
    let process: CodexProcess.Identity
    let conversationID: String
    let cwd: String?
    let state: State
    let statusAt: Date

    var info: SessionInfo {
        SessionInfo(provider: .antigravity, explicitCompletedAt: state == .completed ? statusAt : nil,
                    pid: process.pid, sessionId: conversationID, cwd: cwd, name: nil,
                    kind: "interactive", entrypoint: "cli", version: nil,
                    status: state.status, waitingFor: nil,
                    startedAt: Date(timeIntervalSince1970: Double(process.startedSeconds)),
                    statusUpdatedAt: statusAt)
    }
}
