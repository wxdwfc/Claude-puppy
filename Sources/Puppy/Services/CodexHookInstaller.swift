import Foundation

enum CodexHookInstaller {
    private static let files: CLIHookInstallation = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let override = ProcessInfo.processInfo.environment["CODEX_HOME"]
        let root = override.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        return CLIHookInstallation(settings: root.appendingPathComponent("hooks.json"),
                                   binary: home.appendingPathComponent(".puppy/bin/puppy-codex"),
                                   directory: CodexSessionReader.directory, receiverFlag: "--codex-hook")
    }()

    static func edit(_ settings: [String: Any], command: String, install: Bool) throws -> [String: Any] {
        var result = settings
        if let value = result["hooks"], !(value is [String: Any]) { throw CLIHookInstallation.Failure("hooks 必须是 JSON 对象") }
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        for event in CodexHook.events {
            if let value = hooks[event], !(value is [[String: Any]]) { throw CLIHookInstallation.Failure("\(event) 必须是数组") }
            var groups: [[String: Any]] = []
            for var group in hooks[event] as? [[String: Any]] ?? [] {
                guard let handlers = group["hooks"] as? [[String: Any]] else {
                    throw CLIHookInstallation.Failure("\(event) 的 hooks 必须是数组")
                }
                let kept = handlers.filter { $0["command"] as? String != command }
                // Preserve untouched groups verbatim, including custom group metadata.
                if kept.count == handlers.count { groups.append(group) }
                else if !kept.isEmpty { group["hooks"] = kept; groups.append(group) }
            }
            if install {
                // Sync prevents hooks overtaking each other; no output means no decisions.
                groups.append(["hooks": [["type": "command", "command": command, "timeout": 1]]])
            }
            if groups.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = groups }
        }
        if hooks.isEmpty { result.removeValue(forKey: "hooks") } else { result["hooks"] = hooks }
        return result
    }

    static func run(install: Bool) -> Int32 {
        do {
            try files.update(install: install, source: Bundle.main.executableURL, edit: edit)
            if install {
                print("已安装 Codex CLI hooks: \(files.settings.path)")
                print("命令: \(files.command)")
                print("在 Codex 的 /hooks 中审阅并信任 Puppy hooks,然后新开或恢复 CLI 会话。")
                print("只采集本地交互式 CLI;不接管审批,不读取聊天记录。")
                print("Codex 0.157+ 需以 codex --no-daemon 启动,否则 hooks 在共享 daemon 中运行,找不到对应终端。")
            } else {
                print("已移除 Puppy 的 Codex hooks。已运行的 CLI 需重启才能停止旧 hooks。")
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data("Codex hook 配置失败: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}
