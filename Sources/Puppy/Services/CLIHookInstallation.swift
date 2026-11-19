import Darwin
import Foundation

/// Installs a stable executable and edits a provider's JSON without touching it on a no-op.
/// The provider decides which entries it owns before any files are created or replaced.
struct CLIHookInstallation {
    let settings: URL
    let binary: URL
    let directory: URL
    let receiverFlag: String

    var command: String {
        "'" + binary.path.replacingOccurrences(of: "'", with: "'\\''") + "' " + receiverFlag
    }

    func update(install: Bool, source: URL?,
                edit: ([String: Any], String, Bool) throws -> [String: Any]) throws {
        let fm = FileManager.default
        // Update the target of a dotfiles symlink, not the link itself.
        let target = settings.resolvingSymlinksInPath()
        let original: Data?
        do { original = try Data(contentsOf: target) }
        catch CocoaError.fileReadNoSuchFile {
            if (try? fm.destinationOfSymbolicLink(atPath: settings.path)) != nil {
                throw Failure("\(settings.path) 是失效的符号链接,未修改")
            }
            original = nil
        }
        let object: [String: Any]
        if let original {
            guard let decoded = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                throw Failure("hooks.json 不是 JSON 对象,未修改")
            }
            object = decoded
        } else { object = [:] }
        let changed = try edit(object, command, install)
        if install {
            guard let source else { throw Failure("找不到 Puppy 可执行文件") }
            try copyExecutable(from: source)
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        guard !NSDictionary(dictionary: changed).isEqual(to: object) else { return }
        let data = try JSONSerialization.data(withJSONObject: changed, options: [.prettyPrinted, .sortedKeys])
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if original != nil {
            let backup = target.appendingPathExtension("puppy-\(UUID().uuidString).bak")
            try fm.copyItem(at: target, to: backup)
            print("备份: \(backup.path)")
        }
        try data.write(to: target, options: .atomic)
    }

    private func copyExecutable(from source: URL) throws {
        let fm = FileManager.default
        let source = source.resolvingSymlinksInPath()
        guard source != binary.resolvingSymlinksInPath() else { return }
        try fm.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        let staging = binary.appendingPathExtension("\(UUID().uuidString).new")
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: source, to: staging)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: staging.path)
        guard rename(staging.path, binary.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
