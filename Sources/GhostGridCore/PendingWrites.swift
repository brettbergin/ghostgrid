#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif
import Foundation

/// Bytes waiting to go out on a non-blocking descriptor (a pty master, a
/// socket). A write never waits for the other end: what it does not take
/// now stays here, in order, until the descriptor is writable again (a
/// dispatch write source says when). Waiting instead, on the one queue
/// that also reads the other end, is how a large paste once hung every
/// shell: the program stopped reading its input until its output was
/// read, and the output was never read because the queue was waiting.
public struct PendingWrites: Sendable {
    /// What one write did.
    public enum Attempt: Equatable, Sendable {
        /// Took this many bytes (it may be fewer than offered).
        case wrote(Int)
        /// Full for now (EAGAIN).
        case wouldBlock
        /// Will not take anything (closed, an error).
        case failed
    }

    /// Where a flush stopped.
    public enum Flush: Equatable, Sendable {
        /// Everything is written.
        case drained
        /// The descriptor is full; the rest waits.
        case blocked
        /// The descriptor failed; nothing more will go out.
        case failed
    }

    private var bytes = Data()

    public init() {}

    public var isEmpty: Bool { bytes.isEmpty }
    /// Bytes still waiting.
    public var count: Int { bytes.count }

    /// Queues `data` after what is waiting.
    public mutating func append(_ data: Data) {
        bytes.append(data)
    }

    /// Drops what is waiting (the descriptor is gone).
    public mutating func removeAll() {
        bytes = Data()
    }

    /// Writes with `write` until everything is written or it takes nothing.
    public mutating func flush(_ write: (UnsafeRawBufferPointer) -> Attempt) -> Flush {
        while !bytes.isEmpty {
            switch bytes.withUnsafeBytes({ write($0) }) {
            case let .wrote(count) where count > 0:
                bytes.removeFirst(min(count, bytes.count))
            case .wrote, .wouldBlock:
                return .blocked
            case .failed:
                return .failed
            }
        }
        return .drained
    }

    /// Writes to the non-blocking descriptor `fd`; never waits.
    public mutating func flush(to fd: Int32) -> Flush {
        flush { raw in
            while true {
                let written = systemWrite(fd, raw.baseAddress, raw.count)
                if written >= 0 { return .wrote(written) }
                if errno == EINTR { continue }
                return errno == EAGAIN || errno == EWOULDBLOCK ? .wouldBlock : .failed
            }
        }
    }
}

/// A descriptor that several dispatch sources watch (a read source, and a
/// write source while output waits): closed when the last of them lets go,
/// so it is never closed under a source that still watches it.
public final class SharedDescriptor: @unchecked Sendable {
    public let fd: Int32
    private let lock = NSLock()
    private var holders: Int

    /// Starts with one holder.
    public init(_ fd: Int32) {
        self.fd = fd
        holders = 1
    }

    public func retain() {
        lock.lock()
        holders += 1
        lock.unlock()
    }

    /// Closes the descriptor when this was the last holder.
    public func release() {
        lock.lock()
        holders -= 1
        let last = holders == 0
        lock.unlock()
        if last { _ = systemClose(fd) }
    }
}

private func systemWrite(_ fd: Int32, _ pointer: UnsafeRawPointer?, _ count: Int) -> Int {
    #if canImport(Darwin)
        Darwin.write(fd, pointer, count)
    #else
        Glibc.write(fd, pointer, count)
    #endif
}

private func systemClose(_ fd: Int32) -> Int32 {
    #if canImport(Darwin)
        Darwin.close(fd)
    #else
        Glibc.close(fd)
    #endif
}
