import importlib.machinery, importlib.util, time, sys, os, termios, select, collections
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "yb9-haptics")
spec = importlib.util.spec_from_loader("h", importlib.machinery.SourceFileLoader("h", p))
h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
fd = h.open_port()
ka = h.frame(bytes([0x20, 1, 0]))
w = lambda b: (os.write(fd, b), termios.tcdrain(fd))
log = []; t0 = time.time(); buf = b""
def drain(t=0.05):
    global buf
    end = time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.02)
        if not r: continue
        try: buf += os.read(fd, 4096)
        except BlockingIOError: continue
        while True:
            i = buf.find(b"OSKP")
            if i < 0 or len(buf) < i + 6: break
            n = int.from_bytes(buf[i+4:i+6], "little")
            if len(buf) < i + 6 + n: buf = buf[i:]; break
            fr = buf[i:i+6+n]; buf = buf[i+6+n:]
            log.append((round(time.time()-t0, 3), fr[6:].hex()))
for f in h.mcu_frames() if hasattr(h, "mcu_frames") else []: pass
h.init(fd); drain(0.3)
tp = bytes.fromhex("4f534b502a00317d034c04c30708077d0387069b05fe06a5058706c307fe06280074048c00d80405b40a7404180bd804")
w(ka); w(tp); drain(); w(tp); drain()
for _ in range(9): w(bytes.fromhex("4f534b5002002501")); drain(0.02)
w(bytes.fromhex("4f534b5003002801 03".replace(" ", ""))); drain()
w(bytes.fromhex("4f534b5016004a0000000000a0054c04a1050000400b4c04a005a005")); drain()
end = time.time() + float(sys.argv[1]); nk = 0
try:
    while time.time() < end:
        if time.time() >= nk: w(ka); nk = time.time() + 1
        drain(0.2)
finally:
    w(bytes.fromhex("4f534b5002002500"))
    w(bytes.fromhex("4f534b502a00310000000000000000000000000000000000000000000000000000000000000000040000000000000000"))
c = collections.Counter(x[1][:2] for x in log)
print("IN by cmd:", dict(c))
for t, hx in log:
    if hx[:2] in ("50",): print(t, bytes.fromhex(hx)[5:].split(b"\0")[0])
    elif hx[:2] not in ("75",): print(t, hx[:90])
