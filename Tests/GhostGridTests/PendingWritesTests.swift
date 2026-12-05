#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation
import Testing
@testable import GhostGridCore

/// Input to a shell and messages to sessiond are written without ever
/// waiting for the other end: what it does not take waits, in order.
struct PendingWritesTests {
    /// A non-blocking pipe: (read end, write end).
    static func pipePair() throws -> (Int32, Int32) {
        var ends: [Int32] = [0, 0]
        try #require(pipe(&ends) == 0)
        for end in ends {
            _ = fcntl(end, F_SETFL, fcntl(end, F_GETFL) | O_NONBLOCK)
        }
        return (ends[0], ends[1])
    }

    /// Everything readable from `fd` now.
    static func drain(_ fd: Int32) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer[0..<count])
        }
    }

    @Test func aFullDescriptorKeepsTheRestInsteadOfWaiting() throws {
        let (reader, writer) = try Self.pipePair()
        defer {
            close(reader)
            close(writer)
        }
        // Far more than a pipe holds, as a large paste is more than a tty's
        // input queue holds while the program is not reading.
        let paste = Data((0..<(1 << 20)).map { UInt8(truncatingIfNeeded: $0 * 7) })
        var pending = PendingWrites()
        pending.append(paste)
        let first = pending.flush(to: writer)
        #expect(first == .blocked, "returns at once, nothing read yet")
        #expect(pending.count > 0 && pending.count < paste.count)

        // The other end reads; each flush sends more, in order.
        var received = Data()
        for _ in 0..<1000 where !pending.isEmpty {
            received.append(Self.drain(reader))
            _ = pending.flush(to: writer)
        }
        received.append(Self.drain(reader))
        #expect(pending.isEmpty)
        #expect(received == paste)
    }

    @Test func laterBytesGoOutAfterTheWaitingOnes() {
        var pending = PendingWrites()
        var out = Data()
        var room = 3
        let take: (UnsafeRawBufferPointer) -> PendingWrites.Attempt = { raw in
            let count = min(room, raw.count)
            guard count > 0 else { return .wouldBlock }
            out.append(contentsOf: raw.prefix(count))
            room -= count
            return .wrote(count)
        }
        pending.append(Data("abcdef".utf8))
        let blocked = pending.flush(take)
        #expect(blocked == .blocked)
        pending.append(Data("gh".utf8))
        room = 100
        let drained = pending.flush(take)
        #expect(drained == .drained)
        #expect(String(decoding: out, as: UTF8.self) == "abcdefgh")
    }

    @Test func aWriteThatTakesNothingIsNotRetriedInALoop() {
        var pending = PendingWrites()
        pending.append(Data("x".utf8))
        var calls = 0
        let result = pending.flush { _ in
            calls += 1
            return .wrote(0)
        }
        #expect(result == .blocked)
        #expect(calls == 1)
        #expect(pending.count == 1)
    }

    @Test func aFailedDescriptorIsReported() {
        var pending = PendingWrites()
        pending.append(Data("x".utf8))
        let failed = pending.flush { _ in .failed }
        #expect(failed == .failed)
        pending.removeAll()
        #expect(pending.isEmpty)
        let empty = pending.flush { _ in .failed }
        #expect(empty == .drained, "nothing to write")
    }

    @Test func aSharedDescriptorClosesWithItsLastHolder() throws {
        let (reader, writer) = try Self.pipePair()
        defer { close(reader) }
        let shared = SharedDescriptor(writer)
        shared.retain()
        shared.release()
        var byte: UInt8 = 0
        #expect(read(reader, &byte, 1) == -1, "still open: no end of file")
        shared.release()
        #expect(read(reader, &byte, 1) == 0, "closed: end of file")
    }
}
