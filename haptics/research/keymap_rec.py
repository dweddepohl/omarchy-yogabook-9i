#!/usr/bin/env python3
"""Record MCU keyboard-mode key events (serial 0x76/0x77 etc.) and the HID keys the MCU
types, with timestamps, to map key rectangles to key codes. Usage: keymap_rec.py <secs> <out.jsonl>"""
import importlib.machinery, importlib.util, json, os, select, sys, termios, time, glob
import evdev
p = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "yb9-haptics")
spec = importlib.util.spec_from_loader("h", importlib.machinery.SourceFileLoader("h", p))
h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
name = "INGENIC Gadget Serial and keyboard Keyboard"
def _find():
    for f in glob.glob("/sys/class/input/event*/device/name"):
        if open(f).read().strip() == name:
            return evdev.InputDevice("/dev/input/" + f.split("/")[4])
    sys.exit("chip keyboard not found")
kbd = _find()   # by sysfs name: evdev.list_devices() skips nodes we may only read
fd = h.open_port()
w = lambda b: (os.write(fd, b), termios.tcdrain(fd))
ka = h.frame(bytes([0x20, 1, 0]))
out = open(sys.argv[2], "w"); t0 = time.time(); buf = b""
def rec(kind, data): out.write(json.dumps({"t": round(time.time() - t0, 4), kind: data}) + "\n")
h.init(fd)
tp = bytes.fromhex("4f534b502a00317d034c04c30708077d0387069b05fe06a5058706c307fe06280074048c00d80405b40a7404180bd804")
w(ka); w(tp); w(tp)
for _ in range(9): w(bytes.fromhex("4f534b5002002501")); time.sleep(0.02)
w(h.frame(bytes([0x28, 1, 3])))
w(bytes.fromhex("4f534b5016004a0000000000a0054c04a1050000400b4c04a005a005"))
end = time.time() + float(sys.argv[1]); nk = 0
try:
    while time.time() < end:
        if time.time() >= nk: w(ka); nk = time.time() + 1
        r, _, _ = select.select([fd, kbd.fd], [], [], 0.2)
        if kbd.fd in r:
            for ev in kbd.read():
                if ev.type == 1: rec("key", [evdev.ecodes.KEY.get(ev.code, str(ev.code)), ev.value])
        if fd in r:
            try: buf += os.read(fd, 4096)
            except BlockingIOError: pass
            while True:
                i = buf.find(b"OSKP")
                if i < 0 or len(buf) < i + 6: break
                n = int.from_bytes(buf[i+4:i+6], "little")
                if len(buf) < i + 6 + n: buf = buf[i:]; break
                fr = buf[i+6:i+6+n]; buf = buf[i+6+n:]
                rec("mcu", fr.hex())
finally:
    w(bytes.fromhex("4f534b5002002500"))
    w(bytes.fromhex("4f534b502a00310000000000000000000000000000000000000000000000000000000000000000040000000000000000"))
