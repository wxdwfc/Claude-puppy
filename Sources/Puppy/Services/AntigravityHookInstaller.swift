import Foundation

enum AntigravityHookInstaller {
    static func run(install: Bool) -> Int32 {
        do {
            try configure(install: install, home: FileManager.default.homeDirectoryForCurrentUser,
                          directory: AntigravitySessionReader.directory, source: Bundle.main.executableURL)
            return 0
        } catch {
            FileHandle.standardError.write(Data("Antigravity hook 配置失败: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    static func configure(install: Bool, home: URL, directory: URL, source: URL?) throws {
        let files = CLIHookInstallation(settings: home.appendingPathComponent(".gemini/config/hooks.json"),
                                        binary: home.appendingPathComponent(".puppy/bin/puppy-antigravity"),
                                        directory: directory, receiverFlag: "--antigravity-hook")
        try files.update(install: install, source: source, edit: edit)
        print("\(install ? "已安装" : "已移除") Puppy 的 Antigravity CLI hooks: \(files.settings.path)")
        print("请新开 agy 会话以使用新配置。")
    }

    private static func edit(_ settings: [String: Any], command: String, install: Bool) throws -> [String: Any] {
        let name = "puppy"
        var result = settings
        var expected: [String: Any] = [:]
        for event in AntigravityHook.events {
            expected[event] = [["type": "command", "command": "\(command) \(event)", "timeout": 5]]
        }
        if let existing = settings[name] {
            // A shared name isn't proof of ownership. Require our exact handlers and no extras.
            // `enabled` is a user preference: reinstall must not turn a disabled hook back on.
            if var group = existing as? [String: Any] {
                let enabled = group.removeValue(forKey: "enabled")
                if (enabled == nil || enabled is Bool), NSDictionary(dictionary: expected).isEqual(to: group) {
                    if !install { result.removeValue(forKey: name) }
                    return result
                }
            }
            throw CLIHookInstallation.Failure("hooks.json 已有不同的 \"\(name)\" 分组,不会改动它;请先手动调整。")
        }
        if install { result[name] = expected }
        return result
    }
}
