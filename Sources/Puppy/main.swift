import AppKit

// 不用 @main + SwiftUI App lifecycle:无边框 nonactivating panel 跟它配合很别扭,
// 而且 headless 模式需要在 NSApplication 起来之前就分流。
let arguments = Set(CommandLine.arguments.dropFirst())

if arguments.contains("--codex-hook") { CodexHook.receive() }
if arguments.contains("--install-codex-hook") { exit(CodexHookInstaller.run(install: true)) }
if arguments.contains("--uninstall-codex-hook") { exit(CodexHookInstaller.run(install: false)) }
if arguments.contains("--antigravity-hook") { AntigravityHook.receive() }
if arguments.contains("--install-antigravity-hook") { exit(AntigravityHookInstaller.run(install: true)) }
if arguments.contains("--uninstall-antigravity-hook") { exit(AntigravityHookInstaller.run(install: false)) }

// 最先分流:这条是被 Claude Code 每一轮收尾时拉起来的,越短越好,
// 而且绝不能碰 stdout —— 见 StopHook.receive()。
if arguments.contains("--hook") {
    StopHook.receive()
}

if arguments.contains("--help") || arguments.contains("-h") {
    print("""
    puppy — Claude Code / Codex CLI / omp / Antigravity CLI 桌面宠物

      (无参数)   启动悬浮吉祥物
      --list     打印当前 session 表后退出
      --watch    持续打印 session 变化(FSEvents 驱动)
      --focus <pid>   单独验证 pid → tty → iTerm2 跳转
      --render <dir> [--skin <id>]  把每个状态的每一帧渲染成 PNG(目视检查;可指定皮肤)
      --shot <file> [--skin <id>]   离屏渲出 README 里那张图(不需要截屏授权)
      --export-skin <dir>  把内置皮肤按皮肤格式导出,拿来当自制皮肤的模板
      --skins    列出所有能用的皮肤(读不了的会说明原因)
      --install-hook / --uninstall-hook
                 往 ~/.claude/settings.json 里装/卸 Stop hook。
                 装上之后气泡能显示「这一轮干了什么」,不装也不影响其它功能
      --hook     hook 自己调的,不用手敲
      --install-codex-hook / --uninstall-codex-hook
                 往 $CODEX_HOME/hooks.json (默认 ~/.codex/hooks.json) 装/卸 Codex CLI 状态 hooks
      --codex-hook  Codex hook 自己调的,不用手敲
      --install-antigravity-hook / --uninstall-antigravity-hook
                 往 ~/.gemini/config/hooks.json 装/卸 Antigravity CLI 状态 hooks
    """)
    exit(0)
}

if arguments.contains("--install-hook") {
    exit(StopHook.install())
}

if arguments.contains("--uninstall-hook") {
    exit(StopHook.uninstall())
}

if arguments.contains("--skins") {
    MainActor.assumeIsolated { CLI.skins() }
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--export-skin") {
    let directory = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "."
    let target = URL(fileURLWithPath: directory, isDirectory: true)
    do {
        try MainActor.assumeIsolated { try SkinExporter.export(Sprites.builtIn, to: target) }
        print("已导出到 \(target.path)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("导出失败:\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

if arguments.contains("--list") {
    MainActor.assumeIsolated { CLI.list() }
    exit(0)
}

if arguments.contains("--watch") {
    MainActor.assumeIsolated { CLI.watch() }
}

if let index = CommandLine.arguments.firstIndex(of: "--focus"),
   CommandLine.arguments.count > index + 1,
   let pid = Int32(CommandLine.arguments[index + 1]) {
    MainActor.assumeIsolated { CLI.focus(pid: pid) }
}

if let index = CommandLine.arguments.firstIndex(of: "--shot") {
    let path = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "screenshot.png"
    let skinIndex = CommandLine.arguments.firstIndex(of: "--skin")
    let skinID = skinIndex.flatMap { CommandLine.arguments.count > $0 + 1 ? CommandLine.arguments[$0 + 1] : nil }
    MainActor.assumeIsolated { Shot.render(to: path, skinID: skinID) }
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--render") {
    let directory = CommandLine.arguments.count > index + 1 ? CommandLine.arguments[index + 1] : "."
    let skinIndex = CommandLine.arguments.firstIndex(of: "--skin")
    let skinID = skinIndex.flatMap { CommandLine.arguments.count > $0 + 1 ? CommandLine.arguments[$0 + 1] : nil }
    MainActor.assumeIsolated { Preview.renderAll(to: directory, skinID: skinID) }
    exit(0)
}

// 顶层代码在 SwiftPM 里是 nonisolated 的,但这里确实就是主线程。
let app = MainActor.assumeIsolated { () -> NSApplication in
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)     // 无 Dock 图标、不抢激活
    app.delegate = AppDelegate.shared
    return app
}
app.run()
