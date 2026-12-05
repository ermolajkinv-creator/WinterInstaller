"""Integration test for the published rootless packages using an isolated Linux dpkg database."""
from hashlib import sha256
from pathlib import Path
import os
import subprocess
import tempfile

POOL = Path(__file__).resolve().parents[1] / "repo/pool"
PREFIX = "dev.winterglass."
PATCH = PREFIX + "springboardpatch"
CORE = PREFIX + "core"
RIM = PREFIX + "dock-rim"
MIST = PREFIX + "dock-mist"
LIB = "/var/jb/Library/MobileSubstrate/DynamicLibraries/WinterGlass.dylib"
SAVED = "/var/jb/Library/WinterGlass/WinterGlass.dylib.springboardpatch-idle"


def call(*args, env=None, ok=True):
    p = subprocess.run(args, text=True, capture_output=True, env=env)
    if ok and p.returncode:
        raise AssertionError(f"{args}\n{p.stdout}\n{p.stderr}")
    return p


def check(root):
    db = root / "var/lib/dpkg"
    db.mkdir(parents=True)
    dependencies = [("firmware", "16.3"), ("dpkg", "1.22.6"), ("ellekit", "1.2"),
                    ("dash", "0.5.12"), ("coreutils", "9.5")]
    (db / "status").write_text("".join(
        f"Package: {name}\nStatus: install ok installed\nArchitecture: iphoneos-arm64\nVersion: {version}\n"
        "Maintainer: QA\nDescription: test dependency\n\n"
        for name, version in dependencies
    ))
    dpkg = ["dpkg", "--root=" + str(root), "--force-script-chrootless"]
    call(*dpkg, "--add-architecture", "iphoneos-arm64")
    env = dict(os.environ, DPKG_ROOT=str(root), DPKG_ADMINDIR=str(db))

    def install(*pkgs):
        call(*dpkg, "--install", *(POOL / f"{p}_1.0.0_iphoneos-arm64.deb" for p in pkgs))

    def remove(*pkgs):
        call(*dpkg, "--purge", *pkgs)

    def owner(path=LIB):
        return call("dpkg-divert", "--listpackage", path, env=env).stdout.strip()

    live, saved = (root / s.lstrip("/") for s in (LIB, SAVED))
    filter_path = LIB.replace(".dylib", ".plist")
    filter_live = root / filter_path.lstrip("/")
    filter_saved = root / SAVED.replace(".dylib", ".plist").lstrip("/")
    install(PATCH)
    assert owner() == PATCH and owner(filter_path) == PATCH
    assert not live.exists() and not saved.exists()
    remove(PATCH)
    install(CORE)
    references = [sha256(file.read_bytes()).digest() for file in (live, filter_live)]

    def state(parked, core_present=True):
        for active_path, idle_path, reference, dbpath in zip(
                (live, filter_live), (saved, filter_saved), references, (LIB, filter_path)):
            assert owner(dbpath) == (PATCH if parked else "")
            assert active_path.exists() == (core_present and not parked), (parked, active_path)
            assert idle_path.exists() == (core_present and parked), (parked, idle_path)
            if core_present:
                assert sha256((idle_path if parked else active_path).read_bytes()).digest() == reference

    install(PATCH)
    state(True)
    install(CORE)
    state(True)
    install(RIM, MIST)
    state(False)
    remove(RIM)
    state(False)
    remove(MIST)
    state(True)
    install(PATCH)
    state(True)
    remove(PATCH)
    state(False)
    remove(CORE)
    state(False, False)
    install(PATCH)
    state(True, False)
    install(CORE)
    state(True)
    install(MIST)
    state(False)
    remove(PATCH)
    state(False)
    install(PATCH)
    state(False)
    remove(MIST, CORE)
    state(True, False)
    remove(PATCH)
    state(False, False)
    install(CORE, RIM, PATCH)
    state(False)
    remove(RIM)
    state(True)

    # A future Core may have standalone features. Its package must regain
    # its original layout. Use a copy of the real archive with a new version.
    stage = root.parent / "future-core"
    call("dpkg-deb", "-R", POOL / f"{CORE}_1.0.0_iphoneos-arm64.deb", stage)
    control = stage / "DEBIAN/control"
    control.write_text(control.read_text().replace("Version: 1.0.0\n", "Version: 1.1.0\n"))
    future = root.parent / "future.deb"
    call("dpkg-deb", "--root-owner-group", "-b", stage, future)
    call(*dpkg, "-i", future)
    state(False)
    remove(CORE)
    install(CORE)
    state(True)
    remove(PATCH)
    state(False)
    # A pre-existing administrative diversion remains under its owner's control.
    call("dpkg-divert", "--local", "--divert", LIB + ".admin", "--rename", "--add", LIB, env=env)
    p = call(*dpkg, "-i", POOL / f"{PATCH}_1.0.0_iphoneos-arm64.deb", ok=False)
    assert p.returncode and owner() == "LOCAL"
    admin_file = root / (LIB + ".admin").lstrip("/")
    assert sha256(admin_file.read_bytes()).digest() == references[0]
    print("Both install orders, reinstalls, package triggers, last-module removal, Core upgrade, clean rollback and foreign diversion passed.")


if __name__ == "__main__":
    if not Path("/var/jb/bin/sh").exists():
        raise SystemExit("Run in a disposable Linux namespace providing /var/jb/bin/sh.")
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp) / "root")
