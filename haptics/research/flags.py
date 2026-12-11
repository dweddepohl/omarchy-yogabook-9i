import os, select, sys, time, collections
fd = os.open("/dev/hidraw3", os.O_RDONLY | os.O_NONBLOCK)
phase = None; stats = collections.defaultdict(collections.Counter); ex = {}
t0 = time.time()
while time.time() - t0 < float(sys.argv[1]):
    ph = open(sys.argv[2]).read().strip() if os.path.exists(sys.argv[2]) else "?"
    r, _, _ = select.select([fd], [], [], 0.5)
    if not r: continue
    try: d = os.read(fd, 64)
    except BlockingIOError: continue
    if d[0] != 56: continue
    n = d[1 + 50 + 4]  # contact count after 10x5 bytes + scantime
    for c in range(min(n, 10)):
        f = d[1 + 5*c]
        x = int.from_bytes(d[2+5*c:4+5*c], "little"); y = int.from_bytes(d[4+5*c:6+5*c], "little")
        stats[ph][f"flags=0x{f & 0x07:x} (bits {f & 7:03b})"] += 1
        ex.setdefault((ph, f & 7), (x, y))
for ph, c in stats.items():
    print(ph, dict(c))
for k, v in ex.items(): print("example", k, "x,y =", v)
