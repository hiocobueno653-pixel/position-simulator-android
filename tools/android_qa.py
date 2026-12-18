"""Small adb QA helper. All taps derive from the current UI hierarchy."""
import json
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parents[1]
ADB = Path.home() / "AppData/Local/Android/Sdk/platform-tools/adb.exe"
SERIAL = "emulator-5554"
PACKAGE = "com.positionsimulator"
OUT = ROOT / "docs/screenshots/v4.1"
OUT.mkdir(parents=True, exist_ok=True)

def adb(*args):
    p = subprocess.run([str(ADB), "-s", SERIAL, *args], capture_output=True, timeout=40)
    if p.returncode:
        raise RuntimeError(p.stderr.decode("utf-8", "replace"))
    return p.stdout

def tree(name="current"):
    # Each dump gets a unique path: uiautomator may report an idle timeout with
    # exit code 0. Never mistake an older XML file for the current screen.
    remote = f"/sdcard/position-qa-{time.time_ns()}.xml"
    for attempt in range(3):
        result = adb("shell", "uiautomator", "dump", "--compressed", remote)
        if b"dumped to" in result:
            break
        if attempt == 2:
            raise RuntimeError("UI dump did not complete: " + result.decode("utf-8", "replace"))
        time.sleep(.6)
    data = adb("shell", "cat", remote)
    adb("shell", "rm", remote)
    (ROOT / "work" / f"qa-{name}.xml").write_bytes(data)
    return ET.fromstring(data)

def bounds(node):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
    return x1, y1, x2, y2

def find(label, root=None):
    root = root if root is not None else tree()
    nodes = [n for n in root.iter("node") if n.get("text") == label or n.get("content-desc") == label]
    if not nodes:
        raise AssertionError(f"Missing UI: {label}")
    return nodes[0]

def tap(label):
    n = find(label); x1, y1, x2, y2 = bounds(n)
    adb("shell", "input", "tap", str((x1 + x2)//2), str((y1 + y2)//2)); time.sleep(1)

def tap_visible(label):
    """Scroll content until a target is above floating navigation, then tap."""
    for _ in range(8):
        root = tree()
        nav = [bounds(n)[1] for n in root.iter('node') if n.get('content-desc') in ('首页','路线','记录','设置')]
        bottom = min(nav) if nav else 100000
        try:
            node = find(label, root); x1, y1, x2, y2 = bounds(node)
            if y2 - y1 >= 20 and y2 < bottom - 8:
                adb('shell','input','tap',str((x1+x2)//2),str((y1+y2)//2));time.sleep(1);return
        except AssertionError:
            pass
        scroll = next(n for n in root.iter('node') if n.get('scrollable')=='true')
        x1,y1,x2,y2 = bounds(scroll)
        adb('shell','input','swipe',str((x1+x2)//2),str(min(y2,bottom)-100),str((x1+x2)//2),str(y1+150),'450')
        time.sleep(.4)
    raise AssertionError('Target not visible: '+label)

def input_text(value, index=0):
    fields = [n for n in tree().iter("node") if n.get("class") == "android.widget.EditText"]
    x1, y1, x2, y2 = bounds(fields[index]); adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
    adb("shell", "input", "keyevent", "KEYCODE_MOVE_END")
    for _ in range(60):
        adb("shell", "input", "keyevent", "KEYCODE_DEL")
    adb("shell", "input", "text", value)

def replace_text(value, index=0):
    fields = [n for n in tree().iter("node") if n.get("class") == "android.widget.EditText"]
    x1, y1, x2, y2 = bounds(fields[index]); adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
    adb("shell", "input", "keyevent", "KEYCODE_MOVE_END")
    adb("shell", "input", "keyevent", "--longpress", "KEYCODE_DEL")
    # Ctrl+A selects the field contents in native EditText.
    adb("shell", "input", "keycombination", "113", "29")
    adb("shell", "input", "text", value)

def screenshot(name):
    (OUT / f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))
    tree(name)

def summary():
    print(json.dumps([{k: n.get(k) for k in ("text", "content-desc", "bounds", "class", "checked")}
        for n in tree().iter("node") if n.get("text") or n.get("content-desc")], ensure_ascii=False, indent=2))

if __name__ == "__main__":
    action = sys.argv[1] if len(sys.argv) > 1 else "summary"
    if action == "tap": tap(sys.argv[2]); summary()
    elif action == "shot": screenshot(sys.argv[2])
    else: summary()
