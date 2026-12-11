import os, select, sys, time, collections
fd = os.open("/dev/hidraw3", os.O_RDONLY | os.O_NONBLOCK)
c = collections.Counter(); ex = []
e = time.time() + float(sys.argv[1])
while time.time() < e:
    r, _, _ = select.select([fd], [], [], 0.5)
    if not r: continue
    try: d = os.read(fd, 64)
    except BlockingIOError: continue
    c[(d[0], len(d))] += 1
    if d[0] == 80 and d[1] and len(ex) < 400: ex.append(d[:8].hex(" "))
print("reports:", dict(c)); print("contacts in report 80:", len(ex))
for x in ex[::50]: print("  ", x)
