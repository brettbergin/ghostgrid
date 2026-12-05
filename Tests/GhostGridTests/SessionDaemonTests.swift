#if os(macOS)
    import Darwin
    import Foundation
    import Testing
    @testable import GhostGridCore

    /// End to end against the built ghostgrid-sessiond: a shell keeps
    /// running when its pane disconnects, a reattach replays its output and
    /// takes input again, and terminating it ends it for good.
    @Suite(.serialized)
    struct SessionDaemonTests {
        /// A blocking test client: one socket, one decoder.
        final class Client {
            let fd: Int32
            var decoder = SessionFrameDecoder()

            init?(socket path: String) {
                fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
                var address = sockaddr_un()
                address.sun_family = sa_family_t(AF_UNIX)
                let bytes = Array(path.utf8CString)
                withUnsafeMutableBytes(of: &address.sun_path) { raw in bytes.withUnsafeBytes { raw.copyMemory(from: $0) } }
                let result = withUnsafePointer(to: &address) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                    }
                }
                guard result == 0 else {
                    Darwin.close(fd)
                    return nil
                }
            }

            func send(_ message: SessionMessage) {
                let data = message.encoded()
                _ = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            }

            /// Messages until `done` says stop, or `timeout` seconds pass.
            func receive(timeout: Double = 5, until done: ([SessionMessage]) -> Bool) -> [SessionMessage] {
                var messages: [SessionMessage] = []
                let deadline = Date().addingTimeInterval(timeout)
                var buffer = [UInt8](repeating: 0, count: 65536)
                while !done(messages), Date() < deadline {
                    var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
                    guard poll(&poller, 1, 100) > 0 else { continue }
                    let count = Darwin.read(fd, &buffer, buffer.count)
                    guard count > 0 else { break }
                    messages += decoder.append(Data(buffer[0..<count]))
                }
                return messages
            }

            deinit { Darwin.close(fd) }
        }

        static func output(_ messages: [SessionMessage]) -> String {
            messages.map { message -> String in
                switch message {
                case let .output(data), let .attached(_, data): String(decoding: data, as: UTF8.self)
                default: ""
                }
            }.joined()
        }

        /// The built helper: next to the test bundle, else in this
        /// package's .build/debug.
        static var helper: String? {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
            let candidates = Bundle.allBundles.filter { $0.bundlePath.hasSuffix(".xctest") }
                .map { $0.bundleURL.deletingLastPathComponent().appendingPathComponent("ghostgrid-sessiond").path }
                + [root.appendingPathComponent(".build/debug/ghostgrid-sessiond").path]
            return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
        }

        @Test func aShellOutlivesItsPaneAndComesBackWithItsOutput() throws {
            let helper = try #require(Self.helper, "ghostgrid-sessiond was not built next to the tests")
            // Short path: sockaddr_un holds about 100 bytes.
            let socket = "/tmp/gg-test-\(getpid()).sock"
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            defer {
                daemon.terminate()
                unlink(socket)
            }
            var first: Client?
            for _ in 0..<50 where first == nil {
                usleep(50000)
                first = Client(socket: socket)
            }
            let pane = try #require(first, "sessiond did not start listening")

            // Start a shell that prints a marker, then echoes what it reads.
            pane.send(.hello(version: SessionMessage.protocolVersion))
            pane.send(.create(SessionLaunch(
                id: "t1", executable: "/bin/sh", arguments: ["sh", "-c", "echo ready-marker; exec cat"],
                environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm"], workingDirectory: "/tmp",
            )))
            let started = pane.receive { Self.output($0).contains("ready-marker") }
            #expect(started.contains(.welcome(version: SessionMessage.protocolVersion)))
            #expect(Self.output(started).contains("ready-marker"))

            // The pane goes away (ghostgrid quit): the shell keeps running.
            first = nil
            usleep(300_000)

            // A new ghostgrid reattaches and gets the earlier output back.
            let again = try #require(Client(socket: socket))
            again.send(.hello(version: SessionMessage.protocolVersion))
            again.send(.attach(id: "t1"))
            let attached = again.receive { $0.contains { if case .attached = $0 { true } else { false } } }
            let replay = attached.compactMap { if case let .attached(id, data) = $0 { (id, data) } else { nil } }.first
            #expect(replay?.0 == "t1")
            #expect(replay.map { String(decoding: $0.1, as: UTF8.self) }?.contains("ready-marker") == true)
            #expect(replay?.1.starts(with: Data("\u{1B}c".utf8)) == true, "replays start with a reset")

            // It still takes input.
            again.send(.input(Data("ping-marker\n".utf8)))
            #expect(Self.output(again.receive { Self.output($0).contains("ping-marker") }).contains("ping-marker"))

            // Terminating ends it, and it cannot be reattached.
            again.send(.terminate)
            let ended = again.receive { $0.contains { if case .exited = $0 { true } else { false } } }
            #expect(ended.contains { if case .exited = $0 { true } else { false } })
            let late = try #require(Client(socket: socket))
            late.send(.hello(version: SessionMessage.protocolVersion))
            late.send(.attach(id: "t1"))
            #expect(late.receive { $0.contains(.failure("no such session")) }.contains(.failure("no such session")))
        }

        /// A shell's tty edits UTF-8 by character (iutf8): backspace over a
        /// multibyte character removes all of it and rubs out one column.
        @Test func aShellsTtyErasesWholeCharacters() throws {
            let helper = try #require(Self.helper, "ghostgrid-sessiond was not built next to the tests")
            let socket = "/tmp/gg-test-u-\(getpid()).sock"
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            defer {
                daemon.terminate()
                unlink(socket)
            }
            var client: Client?
            for _ in 0..<50 where client == nil {
                usleep(50000)
                client = Client(socket: socket)
            }
            let pane = try #require(client, "sessiond did not start listening")
            pane.send(.hello(version: SessionMessage.protocolVersion))
            pane.send(.create(SessionLaunch(
                id: "u1", executable: "/bin/sh",
                arguments: ["sh", "-c", "stty -a; echo ready-marker; read line; printf '<%s>\\n' \"$line\""],
                environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm"], workingDirectory: "/tmp",
            )))
            let modes = Self.output(pane.receive { Self.output($0).contains("ready-marker") })
            #expect(modes.contains(" iutf8"), "the tty is in UTF-8 mode")
            #expect(!modes.contains("-iutf8"))

            // "aé", backspace, "b": the tty's own line editing leaves "ab".
            pane.send(.input(Data("a\u{E9}\u{7F}b\n".utf8)))
            let line = Self.output(pane.receive { Self.output($0).contains(">") })
            #expect(line.contains("<ab>"))
        }

        /// A paste larger than the tty's queues into a program that reads
        /// lines: the helper keeps reading the program's output while the
        /// rest of the paste waits, so the paste goes through and the
        /// helper keeps answering. It used to wait for the tty to take the
        /// input on its only queue, never read the output, and hang.
        @Test func aLargePasteDoesNotHangTheHelper() throws {
            let helper = try #require(Self.helper, "ghostgrid-sessiond was not built next to the tests")
            let socket = "/tmp/gg-test-p-\(getpid()).sock"
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            defer {
                daemon.terminate()
                unlink(socket)
            }
            var client: Client?
            for _ in 0..<50 where client == nil {
                usleep(50000)
                client = Client(socket: socket)
            }
            let pane = try #require(client, "sessiond did not start listening")
            pane.send(.hello(version: SessionMessage.protocolVersion))
            pane.send(.create(SessionLaunch(
                id: "p1", executable: "/bin/sh", arguments: ["sh", "-c", "echo ready-marker; exec cat"],
                environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm"], workingDirectory: "/tmp",
            )))
            #expect(Self.output(pane.receive { Self.output($0).contains("ready-marker") }).contains("ready-marker"))

            // 256 KB of lines, written by another thread while this one
            // reads the output, as the app does.
            var paste = Data()
            for line in 0..<4096 {
                paste.append(Data("line \(line) \(String(repeating: "x", count: 48))\n".utf8))
            }
            paste.append(Data("paste-end-marker\n".utf8))
            let frame = SessionMessage.input(paste).encoded()
            let fd = pane.fd
            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            Thread.detachNewThread {
                frame.withUnsafeBytes { raw in
                    var offset = 0
                    while offset < raw.count {
                        let written = Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset)
                        if written <= 0 { return }
                        offset += written
                    }
                }
            }
            let echoed = Self.output(pane.receive(timeout: 30) { Self.output($0).contains("paste-end-marker") })
            #expect(echoed.contains("paste-end-marker"), "the whole paste went through")

            // The helper still answers another pane.
            let other = try #require(Client(socket: socket))
            other.send(.hello(version: SessionMessage.protocolVersion))
            let welcome = SessionMessage.welcome(version: SessionMessage.protocolVersion)
            #expect(other.receive { $0.contains(welcome) }.contains(welcome))
        }

        /// A shell that closes its tty and exits later is waited for: its
        /// own exit code is reported (it used to be reported as 0 when the
        /// tty closed, and the shell was left a zombie).
        @Test func aShellThatClosesItsTtyFirstReportsItsExitCode() throws {
            let helper = try #require(Self.helper, "ghostgrid-sessiond was not built next to the tests")
            let socket = "/tmp/gg-test-z-\(getpid()).sock"
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            defer {
                daemon.terminate()
                unlink(socket)
            }
            var client: Client?
            for _ in 0..<50 where client == nil {
                usleep(50000)
                client = Client(socket: socket)
            }
            let pane = try #require(client, "sessiond did not start listening")
            pane.send(.hello(version: SessionMessage.protocolVersion))
            pane.send(.create(SessionLaunch(
                id: "z1", executable: "/bin/sh",
                arguments: ["sh", "-c", "exec </dev/null >/dev/null 2>&1; sleep 1; exit 3"],
                environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm"], workingDirectory: "/tmp",
            )))
            let ended = pane.receive(timeout: 10) { $0.contains { if case .exited = $0 { true } else { false } } }
            #expect(ended.contains(.exited(code: 3)))
        }

        /// Stopped by a signal, the helper logs who sent it.
        @Test func aSignalIsLoggedWithItsSender() throws {
            let helper = try #require(Self.helper)
            let socket = "/tmp/gg-test-s-\(getpid()).sock"
            let log = FileManager.default.temporaryDirectory.appendingPathComponent("gg-sessiond-\(getpid()).log").path
            defer {
                unlink(socket)
                unlink(log)
            }
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket, "--log", log]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            var client: Client?
            for _ in 0..<50 where client == nil {
                usleep(50000)
                client = Client(socket: socket)
            }
            _ = try #require(client, "sessiond did not start listening")
            kill(daemon.processIdentifier, SIGTERM)
            daemon.waitUntilExit()
            let text = try String(contentsOfFile: log, encoding: .utf8)
            #expect(text.contains("signal 15 from pid \(getpid()) "), "\(text)")
        }

        @Test func aWrongProtocolVersionIsRefused() throws {
            let helper = try #require(Self.helper)
            let socket = "/tmp/gg-test-v-\(getpid()).sock"
            let daemon = Process()
            daemon.executableURL = URL(fileURLWithPath: helper)
            daemon.arguments = ["--socket", socket]
            daemon.standardError = FileHandle.nullDevice
            try daemon.run()
            defer {
                daemon.terminate()
                unlink(socket)
            }
            var client: Client?
            for _ in 0..<50 where client == nil {
                usleep(50000)
                client = Client(socket: socket)
            }
            let pane = try #require(client)
            pane.send(.hello(version: 999))
            #expect(pane.receive { $0.contains(.failure("protocol version mismatch")) }.contains(.failure("protocol version mismatch")))
        }
    }
#endif
