import importlib.machinery, importlib.util, time, sys, os, termios
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "yb9-haptics")
spec = importlib.util.spec_from_loader("h", importlib.machinery.SourceFileLoader("h", p))
h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
fd = h.open_port()
ka = h.frame(bytes([0x20, 1, 0]))
tp = bytes.fromhex("4f534b502a00317d034c04c30708077d0387069b05fe06a5058706c307fe06280074048c00d80405b40a7404180bd804")
h.init(fd)
try:
    h.send(fd, ka, 0.1); h.send(fd, tp, 0.05); h.send(fd, tp, 0.05)
    for _ in range(9): h.send(fd, h.frame(bytes([0x25, 1])), 0.02)
    h.send(fd, h.frame(bytes([0x28, 1, 3])), 0.1)
    e = time.time() + float(sys.argv[1])
    while time.time() < e: os.write(fd, ka); termios.tcdrain(fd); time.sleep(1)
finally:
    for f in h.RESET: h.send(fd, f, 0.05)
    print("touch restored")
