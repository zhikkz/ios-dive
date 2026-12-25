import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Takes the call's TCP connection and passes it on through the proxy that web
/// requests use, because WebRTC doesn't know about proxies. It listens on this
/// iPhone only for itself, and leads to one server.
final class CallRelay: @unchecked Sendable {
    let port: UInt16
    private let target: CallWay.Door, proxy: CallWay.Door
    private let listener: Int32, bell: [Int32]
    private let lock = NSLock()
    private var open = Set<Int32>(), closed = false, last = "unused"
    /// What became of the newest connection, in fixed words.
    var note: String { lock.withLock { "proxy " + last } }

    init?(to target: CallWay.Door, through proxy: CallWay.Door) {
        self.target = target
        self.proxy = proxy
        var ends: [Int32] = [-1, -1]
        listener = Self.stream(AF_INET)
        var here = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        here.sin_family = sa_family_t(AF_INET)
        #if canImport(Darwin)
        here.sin_len = UInt8(size)
        #endif
        let fd = listener
        let ready = fd >= 0 && pipe(&ends) == 0 && Self.name(&here, { bind(fd, $0, size) }) == 0 && listen(fd, 8) == 0
            && Self.name(&here, { getsockname(fd, $0, &size) }) == 0
        port = UInt16(bigEndian: here.sin_port)
        bell = ends
        guard ready, port > 0 else {
            for fd in [listener] + ends where fd >= 0 { Self.shut(fd) }
            return nil
        }
        Thread.detachNewThread { [self] in serve() }
    }

    func close() {
        lock.withLock {
            guard !closed else { return }
            closed = true
            open.forEach { _ = shutdown($0, Int32(SHUT_RDWR)) }
            var ring: UInt8 = 1
            _ = write(bell[1], &ring, 1)
        }
    }

    private func serve() {
        defer { lock.withLock { closed = true; ([listener] + bell).forEach(Self.shut) } }
        while true {
            var both = [pollfd(fd: listener, events: Int16(POLLIN), revents: 0), pollfd(fd: bell[0], events: Int16(POLLIN), revents: 0)]
            guard poll(&both, 2, -1) > 0 || errno == EINTR, both[1].revents == 0 else { return }
            guard both[0].revents != 0 else { continue }
            let near = accept(listener, nil, nil)
            guard near >= 0 else { return }
            guard Self.own(near), keep(near) else { Self.shut(near); continue }
            Thread.detachNewThread { [self] in carry(near) }
        }
    }
    /// Only from this iPhone: both ends then have the same address.
    private static func own(_ fd: Int32) -> Bool {
        var there = sockaddr_in(), here = sockaddr_in(), a = socklen_t(MemoryLayout<sockaddr_in>.size), b = a
        return name(&there) { getpeername(fd, $0, &a) } == 0 && name(&here) { getsockname(fd, $0, &b) } == 0
            && there.sin_addr.s_addr == here.sin_addr.s_addr
    }
    private func keep(_ fd: Int32) -> Bool {
        lock.withLock { if !closed && open.count < 24 { open.insert(fd); return true } else { return false } }
    }
    private func drop(_ fd: Int32) { lock.withLock { open.remove(fd); Self.shut(fd) } }
    private func say(_ word: String) { lock.withLock { last = word } }

