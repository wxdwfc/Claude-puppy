import Darwin
import Foundation

enum AntigravityProcess {
    /// `agy` accepts no positional prompts. Accept known TUI options only: all
    /// subcommands (including ACP/daemons), print options and remote agents fail closed.
    static func isInteractive(_ arguments: [String]) -> Bool {
        guard !arguments.isEmpty else { return false }
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            guard argument.first == "-" else { return false }
            if argument == "--" { return index + 1 == arguments.count }
            let option = argument.prefix { $0 != "=" }
            switch option {
            case "-i", "--prompt-interactive", "--conversation", "--agent", "--model", "--effort",
                 "--mode", "--add-dir", "--project", "--log-file", "--settings":
                if option.endIndex == argument.endIndex {
                    index += 1
                    guard index < arguments.count else { return false }
                }
            case "-c", "--continue", "--sandbox", "--new-project", "--dangerously-skip-permissions",
                 "--remote-control": // Share the local TUI; unlike --remote-agent this still runs locally.
                break
            default:
                return false
            }
            index += 1
        }
        return true
    }

    /// Hooks execute in agy itself or via its `sh -c` child (macOS may report
    /// `/bin/bash` for sh). Never look through an arbitrary tool/IDE subprocess
    /// to find an unrelated interactive ancestor further up the tree.
    static func findCLI(startingAt start: Int32 = getppid()) -> CodexProcess.Identity? {
        var pid = start
        guard var path = executable(pid) else { return nil }
        if path == "/bin/sh" || path == "/bin/bash" {
            guard CodexProcess.arguments(pid)?.dropFirst().first == "-c",
                  let shell = CodexProcess.info(pid) else { return nil }
            pid = Int32(shell.pbi_ppid)
            guard let parentPath = executable(pid) else { return nil }
            path = parentPath
        }
        guard path.hasSuffix("/agy"), !path.contains(".app/Contents/"),
              let info = CodexProcess.info(pid), info.e_tdev != 0, info.e_tdev != UInt32.max,
              let stdin = vnode(pid, STDIN_FILENO), stdin.vst_rdev == info.e_tdev,
              let args = CodexProcess.arguments(pid), isInteractive(args) else { return nil }

        // An inner agy launched as a tool can have a fresh PTY of its own.
        var parent = Int32(info.pbi_ppid)
        while parent > 1 {
            if executable(parent)?.hasSuffix("/agy") == true { return nil }
            // A normal terminal login can have a root-owned parent that returns EPERM.
            // It cannot invalidate the already verified local agy + controlling terminal.
            guard let ancestor = CodexProcess.info(parent), ancestor.pbi_ppid != UInt32(parent) else { break }
            parent = Int32(ancestor.pbi_ppid)
        }
        return CodexProcess.Identity(pid: pid, startedSeconds: info.pbi_start_tvsec,
                                     startedMicros: info.pbi_start_tvusec)
    }

    /// 1.5.12 holds the foreground conversation's presence file open in the
    /// TUI process. Stale files survive crashes and other terminals may share a
    /// workspace. Verify the actual vnode without opening the conversation or
    /// reading any file (including the CLI's workspace-keyed history cache).
    static func ownsConversation(_ id: String, process: CodexProcess.Identity) -> Bool {
        guard id.utf8.count == 36, UUID(uuidString: id) != nil else { return false }
        let home = getenv("HOME").map { URL(fileURLWithPath: String(cString: $0), isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        let lock = home.appendingPathComponent(".gemini/antigravity-cli/presence/\(id).lock")
        return holdsPresenceFile(lock, process: process)
    }

    static func holdsPresenceFile(_ file: URL, process: CodexProcess.Identity) -> Bool {
        var target = stat()
        guard lstat(file.path, &target) == 0, (target.st_mode & S_IFMT) == S_IFREG else { return false }
        let pid = process.pid
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        let stride = MemoryLayout<proc_fdinfo>.stride
        guard size > 0 else { return false }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let bytes = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard bytes > 0 else { return false }
        for descriptor in fds.prefix(Int(bytes) / stride) where descriptor.proc_fdtype == PROX_FDTYPE_VNODE {
            if let fd = vnode(pid, descriptor.proc_fd), fd.vst_dev == UInt32(bitPattern: target.st_dev),
               fd.vst_ino == target.st_ino {
                return CodexProcess.identity(pid) == process
            }
        }
        return false
    }

    private static func vnode(_ pid: Int32, _ descriptor: Int32) -> vinfo_stat? {
        var fd = vnode_fdinfo()
        let size = Int32(MemoryLayout<vnode_fdinfo>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDVNODEINFO, &fd, size) == size else { return nil }
        return fd.pvi.vi_stat
    }

    private static func executable(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }
}
