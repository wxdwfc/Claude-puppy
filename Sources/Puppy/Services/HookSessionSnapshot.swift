import Foundation

/// Puppy-owned, per-PID snapshots written by local CLI hooks. A PID alone can be reused.
protocol HookSessionSnapshot: Decodable {
    var schemaVersion: Int { get }
    var process: CodexProcess.Identity { get }
    var info: SessionInfo { get }
}

extension HookSessionSnapshot {
    static func liveSessions(in directory: URL, identity: (Int32) -> CodexProcess.Identity?) -> [SessionInfo] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let decoder = JSONDecoder()
        return files.compactMap { url in
            guard url.pathExtension == "json" else { return nil }
            let stem = url.deletingPathExtension().lastPathComponent
            guard let pid = Int32(stem), pid > 0, stem == String(pid),
                  let live = identity(pid), live.pid == pid,
                  let data = try? Data(contentsOf: url),
                  let record = try? decoder.decode(Self.self, from: data),
                  record.schemaVersion == 1, record.process == live else { return nil }
            return record.info
        }
    }
}
