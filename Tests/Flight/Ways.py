"""Drives the relay of a Skydive call with small proxies on this computer.
Used by Ways.sh, and by Link.sh with --proxy for the proxy alone."""
import hashlib, os, socket, subprocess, sys, threading, time


def serve(work):
    listener = socket.create_server(("127.0.0.1", 0))
    def loop():
        while True:
            link, _ = listener.accept()
            threading.Thread(target=work, args=(link,), daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    return listener.getsockname()[1]


def pump(a, b):
    try:
        while data := a.recv(65536):
            b.sendall(data)
    except OSError:
        pass
    for end in (a, b):
        try: end.shutdown(socket.SHUT_RDWR)
        except OSError: pass


def join(near, host, port, hello):
    far = socket.create_connection((host, port))
    near.sendall(hello)
    threading.Thread(target=pump, args=(near, far), daemon=True).start()
    pump(far, near)


def http(near, early=b""):
    head = b""
    while not head.endswith(b"\r\n\r\n"):
        head += near.recv(1)
    host, port = head.split(b" ")[1].decode().rsplit(":", 1)
    assert head.startswith(b"CONNECT ") and f"Host: {host}:{port}".encode() in head
    join(near, host, int(port), b"HTTP/1.1 200 Connection established\r\nX-Any: 1\r\n\r\n" + early)


def socks(near):
    assert near.recv(3) == b"\x05\x01\x00"
    near.sendall(b"\x05\x00")
    ask = near.recv(10)
    assert ask[:4] == b"\x05\x01\x00\x01"
    # A name as the bound address, which is the longest way to say nothing.
    join(near, socket.inet_ntoa(ask[4:8]), int.from_bytes(ask[8:10], "big"), b"\x05\x00\x00\x03\x04home\x00\x50")


def no(near):
    near.recv(4096)
    near.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")


def no_socks(near):
    near.recv(3); near.sendall(b"\x05\x00"); near.recv(10)
    near.sendall(b"\x05\x02\x00\x01\0\0\0\0\0\0")


def echo(near):
    pump(near, near)


if "--proxy" in sys.argv:
    print(serve(http), flush=True)
    sys.stdin.read()
    sys.exit()

tool = sys.argv[1]
far = serve(echo)


class Relay:
    def __init__(self, proxy, socks=0, target=far):
        self.work = subprocess.Popen([tool, "--relay"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.port = int(self.ask(f"{target} {proxy} {socks}"))
    def ask(self, line):
        self.work.stdin.write(line + "\n"); self.work.stdin.flush()
        return self.work.stdout.readline().strip()
    def dial(self, **more):
        link = socket.create_connection(("127.0.0.1", self.port), 4, **more)
        link.settimeout(4)
        return link
    def said(self, note):
        for _ in range(60):
            if self.ask("note") == note: return
            time.sleep(0.05)
        raise AssertionError(f"{self.ask('note')!r} instead of {note!r}")


def ended(link):
    try: return link.recv(10) == b""
    except ConnectionError: return True


def carries(relay):
    link = relay.dial()
    sent = os.urandom(3 << 20)
    threading.Thread(target=link.sendall, args=(sent,), daemon=True).start()
    got = b""
    while len(got) < len(sent): got += link.recv(1 << 20)
    assert hashlib.sha256(got).digest() == hashlib.sha256(sent).digest()
    relay.said("proxy connected")
    return link


plain = Relay(serve(http))
plain.said("proxy unused")
before = int(plain.ask("files"))
link = carries(plain)
link.close()
# Nothing stays open after a call's connections, however many there were.
for _ in range(30):
    one = plain.dial(); one.sendall(b"x"); assert one.recv(1) == b"x"; one.close()
for _ in range(40):
    if int(plain.ask("files")) <= before: break
    time.sleep(0.05)
assert int(plain.ask("files")) <= before, plain.ask("files")
link = plain.dial(); link.sendall(b"x"); assert link.recv(1) == b"x"
plain.ask("close")
assert ended(link)
try: plain.dial(); raise SystemExit("The relay still listens")
except ConnectionError: pass

carries(Relay(serve(socks), 1))
# What arrives together with the proxy's yes belongs to the call.
early = Relay(serve(lambda near: http(near, b"early"))).dial()
got = b""
while len(got) < 5: got += early.recv(5)
assert got == b"early"

for relay, note in [(Relay(serve(no)), "proxy refused 403"), (Relay(serve(no_socks), 1), "proxy refused 2"),
                    (Relay(serve(lambda near: near.recv(4096) and near.close())), "proxy no answer")]:
    assert ended(relay.dial())
    relay.said(note)
gone = socket.create_server(("127.0.0.1", 0)); port = gone.getsockname()[1]; gone.close()
relay = Relay(port); assert ended(relay.dial()); relay.said("proxy unreachable")
quiet = Relay(serve(lambda near: time.sleep(20))); link = quiet.dial(); link.sendall(b"x"); quiet.said("proxy silent")
# The other end hangs up.
assert ended(Relay(serve(http), target=serve(lambda near: near.close())).dial())
if sys.platform == "linux":
    # Somebody else on the network gets nowhere.
    relay = Relay(serve(http)); assert ended(relay.dial(source_address=("127.0.0.2", 0))); relay.said("proxy unused")
print("Passed the relay with two kinds of proxy, refusals and hang-ups")
