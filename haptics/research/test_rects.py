import importlib.machinery, importlib.util, time, sys, os, termios
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "yb9-haptics")
spec = importlib.util.spec_from_loader("h", importlib.machinery.SourceFileLoader("h", p))
h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
fd = h.open_port()
w = lambda b: (os.write(fd, b), termios.tcdrain(fd))
ka = h.frame(bytes([0x20, 1, 0]))
R = lambda x0, y0, x1, y1: b"".join(v.to_bytes(2, "little") for v in (x0, y0, x1, y1))
# frame rect leeg, knoppen = linker- en rechterhelft van ons virtuele touchpad (x 720-2160, y 1152-1799)
pl = bytes([0x31]) + R(720, 1152, 2160, 1799) + R(720, 1152, 1439, 1799) + R(1440, 1152, 2160, 1799) + R(0, 0, 0, 0) + b"\x04" + R(0, 0, 0, 0)
f = h.frame(pl); print(f.hex(" "))
w(ka); w(f); w(f)
for _ in range(9): w(bytes.fromhex("4f534b5002002501")); time.sleep(0.02)
w(h.frame(bytes([0x28, 1, 3])))
import select, collections
cnt = collections.Counter(); ex = {}; buf = b""
e = time.time() + float(sys.argv[1]); nk = 0
while time.time() < e:
    if time.time() >= nk: w(ka); nk = time.time() + 1
    r, _, _ = select.select([fd], [], [], 0.2)
    if not r: continue
    try: buf += os.read(fd, 4096)
    except BlockingIOError: continue
    while True:
        i = buf.find(b"OSKP")
        if i < 0 or len(buf) < i + 6: break
        n = int.from_bytes(buf[i+4:i+6], "little")
        if len(buf) < i + 6 + n: buf = buf[i:]; break
        fr = buf[i:i+6+n]; buf = buf[i+6+n:]
        cnt[fr[6]] += 1; ex.setdefault(fr[6], fr.hex(" ")[:120])
for c, n in sorted(cnt.items()): print(f"serial 0x{c:02x}: {n}x  {ex[c]}")
w(bytes.fromhex("4f534b5002002500"))
w(bytes.fromhex("4f534b502a00310000000000000000000000000000000000000000000000000000000000000000040000000000000000"))
print("reset done")
