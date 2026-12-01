"""Test the signed-out catalog on an Android emulator, including migration of old cached entries."""
import json
import shlex
import subprocess
import time
import xml.etree.ElementTree as ET

PACKAGE = "gmd.wintersnow.installer"


def shell(*args):
    return subprocess.check_output(["adb", "shell", shlex.join(args)], text=True).strip()


def launch():
    shell("am", "start", "-W", "-n", PACKAGE + "/.LibraryActivity")


def control(label):
    for _ in range(8):
        path = "/sdcard/window-public.xml"
        shell("rm", "-f", path)
        shell("uiautomator", "dump", path)
        xml = shell("sh", "-c", f"cat {path} 2>/dev/null || true")
        if xml.startswith("<?xml"):
            for node in ET.fromstring(xml).iter("node"):
                if label.casefold() in {node.get(key, "").casefold() for key in ("text", "content-desc")}:
                    return node
        time.sleep(0.3)
    raise AssertionError(f"Missing control: {label}")


def tap(label):
    import re
    bounds = control(label).get("bounds")
    x, y, right, bottom = map(int, re.findall(r"\d+", bounds))
    shell("input", "tap", str((x+right)//2), str((y+bottom)//2))


shell("input","keyevent","KEYCODE_WAKEUP")
shell("wm","dismiss-keyguard")
# Simulate a private item cached by an older installation.
old = dict(key="sample.test", title="Example", repo="sample-private", tag="v1",
           file="example.geode", sha="1"*64, date="2026-01-01", id=1, size=1)
prefs = ET.Element("map")
ET.SubElement(prefs, "string", name="catalog").text = json.dumps([old])
shell("run-as", PACKAGE, "mkdir", "-p", "shared_prefs")
subprocess.run(["adb", "shell", "run-as", PACKAGE, "sh", "-c",
                "'cat > shared_prefs/library.xml'"], input=ET.tostring(prefs), check=True)
launch()
control("Phone Case Simulator")
control("Сигнал")
tap("Моды Geode")
control("Моды · 0")
control("Подключить GitHub")
saved = ET.fromstring(shell("run-as", PACKAGE, "cat", "shared_prefs/library.xml"))
assert all("example.geode" not in (e.text or "") for e in saved)
tap("Подключить GitHub")
control("Доступ к закрытым релизам")
tap("Отмена")
tap("Приложения")
tap("Phone Case Simulator")
control("Скачать файл")
print("Signed-out public catalog and private-cache migration verified")

# A nonempty string must not appear as a connected account before validation.
shell("input", "keyevent", "4")
tap("Настройки")
tap("Подключить GitHub")
tap("Fine-grained token")
shell("input", "text", "invalid-test-input")
tap("Подключить")
control("GitHub отклонил токен. Проверь срок действия или создай новый.")
tap("Настройки")
control("Подключить GitHub")
print("Rejected token keeps the signed-out state")