    private func carry(_ near: Int32) {
        defer { drop(near) }
        say("silent")
        guard let far = dial() else { return }
        defer { drop(far) }
        say("connected")
        let back = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            Self.pump(far, near)
            back.signal()
        }
        Self.pump(near, far)
        back.wait()
    }
    /// Until either side ends. Then both do.
    private static func pump(_ from: Int32, _ to: Int32) {
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let n = recv(from, &buffer, buffer.count, 0)
            if n < 0 && errno == EINTR { continue }
            guard n > 0, write(buffer[..<n], to: to) else { break }
        }
        _ = shutdown(from, Int32(SHUT_RDWR))
        _ = shutdown(to, Int32(SHUT_RDWR))
    }

    private func dial() -> Int32? {
        var hints = addrinfo(), found: UnsafeMutablePointer<addrinfo>?
        hints.ai_socktype = Self.kind
        guard getaddrinfo(proxy.host, String(proxy.port), &hints, &found) == 0, let place = found?.pointee else { say("not found"); return nil }
        defer { freeaddrinfo(found) }
        let fd = Self.stream(place.ai_family)
        guard fd >= 0 else { return nil }
        guard keep(fd) else { Self.shut(fd); return nil }
        guard Self.reach(fd, place) else { say("unreachable"); drop(fd); return nil }
        var limit = timeval(tv_sec: 8, tv_usec: 0)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        guard proxy.socks ? socks(fd) : tunnel(fd) else { drop(fd); return nil }
        limit.tv_sec = 0
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }
    private func tunnel(_ fd: Int32) -> Bool {
        let place = (target.host.contains(":") ? "[\(target.host)]" : target.host) + ":\(target.port)"
        guard Self.write(Array("CONNECT \(place) HTTP/1.1\r\nHost: \(place)\r\n\r\n".utf8)[...], to: fd) else { say("hung up"); return false }
        var reply = [UInt8]()
        // One byte at a time, because what follows already belongs to the call.
        while !reply.suffix(4).elementsEqual([13, 10, 13, 10]) {
            guard reply.count < 8192, let next = Self.read(1, from: fd) else { say("no answer"); return false }
            reply += next
        }
        let status = String(decoding: reply.prefix(16), as: UTF8.self).split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
        guard (200...299).contains(status) else { say("refused \(status)"); return false }
        return true
    }
    private func socks(_ fd: Int32) -> Bool {
        var address = in_addr()
        guard inet_pton(AF_INET, target.host, &address) == 1, Self.write([5, 1, 0], to: fd), Self.read(2, from: fd) == [5, 0] else { say("no answer"); return false }
        let ip = withUnsafeBytes(of: &address) { Array($0) }
        guard Self.write(([5, 1, 0, 1] + ip + [UInt8(target.port >> 8), UInt8(target.port & 255)])[...], to: fd),
              let head = Self.read(4, from: fd) else { say("no answer"); return false }
        guard head[1] == 0 else { say("refused \(head[1])"); return false }
        // The address it uses, which says nothing here.
        let rest: Int? = switch head[3] { case 1: 6; case 4: 18; case 3: Self.read(1, from: fd).map { Int($0[0]) + 2 }; default: nil }
        guard let rest, Self.read(rest, from: fd) != nil else { say("no answer"); return false }
        return true
    }

    // MARK: Sockets

    #if canImport(Darwin)
    private static let kind = SOCK_STREAM, quiet: Int32 = 0
    #else
    private static let kind = Int32(SOCK_STREAM.rawValue), quiet = Int32(MSG_NOSIGNAL)
    #endif
    private static func stream(_ family: Int32) -> Int32 {
        let fd = socket(family, kind, 0)
        guard fd >= 0 else { return fd }
        var on: Int32 = 1
        _ = setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
        #if canImport(Darwin)
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        // A long queue here would hide a slow line from the call.
        var room: Int32 = 131_072
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &room, socklen_t(MemoryLayout<Int32>.size))
        return fd
    }
    private static func reach(_ fd: Int32, _ place: addrinfo) -> Bool {
        let flags = fcntl(fd, F_GETFL)
        guard fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { return false }
        if connect(fd, place.ai_addr, place.ai_addrlen) != 0 {
            guard errno == EINPROGRESS else { return false }
            var item = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0), problem: Int32 = 0, size = socklen_t(MemoryLayout<Int32>.size)
            guard poll(&item, 1, 5000) == 1, getsockopt(fd, SOL_SOCKET, SO_ERROR, &problem, &size) == 0, problem == 0 else { return false }
        }
        return fcntl(fd, F_SETFL, flags) == 0
    }
    private static func write(_ bytes: ArraySlice<UInt8>, to fd: Int32) -> Bool {
        bytes.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = send(fd, raw.baseAddress! + sent, raw.count - sent, quiet)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                sent += n
            }
            return true
        }
    }
    private static func read(_ count: Int, from fd: Int32) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count), got = 0
        while got < count {
            let n = bytes.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, count - got, 0) }
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return nil }
            got += n
        }
        return bytes
    }
    private static func write(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        Darwin.write(fd, bytes, count)
        #else
        Glibc.write(fd, bytes, count)
        #endif
    }
    private func write(_ fd: Int32, _ bytes: UnsafeRawPointer, _ count: Int) -> Int { Self.write(fd, bytes, count) }
    private static func shut(_ fd: Int32) {
        #if canImport(Darwin)
        _ = Darwin.close(fd)
        #else
        _ = Glibc.close(fd)
        #endif
    }
    private static func name(_ address: inout sockaddr_in, _ use: (UnsafeMutablePointer<sockaddr>) -> Int32) -> Int32 {
        withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, use) }
    }
}
