"""Test the signed-out catalog on an Android emulator, including migration of old cached entries."""
import json
from pathlib import Path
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
    labels=[(n.get("text"),n.get("content-desc"),n.get("bounds")) for n in ET.fromstring(xml).iter("node")
            if n.get("text") or n.get("content-desc")] if xml.startswith("<?xml") else []
    raise AssertionError(f"Missing control: {label}. Visible: {labels}")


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
tap("Название, версия или формат")
shell("input","text","apk%scase")
control("Phone Case Simulator")
shell("input","text","zzmissing")
control("Ничего не найдено")
tap("Сбросить поиск")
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

# A Settings activity can return RESULT_CANCELED and no data even after a grant.
# Verify the actual public files, including a second copy, in both access states.

sample = next(item for item in json.loads(Path("app/src/main/assets/catalog.json").read_text())
              if item["title"] == "Phone Case Simulator")


def download_sample():
    tap(sample["title"])
    tap("Скачать файл")


def check_downloads(expected_count):
    deadline = time.monotonic() + 70
    while time.monotonic() < deadline:
        files = [f for f in shell("ls", "-1", "/sdcard/Download").splitlines()
                 if f.startswith(Path(sample["file"]).stem) and f.endswith(".apk")]
        if len(files) == expected_count and all(
                shell("sha256sum", "/sdcard/Download/" + f).split()[0] == sample["sha"]
                for f in files):
            control("Сохранено в «Загрузки»: 1.")
            return
        time.sleep(1)
    raise AssertionError(f"Expected {expected_count} verified APK(s) in Download, found {files}")


def check_access_settings():
    for _ in range(10):
        windows = shell("dumpsys", "window")
        if any("com.android.settings" in line for line in windows.splitlines()
               if "mCurrentFocus" in line or "mFocusedApp" in line):
            return
        time.sleep(0.5)
    raise AssertionError("The Android file access settings did not open")


shell("input", "keyevent", "4")
tap("Скачать · "+sample["title"])
tap("Открыть настройки")
check_access_settings()
shell("input", "keyevent", "4")
check_downloads(1)
tap("Настройки")
tap("Доступ ко всем файлам · выключен")
check_access_settings()
shell("cmd", "appops", "set", "--uid", PACKAGE, "MANAGE_EXTERNAL_STORAGE", "allow")
shell("input", "keyevent", "4")
tap("Настройки")
control("Доступ ко всем файлам · включён")
shell("input", "keyevent", "4")
download_sample()
check_downloads(2)
tap(sample["title"])
control("Установить APK")
print("System settings and verified Downloads with and without all-files access passed")

shell("input","keyevent","4")
tap("Установить · "+sample["title"])
check_access_settings()
shell("cmd","appops","set",PACKAGE,"REQUEST_INSTALL_PACKAGES","allow")
shell("input","keyevent","4")
tap("Install")
for _ in range(75):
    if shell("sh","-c","pm path "+sample["packageId"]+" || true").startswith("package:"):
        break
    time.sleep(0.4)
else:
    raise AssertionError("Android did not install the verified APK from the catalog")
launch()
tap("Открыть · "+sample["title"])
for _ in range(20):
    if shell("sh","-c","pidof "+sample["packageId"]+" || true"):break
    time.sleep(0.3)
else:raise AssertionError("The installed game did not launch")

# A newer catalog build with the same package ID must offer a new download.
shell("am","force-stop",PACKAGE)
candidate=dict(sample,versionCode=sample["versionCode"]+1, sha="2"*64,date="2099-01-01")
prefs=ET.Element("map")
ET.SubElement(prefs,"string",name="catalog").text=json.dumps([candidate])
subprocess.run(["adb","shell","run-as",PACKAGE,"sh","-c","'cat > shared_prefs/library.xml'"],
               input=ET.tostring(prefs),check=True)
launch()
control("Обновить · "+sample["title"])
print("Direct download, system installer, launch and newer-version action verified")
