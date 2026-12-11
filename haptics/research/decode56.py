import os, select, sys, time, collections
fd = os.open("/dev/hidraw3", os.O_RDONLY | os.O_NONBLOCK)
c = collections.Counter(); ex = {}
e = time.time() + float(sys.argv[1])
while time.time() < e:
    r, _, _ = select.select([fd], [], [], 0.5)
    if not r: continue
    try: d = os.read(fd, 64)
    except BlockingIOError: continue
    if d[0] != 56: continue
    n = d[55]
    for i in range(min(n, 10)):
        b = d[1+5*i:6+5*i]; fl = b[0] & 7; x = int.from_bytes(b[1:3], "little"); y = int.from_bytes(b[3:5], "little")
        ph = open(sys.argv[2]).read().strip()
        k = (ph, f"flags={fl:03b}"); c[k] += 1; ex.setdefault(k, (x, y, b.hex(" ")))
for k, v in sorted(c.items()): print(k, v, ex[k])
