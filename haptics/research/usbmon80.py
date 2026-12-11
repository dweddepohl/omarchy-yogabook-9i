import sys, time, collections, select, os
modp = "/sys/kernel/debug/usb/usbmon/3u"
f = open(modp, "rb", buffering=0)
end = time.time() + float(sys.argv[1]); dev = sys.argv[2]
c = collections.Counter(); ex = []; buf = b""
while time.time() < end:
    r, _, _ = select.select([f], [], [], 0.5)
    if not r: continue
    buf += os.read(f.fileno(), 65536)
    *lines, buf = buf.split(b"\n")
    for l in lines:
        p = l.decode(errors="replace").split()
        if len(p) < 7 or not p[3].startswith(f"Ii:3:{dev}:4"): continue
        if "=" not in p: continue
        data = bytes.fromhex("".join(p[p.index("=") + 1:]))
        c[data[0]] += 1; t0 = globals().setdefault("T0", time.time())
        if data[0] == 0x50: ex.append(f"{time.time()-t0:6.2f} {len(data)} {data.hex(' ')}")
        elif data[0] == 56 and c[56] % 200 == 1: ex.append(f"{time.time()-t0:6.2f} r56")
print("reports on ep 0x84 by id:", dict(c))
open(sys.argv[3],"w").write("\n".join(ex))
